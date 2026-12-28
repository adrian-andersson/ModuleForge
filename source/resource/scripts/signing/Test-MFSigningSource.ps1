<#
    .SYNOPSIS
        Checks a release's package is exactly what was released, before Simple Signing signs a copy of it.

    .DESCRIPTION
        A signature says the organisation vouches for these files, so this checks everything it can first, and names
        every difference it finds. It's given what the Build and Release run left in its artifacts, and what the platform
        says about the release from elsewhere, so a change to one of them shows against the others:
          - release.json is the same in both artifacts, is one Test-MFReleaseIdentity.ps1 reads, and names the run, the
            commit and the module expected. It isn't already a signed release
          - the package, the SBOM and the change log have the SHA256 release.json gives
          - every file in the package has the SHA256 release.json gives, with none added or missing, and the manifest and
            the .psm1's header record the same version, commit and run
          - the release page gives the same checksums, and the files on it have the same SHA256, where the platform says

        It also works out the version the signed copy gets, as a feed holds one package for each version: the next patch
        after a stable release, or the next prerelease after a prerelease. So only the newest release can be signed, as
        otherwise older code would get a version that's taken, or that looks newest.

        This doesn't check where the run came from, which a workflow does first, such as with Get-MFSigningRun.ps1 on
        GitHub. Files from one run always agree with each other, even when the run itself was forged.

        Needs only PowerShell: it does not import or depend on ModuleForge.

    .EXAMPLE
        ./scripts/signing/Test-MFSigningSource.ps1 -Folder $run.PackageFolder -IdentityPath $run.IdentityPath -ModuleName MyModule -RunId $run.RunId -Commit $run.Commit -ExistingTag $run.Tags -ReleaseNotes $run.ReleaseNotes -AssetSHA256 $run.AssetSHA256 -FailOnProblem

        Stops unless the release checks out and can be signed, naming each problem.

    .OUTPUTS
        [PSCustomObject] - Passed, Checked, Problems, Identity, PackagePath, and NextVersion, the signed copy's version

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #The folder holding what the build handed over: the package, release.json and bom.json, and the change log on GitHub
    [Parameter(Mandatory)]
    [string]$Folder,
    #The release.json the run uploaded once the release existed
    [Parameter(Mandatory)]
    [string]$IdentityPath,
    #The module's name, as moduleForgeConfig.xml has it
    [Parameter(Mandatory)]
    [string]$ModuleName,
    #The run the artifacts came from
    [Parameter(Mandatory)]
    [string]$RunId,
    #The commit that run built, as the platform says
    [Parameter(Mandatory)]
    [string]$Commit,
    #Every version tag in the repository
    [Parameter(Mandatory)]
    [string[]]$ExistingTag,
    #The release's tag, when one was asked for
    [Parameter()]
    [string]$Tag,
    #The release page's text, where the platform has one
    [Parameter()]
    [string]$ReleaseNotes,
    #The SHA256 the platform gives for each file on the release page, by name, where it has one
    [Parameter()]
    [Collections.IDictionary]$AssetSHA256,
    #Throw when there are problems, naming each
    [Parameter()]
    [switch]$FailOnProblem
)

$problems = [Collections.Generic.List[string]]::new()
$checked = [Collections.Generic.List[string]]::new()
$shaOf = { param([string]$Path) if(Test-Path -LiteralPath $Path -PathType Leaf){ (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLower() }else{ 'none, as it''s missing' } }
$compare = { param([string]$What, [string]$Expected) $actual = & $shaOf (Join-Path -Path $Folder -ChildPath $What); if($actual -cne $Expected){ $problems.Add("$What has SHA256 $actual, but release.json has $Expected") } }

$packages = @(Get-ChildItem -LiteralPath $Folder -Filter '*.nupkg' -File)
if($packages.Count -ne 1){ throw "Expected one package from run $RunId, but it left $($packages.Count)" }
$package = $packages[0]
if((& $shaOf (Join-Path -Path $Folder -ChildPath 'release.json')) -cne (& $shaOf $IdentityPath)){ $problems.Add('The release.json handed over with the package isn''t the one the run uploaded once it had released') }

$working = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfSource-$([guid]::NewGuid().ToString('n'))"
$null = New-Item -ItemType Directory -Path $working
try{
    #The module as an install leaves it: without what a package has of its own. A name can't take a file outside the folder
    $zip = [IO.Compression.ZipFile]::OpenRead($package.FullName)
    try{
        foreach($entry in $zip.Entries)
        {
            $name = $entry.FullName.Replace('\', '/')
            if($name.EndsWith('/') -or $name -in "$ModuleName.nuspec", '[Content_Types].xml', '_rels/.rels' -or $name -match '^package/services/metadata/core-properties/[^/]+\.psmdcp$'){ continue }
            $path = [IO.Path]::GetFullPath((Join-Path -Path $working -ChildPath $name))
            if(!$path.StartsWith("$([IO.Path]::GetFullPath($working))$([IO.Path]::DirectorySeparatorChar)", [StringComparison]::Ordinal)){ throw "$($package.Name) has a file named $name, which is outside the module" }
            $null = New-Item -ItemType Directory -Path (Split-Path -Path $path -Parent) -Force
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $path)
        }
    }finally{
        $zip.Dispose()
    }
    $identitySplat = @{ Path = $IdentityPath; ModuleBase = $working }
    if($Tag){ $identitySplat.Tag = $Tag }
    $release = & (Join-Path -Path $PSScriptRoot -ChildPath '../release-checks/Test-MFReleaseIdentity.ps1') @identitySplat
}finally{
    Remove-Item -LiteralPath $working -Recurse -Force -ErrorAction SilentlyContinue
}
$identity = $release.Identity
foreach($line in $release.Problems){ $problems.Add($line) }
foreach($item in $release.Checked){ $checked.Add($item) }

if($identity.Signed){ $problems.Add("$($identity.Tag) is signed already") }
if($identity.ModuleName -cne $ModuleName){ $problems.Add("release.json is for $($identity.ModuleName), not $ModuleName") }
if("$($identity.RunId)" -cne $RunId){ $problems.Add("release.json says run $($identity.RunId) made it, but it came from run $RunId") }
if($identity.Commit -cne $Commit){ $problems.Add("release.json says it was built from $($identity.Commit), but run $RunId built $Commit") }
$checked.Add('Run')
#Older releases have no list of files, so nothing would vouch for resource/ or bin/
if(!$identity.Files){ $problems.Add("$($identity.Tag)'s release.json doesn't list its files, so they can't all be checked. Release with Build and Release from ModuleForge 1.7 or newer first") }

if($package.Name -cne $identity.Package.Name){ $problems.Add("The package is $($package.Name), but release.json has $($identity.Package.Name)") }
& $compare $package.Name "$($identity.Package.SHA256)"
if($identity.Sbom){ & $compare 'bom.json' "$($identity.Sbom.SHA256)" }
if($identity.ChangeLogSHA256){ & $compare 'changelog.md' "$($identity.ChangeLogSHA256)" }
$checked.Add('Artifacts')

if($PSBoundParameters.ContainsKey('ReleaseNotes'))
{
    foreach($expected in @(
        @{ Line = "$ModuleName.psd1: $($identity.Psd1SHA256)"; Name = 'the .psd1' }
        @{ Line = "$ModuleName.psm1: $($identity.Psm1SHA256)"; Name = 'the .psm1' }
        @{ Line = "Every file, as one hash: $($identity.ContentSHA256)"; Name = 'every file' }
    ))
    {
        #A line of its own, so text in a change log that only mentions a hash doesn't count
        if($ReleaseNotes -cnotmatch "(?m)^\s*$([regex]::Escape($expected.Line))\s*$"){ $problems.Add("The release page doesn't give the checksum release.json has for $($expected.Name)") }
    }
    $checked.Add('ReleasePage')
}
if($AssetSHA256)
{
    foreach($name in $package.Name, 'release.json', 'bom.json')
    {
        if(!$AssetSHA256.Contains($name)){ $problems.Add("The release page has no $name"); continue }
        $actual = & $shaOf (Join-Path -Path $Folder -ChildPath $name)
        if($AssetSHA256[$name] -cne $actual){ $problems.Add("$name on the release page has SHA256 $($AssetSHA256[$name]), but the run made $actual") }
    }
    $checked.Add('ReleaseFiles')
}

#The version for the signed copy. ModuleForge's own prereleases are <label>v<number>, as Get-MFNextSemver counts them
$nextVersion = $null
$semver = "$($identity.Version)" -as [semver]
if($semver)
{
    if(!$semver.PreReleaseLabel)
    {
        $nextVersion = "$($semver.Major).$($semver.Minor).$($semver.Patch + 1)"
    }elseif($semver.PreReleaseLabel -match '^(?<label>.+v)(?<number>\d+)$'){
        $nextVersion = "$($semver.Major).$($semver.Minor).$($semver.Patch)-$($Matches.label)$('{0:d3}' -f ([int]$Matches.number + 1))"
    }else{
        $problems.Add("$semver isn't a prerelease ModuleForge counts, such as prev003, so there's no next one for a signed copy")
    }
    if($identity.Tag -cnotin $ExistingTag){ $problems.Add("There's no tag $($identity.Tag)") }
    #Only whole versions count, as in Build and Release: PowerShell would read a v2 tag as 2.0.0
    $semverTag = '^v?(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(-(0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*)(\.(0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*))*)?(\+[0-9a-zA-Z-]+(\.[0-9a-zA-Z-]+)*)?\z'
    $newer = @($ExistingTag | Where-Object { $_ -cmatch $semverTag -and [semver]($_ -replace '^v', '') -gt $semver } | Sort-Object -Property { [semver]($_ -replace '^v', '') })
    if($newer -and $newer[0] -ceq "v$nextVersion+signed")
    {
        $problems.Add("$($identity.Tag) is signed already, as $($newer[0])")
    }elseif($newer){
        $problems.Add("$($newer[-1]) is newer than $($identity.Tag), and only the newest release can be signed, as its signed copy takes the next version. Run Build and Release again, and sign that")
    }
    $checked.Add('Newest')
}

$result = [PSCustomObject]@{
    Passed = $problems.Count -eq 0
    Checked = @($checked)
    Problems = @($problems)
    Identity = $identity
    PackagePath = $package.FullName
    NextVersion = $nextVersion
}
if($FailOnProblem -and !$result.Passed){ throw "$($identity.Tag) can't be signed:`n$($problems -join "`n")" }
$result
