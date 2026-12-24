function New-MFReleaseIdentity
{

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

            Sign Release writes one for the signed copy it makes, whose tag ends +signed, such as v1.2.1+signed. Signature then
            holds the signing certificate's thumbprint, and what it's a copy of: the release's tag, the run that made it, and
            the SHA256 of its package. RunId is Sign Release's own run, and Commit is the one that was built.

            Each value is checked before anything is written, so a malformed value fails the release job rather than
            a later workflow. Sign Release runs the same code as a script, scripts/signing/New-MFReleaseIdentity.ps1, so
            nothing has to be installed beside the signing key.

        .EXAMPLE
            New-MFReleaseIdentity -Path $env:RUNNER_TEMP/release-identity/release.json -ModuleName MyModule -Version 1.2.0-prev003 -Commit $env:COMMIT -PackageName MyModule.1.2.0-prev003.nupkg -PackageSHA256 $env:PACKAGE_SHA256 -Psd1SHA256 $env:PSD1_SHA256 -Psm1SHA256 $env:PSM1_SHA256 -ChangeLogSHA256 $env:CHANGELOG_SHA256 -Repository https://github.com/owner/MyModule -RunId $env:GITHUB_RUN_ID -RunAttempt $env:GITHUB_RUN_ATTEMPT

            Writes the identity of release v1.2.0-prev003, and returns it.

        .OUTPUTS
            [PSCustomObject] - the identity written

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([PSCustomObject])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFDynamicCodePath', '', Justification = "Runs ModuleForge's own resource/scripts/signing/New-MFReleaseIdentity.ps1, which ships with the module")]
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
        #The package is a signed copy. Needs SigningThumbprint, SignedFrom, SignedFromRunId and UnsignedPackageSHA256
        [Parameter()]
        [switch]$Signed,
        #SHA256 thumbprint of the signing certificate
        [Parameter()]
        [string]$SigningThumbprint,
        #The tag of the release it's a copy of
        [Parameter()]
        [string]$SignedFrom,
        #The Build and Release run that made that release
        [Parameter()]
        [string]$SignedFromRunId,
        #SHA256 of that release's package
        [Parameter()]
        [string]$UnsignedPackageSHA256
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        #In a test, the resource folder is the source's own
        $moduleRoot = if($mockPsScriptRoot){ $mockPsScriptRoot }else{ $PSScriptRoot }
        #Sign Release's signing job runs this script from the project, as nothing but reviewed files may run beside the key.
        #So the script is the one copy of the code, and this runs ModuleForge's own
        $script = Join-Path -Path $moduleRoot -ChildPath 'resource' -AdditionalChildPath 'scripts','signing','New-MFReleaseIdentity.ps1'
    }
    process{
        if(!$PSCmdlet.ShouldProcess($Path, 'Write release.json')){ return }
        $splat = @{}
        foreach($name in $PSBoundParameters.Keys.Where({ $_ -notin 'WhatIf','Confirm' })){ $splat[$name] = $PSBoundParameters[$name] }
        & $script @splat
    }
}
