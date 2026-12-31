<#
    .SYNOPSIS
        Writes release.json: the exact identity of a release, for the workflows that run after it.

    .DESCRIPTION
        Build and Release's build job runs this as it hands over the package, and puts the file beside it. The
        release job checks it against what the build job reported, and once the release exists, uploads it as the
        release-identity artifact of its run. The workflows that run after a release, such as Build Test, Docs
        Update and the PSGallery release, read it from the run that started them, with Test-MFReleaseIdentity.ps1,
        rather than picking the newest release from the list, which can be another release when two runs are close
        together.

        It holds the release's tag and version, the commit built, the package's name and SHA256, the SHA256 of the
        module's .psd1 and .psm1 inside the package and of the change log, whether the release is signed, and the
        repository, run and attempt that made it. Azure DevOps hands over no change log, so its ChangeLogSHA256 is
        empty. Any user name or password in the repository's address is left out. Nothing in it is secret.

        With -PackagePath, it reads the package itself, and ties release.json to it: the package, .psd1 and .psm1 have
        to have the SHA256 given for each, and it records the SHA256 of every file in the module, resource/ included,
        in Files. ContentSHA256 is one hash over all of them, worked out as Get-MFDependencyRecord.ps1 does for a
        dependency, so it's also what another project's build records for this module. The files a .nupkg has of its
        own, such as its .nuspec, are left out, as they aren't the module's.

        With -SbomPath, it names the release's SBOM, from New-MFReleaseSbom.ps1, with its SHA256.

        A signed release has the same tag and version as an unsigned one. Signature then holds who signed it, their
        certificate's thumbprint, the file with the public certificates, and the SHA256 of the package before it was signed.

        Each value is checked before anything is written, so a malformed value fails the release job rather than
        a later workflow. Needs only PowerShell: it does not import or depend on ModuleForge.

    .EXAMPLE
        ./scripts/signing/New-MFReleaseIdentity.ps1 -Path $env:RUNNER_TEMP/release-identity/release.json -ModuleName MyModule -Version 1.2.0-prev003 -Commit $env:COMMIT -PackageName MyModule.1.2.0-prev003.nupkg -PackageSHA256 $env:PACKAGE_SHA256 -Psd1SHA256 $env:PSD1_SHA256 -Psm1SHA256 $env:PSM1_SHA256 -ChangeLogSHA256 $env:CHANGELOG_SHA256 -Repository https://github.com/owner/MyModule -RunId $env:GITHUB_RUN_ID -RunAttempt $env:GITHUB_RUN_ATTEMPT

        Writes the identity of release v1.2.0-prev003, and returns it.

    .OUTPUTS
        [PSCustomObject] - the identity written

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #Where to write release.json. Its folder is made if it's missing
    [Parameter(Mandatory)]
    [string]$Path,
    #The module's name, as moduleForgeConfig.xml has it
    [Parameter(Mandatory)]
    [string]$ModuleName,
    #The version released, such as 1.2.0-prev003, with or without the tag's leading v
    [Parameter(Mandatory)]
    [string]$Version,
    #The commit built and tagged, as a full 40-character SHA
    [Parameter(Mandatory)]
    [string]$Commit,
    #The package's file name
    [Parameter(Mandatory)]
    [string]$PackageName,
    #SHA256 of the package
    [Parameter(Mandatory)]
    [string]$PackageSHA256,
    #SHA256 of the module's .psd1 inside the package
    [Parameter(Mandatory)]
    [string]$Psd1SHA256,
    #SHA256 of the module's .psm1 inside the package
    [Parameter(Mandatory)]
    [string]$Psm1SHA256,
    #SHA256 of the change log released with it, when there is one
    [Parameter()]
    [string]$ChangeLogSHA256,
    #The repository's address, such as https://github.com/owner/MyModule, as the build's provenance records it
    [Parameter(Mandatory)]
    [string]$Repository,
    #The run that made the release
    [Parameter(Mandatory)]
    [string]$RunId,
    #The attempt of that run
    [Parameter(Mandatory)]
    [string]$RunAttempt,
    #The package itself, to check against the hashes given, and to record every file in it
    [Parameter()]
    [string]$PackagePath,
    #The release's SBOM, bom.json, to name with its hash
    [Parameter()]
    [string]$SbomPath,
    #Who signed the package: the certificate's subject. A signed release needs all four of these, and any other has none
    [Parameter()]
    [string]$SigningSubject,
    #SHA256 thumbprint of the signing certificate
    [Parameter()]
    [string]$SigningThumbprint,
    #The public certificates released with it, signing-certificates.p7b, to name with their hash
    [Parameter()]
    [string]$SigningCertificatesPath,
    #SHA256 of the package before it was signed
    [Parameter()]
    [string]$UnsignedPackageSHA256
)

$problems = [Collections.Generic.List[string]]::new()
$semver = $Version -replace '^v', '' -as [semver]
if(!$semver){ $problems.Add("Version '$Version' isn't a semantic version") }
if($Commit -notmatch '^[0-9a-f]{40}$'){ $problems.Add("Commit '$Commit' isn't a full 40-character SHA") }
$signing = [ordered]@{ SigningSubject = $SigningSubject; SigningThumbprint = $SigningThumbprint; SigningCertificatesPath = $SigningCertificatesPath; UnsignedPackageSHA256 = $UnsignedPackageSHA256 }
$notGiven = @($signing.Keys | Where-Object { !$signing[$_] })
$isSigned = $notGiven.Count -lt $signing.Count
if($isSigned -and $notGiven){ $problems.Add("A signed release needs $($notGiven -join ', ') too") }
foreach($hash in @(
    @{ Name = 'PackageSHA256'; Value = $PackageSHA256 }
    @{ Name = 'Psd1SHA256'; Value = $Psd1SHA256 }
    @{ Name = 'Psm1SHA256'; Value = $Psm1SHA256 }
    if($ChangeLogSHA256){ @{ Name = 'ChangeLogSHA256'; Value = $ChangeLogSHA256 } }
    if($SigningThumbprint){ @{ Name = 'SigningThumbprint'; Value = $SigningThumbprint } }
    if($UnsignedPackageSHA256){ @{ Name = 'UnsignedPackageSHA256'; Value = $UnsignedPackageSHA256 } }
))
{
    if($hash.Value -notmatch '^[0-9a-fA-F]{64}$'){ $problems.Add("$($hash.Name) '$($hash.Value)' isn't a SHA256") }
}
#As the build's own record of its source has it: as written, or without its user name and password
$repositoryUri = $null
if([uri]::TryCreate($Repository.Trim(), [UriKind]::Absolute, [ref]$repositoryUri) -and $repositoryUri.Scheme -eq 'https')
{
    $Repository = $Repository.Trim()
    if($repositoryUri.UserInfo)
    {
        $builder = [UriBuilder]::new($repositoryUri)
        $builder.UserName = ''
        $builder.Password = ''
        $Repository = $builder.Uri.AbsoluteUri
    }
}else{
    $problems.Add("Repository '$Repository' isn't an https address")
}
if($RunId -notmatch '^\d+$'){ $problems.Add("RunId '$RunId' isn't a number") }
if($RunAttempt -notmatch '^\d+$'){ $problems.Add("RunAttempt '$RunAttempt' isn't a number") }

#Every file in the module, from the package that's released
$files = $null
$contentHash = $null
if($PackagePath)
{
    $package = Get-Item -LiteralPath $PackagePath -ErrorAction Stop
    $actual = (Get-FileHash -LiteralPath $package.FullName -Algorithm SHA256).Hash
    if($actual -ne $PackageSHA256){ $problems.Add("PackageSHA256 is '$PackageSHA256', but $($package.Name) has $($actual.ToLower())") }
    if($package.Name -cne $PackageName){ $problems.Add("PackageName is '$PackageName', but the package is $($package.Name)") }
    $found = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    $zip = [IO.Compression.ZipFile]::OpenRead($package.FullName)
    try{
        foreach($entry in $zip.Entries)
        {
            $name = $entry.FullName.Replace('\', '/')
            #A name ending in a slash is a folder. The rest are what a .nupkg has of its own
            if($name.EndsWith('/') -or $name -in "$ModuleName.nuspec", '[Content_Types].xml', '_rels/.rels' -or $name -match '^package/services/metadata/core-properties/[^/]+\.psmdcp$'){ continue }
            $stream = $entry.Open()
            try{
                #Add, not an index, so a package holding one name twice is an error, as which copy installs isn't clear
                $found.Add($name, [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($stream)).ToLower())
            }finally{
                $stream.Dispose()
            }
        }
    }finally{
        $zip.Dispose()
    }
    foreach($file in @{ Name = "$ModuleName.psd1"; Value = $Psd1SHA256 }, @{ Name = "$ModuleName.psm1"; Value = $Psm1SHA256 })
    {
        if(!$found.ContainsKey($file.Name)){ $problems.Add("$($package.Name) has no $($file.Name)") }
        elseif($found[$file.Name] -ne $file.Value){ $problems.Add("$($file.Name) in $($package.Name) has SHA256 $($found[$file.Name]), not $($file.Value)") }
    }
    #Typed, as sorting an untyped array sorts a copy of it
    [string[]]$names = @($found.Keys)
    [Array]::Sort($names, [StringComparer]::Ordinal)
    $files = [ordered]@{}
    foreach($name in $names){ $files[$name] = $found[$name] }
    $lines = foreach($name in $names){ "$($found[$name])  $name" }
    $contentHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes((($lines -join "`n") + "`n")))).ToLower()
}
$sbom = $null
if($SbomPath)
{
    $sbomFile = Get-Item -LiteralPath $SbomPath -ErrorAction Stop
    $content = Get-Content -LiteralPath $sbomFile.FullName -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    if($content.bomFormat -cne 'CycloneDX'){ $problems.Add("$($sbomFile.Name) isn't a CycloneDX SBOM") }
    $sbom = [ordered]@{ Name = $sbomFile.Name; Format = "CycloneDX $($content.specVersion)"; SHA256 = (Get-FileHash -LiteralPath $sbomFile.FullName -Algorithm SHA256).Hash.ToLower() }
}
$certificates = $null
if($SigningCertificatesPath)
{
    $certificatesFile = Get-Item -LiteralPath $SigningCertificatesPath -ErrorAction Stop
    $certificates = [ordered]@{ Name = $certificatesFile.Name; SHA256 = (Get-FileHash -LiteralPath $certificatesFile.FullName -Algorithm SHA256).Hash.ToLower() }
}
if($problems.Count)
{
    throw "Unable to write the release identity:`n$($problems -join "`n")"
}

$identity = [ordered]@{
    SchemaVersion = 1
    ModuleName = $ModuleName
    Version = "$semver"
    Tag = "v$semver"
    Prerelease = [bool]$semver.PreReleaseLabel
    Signed = $isSigned
    Commit = $Commit
    Package = [ordered]@{ Name = $PackageName; SHA256 = $PackageSHA256.ToLower() }
    Psd1SHA256 = $Psd1SHA256.ToLower()
    Psm1SHA256 = $Psm1SHA256.ToLower()
    ChangeLogSHA256 = if($ChangeLogSHA256){ $ChangeLogSHA256.ToLower() }else{ $null }
    ContentSHA256 = $contentHash
    Files = $files
    Sbom = $sbom
    #On one line, as a certificate's subject can't break a table or a log it's written in
    Signature = if($isSigned){ [ordered]@{ Subject = $SigningSubject -replace '[\r\n]+', ' '; Thumbprint = $SigningThumbprint.ToLower(); Certificates = $certificates; UnsignedPackageSHA256 = $UnsignedPackageSHA256.ToLower() } }else{ $null }
    Repository = $Repository
    RunId = $RunId
    RunAttempt = $RunAttempt
}
$folder = Split-Path -Path $Path -Parent
if($folder -and !(Test-Path -LiteralPath $folder)){ $null = New-Item -ItemType Directory -Path $folder -Force }
$json = $identity | ConvertTo-Json -Depth 4
[IO.File]::WriteAllText([IO.Path]::GetFullPath($Path, (Get-Location).ProviderPath), $json, [Text.UTF8Encoding]::new($false))
[PSCustomObject]$identity
