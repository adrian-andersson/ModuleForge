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
        and the SHA256 of the .psd1 and .psm1 against release.json. A project that doesn't record its source,
        as sourceProvenance allows, has no commit in the manifest or header to compare, and Checked says so.
        If anything differs, something changed the release after it was made.

        Manifests are read as data, so nothing in them runs. Needs only PowerShell: it does not import or depend
        on ModuleForge.

    .EXAMPLE
        $path = ./scripts/Get-MFReleaseIdentity.ps1 -RunId $env:RUN_ID -Destination $env:RUNNER_TEMP/release-identity
        $release = ./scripts/Test-MFReleaseIdentity.ps1 -Path $path -FailOnProblem
        $release.Identity.Tag

        Reads the identity of the release the run made, and stops if it isn't one this script reads.

    .EXAMPLE
        ./scripts/Test-MFReleaseIdentity.ps1 -Path ./release.json -Tag v1.2.0 -ModuleBase $installed.ModuleBase -FailOnProblem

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
    if($identity.Tag -cne "v$semver"){ $problems.Add("Tag $($identity.Tag) isn't v$semver, its version") }
    if($identity.Prerelease -is [bool] -and $identity.Prerelease -ne [bool]$semver.PreReleaseLabel){ $problems.Add("Prerelease is $($identity.Prerelease), but version $semver $(if($semver.PreReleaseLabel){ 'is' }else{ 'isn''t' }) a prerelease") }
}
if($Tag)
{
    $checked.Add('Tag')
    if($identity.Tag -cne $Tag){ $problems.Add("The release is $($identity.Tag), not $Tag, the tag expected") }
}

if($ModuleBase)
{
    $moduleName = "$($identity.ModuleName)"
    $files = @{}
    foreach($extension in 'psd1', 'psm1')
    {
        $found = Get-ChildItem -LiteralPath $ModuleBase -File -ErrorAction Ignore | Where-Object { $_.Name -ieq "$moduleName.$extension" } | Select-Object -First 1
        if($found){ $files[$extension] = $found }else{ $problems.Add("$moduleName.$extension isn't in $ModuleBase") }
    }
    #The files, against the hashes the release recorded
    foreach($extension in $files.Keys | Sort-Object)
    {
        $expected = $identity["$((Get-Culture).TextInfo.ToTitleCase($extension))SHA256"]
        $actual = (Get-FileHash -LiteralPath $files[$extension].FullName -Algorithm SHA256).Hash.ToLower()
        if($actual -ne $expected){ $problems.Add("$($files[$extension].Name) has SHA256 $actual, but release.json has $expected") }
    }
    if($files.Count){ $checked.Add('Files') }
    #Where each of the three records the release. Only what the build recorded is compared
    $compare = {
        param([string]$Where, [hashtable]$Recorded)
        foreach($field in 'Commit', 'RunId', 'Repository')
        {
            if($Recorded[$field] -and "$($Recorded[$field])" -ne "$($identity[$field])")
            {
                $problems.Add("The $Where records $field $($Recorded[$field]), but release.json has $($identity[$field])")
            }
        }
    }
    if($files.psd1)
    {
        try{
            $manifest = Import-PowerShellDataFile -LiteralPath $files.psd1.FullName -ErrorAction Stop
            $checked.Add('Manifest')
            $manifestVersion = "$($manifest.ModuleVersion)$(if($manifest.PrivateData.PSData.Prerelease){ "-$($manifest.PrivateData.PSData.Prerelease)" })"
            if($semver -and $manifestVersion -ne "$semver"){ $problems.Add("The manifest is version $manifestVersion, but release.json has $semver") }
            $source = $manifest.PrivateData.ModuleForge.Source
            if($source -is [Collections.IDictionary] -and $source.Commit)
            {
                $checked.Add('ManifestSource')
                & $compare 'manifest' @{ Commit = $source.Commit; RunId = $source.RunId; Repository = $source.Repository }
            }
        }catch{
            $problems.Add("$($files.psd1.Name) isn't a manifest this script can read: $($_.Exception.Message)")
        }
    }
    if($files.psm1)
    {
        #The header is the comment the build writes at the top of the .psm1
        $header = @(Get-Content -LiteralPath $files.psm1.FullName -TotalCount 40)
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
