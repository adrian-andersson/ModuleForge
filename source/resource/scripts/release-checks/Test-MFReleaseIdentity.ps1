<#
    .SYNOPSIS
        Reads release.json, a release's identity, and checks it against the tag expected and the module itself.

    .DESCRIPTION
        Build and Release writes release.json with New-MFReleaseIdentity.ps1 and uploads it as the release-identity
        artifact of its run. A workflow that runs after it downloads the file from the run that started it, with
        Get-MFReleaseIdentity.ps1 on GitHub, and runs this, so it works on that exact release, not the newest one in
        the list.

        It checks the file is one this script reads, with every value in the shape New-MFReleaseIdentity.ps1
        writes, and that its tag, version and prerelease agree. With -Tag, the release is the one expected.

        With -ModuleBase, a module folder, such as one installed from GitHub Packages, it checks the three places
        that record the release against each other:
          - release.json
          - the module's manifest: its version and prerelease, and the commit, run and repository its
            PrivateData.ModuleForge.Source records
          - the .psm1's header comment: the same commit, run and repository
        and the SHA256 of the .psd1 and .psm1 against release.json. Where release.json records every file, as it does
        from ModuleForge 1.7, each one is checked, resource/ included, so a file that was changed, added or removed
        after the release is found by name. A project that doesn't record its source,
        as sourceProvenance allows, has no commit in the manifest or header to compare, and Checked says so.
        If anything differs, something changed the release after it was made. A signed copy, from Simple Signing, still
        records the run that built it, so for one that's compared with the run its Signature says it's a copy from.

        Manifests are read as data, so nothing in them runs. Needs only PowerShell: it does not import or depend
        on ModuleForge.

    .EXAMPLE
        $path = ./scripts/release-checks/Get-MFReleaseIdentity.ps1 -RunId $env:RUN_ID -Destination $env:RUNNER_TEMP/release-identity
        $release = ./scripts/release-checks/Test-MFReleaseIdentity.ps1 -Path $path -FailOnProblem
        $release.Identity.Tag

        Reads the identity of the release the run made, and stops if it isn't one this script reads.

    .EXAMPLE
        ./scripts/release-checks/Test-MFReleaseIdentity.ps1 -Path ./release.json -Tag v1.2.0 -ModuleBase $installed.ModuleBase -FailOnProblem

        Checks the module installed is release v1.2.0, exactly as it was released.

    .OUTPUTS
        [PSCustomObject] - Passed, Identity, what release.json holds, Checked, what it was compared with, and Problems

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #The release.json to read
    [Parameter(Mandatory)]
    [string]$Path,
    #The tag the release should be, such as v1.2.0, when the reader expects one
    [Parameter()]
    [string]$Tag,
    #A module folder to check against the release: one holding the module's .psd1 and .psm1
    [Parameter()]
    [string]$ModuleBase,
    #Throw when there are problems, naming each
    [Parameter()]
    [switch]$FailOnProblem
)

$problems = [Collections.Generic.List[string]]::new()
$checked = [Collections.Generic.List[string]]::new()
$file = Get-Item -LiteralPath $Path -ErrorAction Stop
$identity = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
if($identity -isnot [Collections.IDictionary] -or "$($identity.SchemaVersion)" -ne '1')
{
    throw "$($file.FullName) isn't a release identity this script reads: its SchemaVersion should be 1"
}

#Every value in the shape New-MFReleaseIdentity.ps1 writes
$shapes = [ordered]@{
    ModuleName = '^[A-Za-z0-9_.-]+$'
    Version = '.'
    Tag = '^v.'
    Commit = '^[0-9a-f]{40}$'
    Psd1SHA256 = '^[0-9a-f]{64}$'
    Psm1SHA256 = '^[0-9a-f]{64}$'
    ChangeLogSHA256 = '^[0-9a-f]{64}$'
    Repository = '^https://'
    RunId = '^\d+$'
    RunAttempt = '^\d+$'
}
foreach($field in $shapes.Keys)
{
    #Azure DevOps hands over no change log, so there's none to record
    if($field -eq 'ChangeLogSHA256' -and $null -eq $identity[$field]){ continue }
    if("$($identity[$field])" -notmatch $shapes[$field]){ $problems.Add("$field is '$($identity[$field])', which isn't what a release identity holds") }
}
if($identity.Package -isnot [Collections.IDictionary] -or "$($identity.Package.SHA256)" -notmatch '^[0-9a-f]{64}$' -or !$identity.Package.Name)
{
    $problems.Add('Package should have a Name and a SHA256')
}
foreach($flag in 'Prerelease', 'Signed')
{
    if($identity[$flag] -isnot [bool]){ $problems.Add("$flag is '$($identity[$flag])', not true or false") }
}
$semver = "$($identity.Version)" -as [semver]
if(!$semver)
{
    $problems.Add("Version '$($identity.Version)' isn't a semantic version")
}else{
    #A signed release's tag ends +signed. The version is the same either way
    $expectedTag = "v$semver$(if($identity.Signed -eq $true){ '+signed' })"
    if($identity.Tag -cne $expectedTag){ $problems.Add("Tag $($identity.Tag) isn't $expectedTag, its version$(if($identity.Signed -eq $true){ ', signed' })") }
    if($identity.Prerelease -is [bool] -and $identity.Prerelease -ne [bool]$semver.PreReleaseLabel){ $problems.Add("Prerelease is $($identity.Prerelease), but version $semver $(if($semver.PreReleaseLabel){ 'is' }else{ 'isn''t' }) a prerelease") }
}
#Only in a release.json from ModuleForge 1.7 or newer. One from before has no Files, and never says it's signed
if($identity.Signed -eq $true)
{
    $signatureShapes = [ordered]@{ Thumbprint = '^[0-9a-f]{64}$'; SignedFrom = '^v.'; SignedFromRunId = '^\d+$'; UnsignedPackageSHA256 = '^[0-9a-f]{64}$' }
    foreach($field in $signatureShapes.Keys)
    {
        if("$($identity.Signature.$field)" -notmatch $signatureShapes[$field]){ $problems.Add("Signed is true, but Signature has no $field") }
    }
}
if($identity.Sbom -and ("$($identity.Sbom.SHA256)" -notmatch '^[0-9a-f]{64}$' -or !$identity.Sbom.Name)){ $problems.Add('Sbom should have a Name and a SHA256') }
$files = if($identity.Files -is [Collections.IDictionary]){ $identity.Files }
if($files)
{
    foreach($name in $files.Keys){ if("$($files[$name])" -notmatch '^[0-9a-f]{64}$'){ $problems.Add("Files has '$($files[$name])' for $name, which isn't a SHA256") } }
    #The names and hashes agree with the one hash over them, and with the two recorded on their own
    [string[]]$names = @($files.Keys)
    [Array]::Sort($names, [StringComparer]::Ordinal)
    $lines = foreach($name in $names){ "$($files[$name])  $name" }
    $contentHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes((($lines -join "`n") + "`n")))).ToLower()
    if($identity.ContentSHA256 -cne $contentHash){ $problems.Add("ContentSHA256 is '$($identity.ContentSHA256)', but the files listed come to $contentHash") }
    foreach($extension in 'Psd1', 'Psm1')
    {
        $name = "$($identity.ModuleName).$($extension.ToLower())"
        if("$($files[$name])" -cne "$($identity["$($extension)SHA256"])"){ $problems.Add("$($extension)SHA256 isn't the hash Files has for $name") }
    }
}
if($Tag)
{
    $checked.Add('Tag')
    if($identity.Tag -cne $Tag){ $problems.Add("The release is $($identity.Tag), not $Tag, the tag expected") }
}

if($ModuleBase)
{
    $moduleName = "$($identity.ModuleName)"
    $moduleFiles = @{}
    foreach($extension in 'psd1', 'psm1')
    {
        $found = Get-ChildItem -LiteralPath $ModuleBase -File -ErrorAction Ignore | Where-Object { $_.Name -ieq "$moduleName.$extension" } | Select-Object -First 1
        if($found){ $moduleFiles[$extension] = $found }else{ $problems.Add("$moduleName.$extension isn't in $ModuleBase") }
    }
    #The files, against the hashes the release recorded
    foreach($extension in $moduleFiles.Keys | Sort-Object)
    {
        $expected = $identity["$((Get-Culture).TextInfo.ToTitleCase($extension))SHA256"]
        $actual = (Get-FileHash -LiteralPath $moduleFiles[$extension].FullName -Algorithm SHA256).Hash.ToLower()
        if($actual -ne $expected){ $problems.Add("$($moduleFiles[$extension].Name) has SHA256 $actual, but release.json has $expected") }
    }
    if($moduleFiles.Count){ $checked.Add('Files') }
    #And every other file, where the release recorded them
    if($files)
    {
        $root = (Resolve-Path -LiteralPath $ModuleBase -ErrorAction Stop).ProviderPath.TrimEnd('\', '/')
        #Older packaging wrote some characters in a name with escapes, such as %20 for a space, which an install can undo
        $recordedNames = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        foreach($name in $files.Keys){ $recordedNames[[uri]::UnescapeDataString($name)] = $name }
        foreach($name in $files.Keys){ $recordedNames[$name] = $name }
        $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        #-Force, as a file whose name starts with a dot is hidden on Linux and macOS
        foreach($item in Get-ChildItem -LiteralPath $root -File -Recurse -Force)
        {
            $relative = $item.FullName.Substring($root.Length + 1).Replace('\', '/')
            #Never in the release: what an install writes, and the package's own .nuspec, which one from GitHub Packages keeps
            if($relative -in 'PSGetModuleInfo.xml', "$($identity.ModuleName).nuspec"){ continue }
            if(!$recordedNames.ContainsKey($relative)){ $problems.Add("$relative is in $ModuleBase, but isn't in the release"); continue }
            $recordedName = $recordedNames[$relative]
            $null = $seen.Add($recordedName)
            #The .psd1 and .psm1 were compared above
            if($item.FullName -in @($moduleFiles.Values.FullName)){ continue }
            $actual = (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLower()
            if($actual -ne $files[$recordedName]){ $problems.Add("$relative has SHA256 $actual, but release.json has $($files[$recordedName])") }
        }
        foreach($name in $files.Keys | Where-Object { !$seen.Contains($_) -and $_ -notin "$moduleName.psd1", "$moduleName.psm1" }){ $problems.Add("$name is in the release, but isn't in $ModuleBase") }
        $checked.Add('EveryFile')
    }
    #Where each of the three records the release. Only what the build recorded is compared. Signing a copy leaves the
    #build's record as it is, so that names the run that built it, not the one that signed it
    $built = @{ Commit = $identity.Commit; Repository = $identity.Repository; RunId = $(if($identity.Signed -eq $true){ $identity.Signature.SignedFromRunId }else{ $identity.RunId }) }
    $compare = {
        param([string]$Where, [hashtable]$Recorded)
        foreach($field in 'Commit', 'RunId', 'Repository')
        {
            if($Recorded[$field] -and "$($Recorded[$field])" -ne "$($built[$field])")
            {
                $problems.Add("The $Where records $field $($Recorded[$field]), but release.json has $($built[$field])")
            }
        }
    }
    if($moduleFiles.psd1)
    {
        try{
            $manifest = Import-PowerShellDataFile -LiteralPath $moduleFiles.psd1.FullName -ErrorAction Stop
            $checked.Add('Manifest')
            $manifestVersion = "$($manifest.ModuleVersion)$(if($manifest.PrivateData.PSData.Prerelease){ "-$($manifest.PrivateData.PSData.Prerelease)" })"
            if($semver -and $manifestVersion -ne "$semver"){ $problems.Add("The manifest is version $manifestVersion, but release.json has $semver") }
            if($manifest.PrivateData.ModuleForge.SignedFrom -and "$($manifest.PrivateData.ModuleForge.SignedFrom)" -cne "$($identity.Signature.SignedFrom)"){ $problems.Add("The manifest says it's a signed copy of $($manifest.PrivateData.ModuleForge.SignedFrom), but release.json has '$($identity.Signature.SignedFrom)'") }
            $source = $manifest.PrivateData.ModuleForge.Source
            if($source -is [Collections.IDictionary] -and $source.Commit)
            {
                $checked.Add('ManifestSource')
                & $compare 'manifest' @{ Commit = $source.Commit; RunId = $source.RunId; Repository = $source.Repository }
            }
        }catch{
            $problems.Add("$($moduleFiles.psd1.Name) isn't a manifest this script can read: $($_.Exception.Message)")
        }
    }
    if($moduleFiles.psm1)
    {
        #The header is the comment the build writes at the top of the .psm1
        $header = @(Get-Content -LiteralPath $moduleFiles.psm1.FullName -TotalCount 40)
        $end = [array]::FindIndex($header, [Predicate[string]]{ param($l) $l.Trim() -eq '#>' })
        $recorded = @{}
        if($header.Count -and $header[0].Trim() -eq '<#' -and $end -gt 0)
        {
            foreach($line in $header[1..($end - 1)])
            {
                if($line -match '^\s*Source (?<field>Commit|RunId|Repository):\s*(?<value>\S+)\s*$'){ $recorded[$Matches.field] = $Matches.value }
            }
        }
        if($recorded.Count)
        {
            $checked.Add('Header')
            & $compare '.psm1 header' $recorded
        }
    }
}

$result = [PSCustomObject]@{
    Passed = $problems.Count -eq 0
    Identity = [PSCustomObject]$identity
    Checked = @($checked)
    Problems = @($problems)
}
if($FailOnProblem -and !$result.Passed)
{
    throw "Release $($identity.Tag) doesn't check out against $($file.FullName):`n$($problems -join "`n")"
}
$result
