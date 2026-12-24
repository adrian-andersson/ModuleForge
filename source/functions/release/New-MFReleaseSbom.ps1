function New-MFReleaseSbom
{

    <#
        .SYNOPSIS
            Writes a release's SBOM, a list of what's in the module and what built it, as CycloneDX JSON.

        .DESCRIPTION
            An SBOM, a software bill of materials, is a file other tools read, such as a vulnerability scanner or an
            inventory. This one is a conversion, not a scan: everything about the module comes from the package itself. ModuleForge
            records what each release was built with in the manifest, and this writes that record in the CycloneDX 1.6
            format.

            It holds:
              - the module: its name, version and author, the package's SHA256, and, as a property, ContentSHA256, the
                one hash over every file that release.json and the release notes give
              - what the module needs when it runs, with the scope 'required', and which module needs which
              - what only built and tested it, such as Pester and ModuleForge, with the scope 'excluded', which is CycloneDX's word for a
                component that isn't there at runtime. A scanner can leave them out by it
              - each file under bin/, inside the module, with its SHA256. For a .NET assembly, its name and version, and
                who its signature names, too. Nothing records where a binary came from, so its origin is 'unknown'
              - for a signed copy, the release it's a copy of, as its ancestor in CycloneDX's pedigree, with the SHA256 of
                that release's package

            A module from PSGallery has a package URL, which is how a scanner looks it up. One from another feed has only
            the feed's name, as its address can name an organisation. The released module has none either: a NuGet package
            URL without an address means nuget.org, where another package could have the same name.

            The hash of a dependency is of its files as they were installed, not of a package, so it's a property,
            moduleforge:contentSHA256, not one of CycloneDX's own hashes, which a tool would compare with a download.

            Nothing in the package runs or is loaded: the manifest and any assembly are read as data. Build and
            Release runs this. Sign Release runs the same code as a script, scripts/signing/New-MFReleaseSbom.ps1, so nothing
            has to be installed beside the signing key.

        .EXAMPLE
            New-MFReleaseSbom -PackagePath $package.FullName -ModuleName MyModule -Path (Join-Path $env:RUNNER_TEMP 'handover/bom.json')

            Writes bom.json for the package.

        .OUTPUTS
            [PSCustomObject] - Path, SHA256, Dependencies, BuildTools and BinFiles, the last three as counts

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Release')]
    [OutputType([PSCustomObject])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFDynamicCodePath', '', Justification = "Runs ModuleForge's own resource/scripts/signing/New-MFReleaseSbom.ps1, which ships with the module")]
    PARAM(
        #The .nupkg being released: the signed one, when the release is signed
        [Parameter(Mandatory)]
        [string]$PackagePath,
        #The module's name, whose .psd1 is at the root of the package
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z0-9_][A-Za-z0-9_.-]*$')]
        [string]$ModuleName,
        #Where to write it, such as bom.json in the folder handed to the release job
        [Parameter(Mandatory)]
        [string]$Path,
        #For a signed copy: the tag of the release it's a copy of
        [Parameter(Mandatory, ParameterSetName = 'Signed')]
        [ValidatePattern('^v\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$')]
        [string]$SignedFrom,
        #For a signed copy: the SHA256 of that release's package
        [Parameter(Mandatory, ParameterSetName = 'Signed')]
        [ValidatePattern('^[0-9a-fA-F]{64}$')]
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
        $script = Join-Path -Path $moduleRoot -ChildPath 'resource' -AdditionalChildPath 'scripts','signing','New-MFReleaseSbom.ps1'
    }
    process{
        if(!$PSCmdlet.ShouldProcess($Path, 'Write the SBOM')){ return }
        $splat = @{}
        foreach($name in $PSBoundParameters.Keys.Where({ $_ -notin 'WhatIf','Confirm' })){ $splat[$name] = $PSBoundParameters[$name] }
        & $script @splat
    }
}
