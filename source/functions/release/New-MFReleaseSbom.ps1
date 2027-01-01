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
              - the module: its name, version and author, the package's SHA256, and, as properties, the SHA256 of its .psd1 and
                .psm1, and ContentSHA256, the one hash over every file that release.json and the release notes give
              - how it was built, from the ModuleForge block in the module's manifest: when, the commit and run, and the
                environment. Each is a property whose name is where it is in the block, such as
                moduleforge:build:Source.Commit. What the block says of a dependency, a build tool or the ModuleForge that
                built it is on that one's own entry, with its hashes. The project's sourceProvenance setting decides what the
                block holds, so the SBOM says no more than the manifest does
              - moduleforge:buildRecordSHA256, the SHA256 of that block. It's over the block's text, from its @{ to its }, as
                UTF-8 with LF line endings, so a module has the same one before and after it's signed
              - what the module needs when it runs, with the scope 'required', and which module needs which
              - the author and licence each of them, and the module itself, gives in its manifest, where it gives one. A
                licence is its address, marked as declared, as nothing has read what's there
              - what only built and tested it, such as Pester and ModuleForge, with the scope 'excluded', which is CycloneDX's word for a
                component that isn't there at runtime. A scanner can leave them out by it
              - each file in the module, with its SHA256. For a .NET assembly under bin/, its name and version, and who its
                signature names, too. Nothing records where what's in bin/ came from, so its origin is 'unknown'

            A module from PSGallery has a package URL, which is how a scanner looks it up. One from another feed has only
            the feed's name, as its address can name an organisation. The released module has none either: a NuGet package
            URL without an address means nuget.org, where another package could have the same name.

            The hash of a dependency is of its files as they were installed, not of a package, so it's a property,
            moduleforge:contentSHA256, not one of CycloneDX's own hashes, which a tool would compare with a download.

            Nothing in the package runs or is loaded: the manifest and any assembly are read as data. Build and
            Release runs this. A release that's signed runs the same code as a script, scripts/signing/New-MFReleaseSbom.ps1, so
            nothing has to be installed beside the signing key.

        .EXAMPLE
            New-MFReleaseSbom -PackagePath $package.FullName -ModuleName MyModule -Path (Join-Path $env:RUNNER_TEMP 'handover/bom.json')

            Writes bom.json for the package.

        .OUTPUTS
            [PSCustomObject] - Path, SHA256, Dependencies, BuildTools and BinFiles, the last three as counts

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(SupportsShouldProcess)]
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
        [string]$Path
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="

        #In a test, the resource folder is the source's own
        $moduleRoot = if($mockPsScriptRoot){ $mockPsScriptRoot }else{ $PSScriptRoot }
        #The job that signs runs this script from the project, as nothing but reviewed files may run beside the key.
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
