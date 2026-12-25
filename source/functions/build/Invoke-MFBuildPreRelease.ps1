function Invoke-MFBuildPreRelease
{

    <#
        .SYNOPSIS
            Builds the project locally, as a version no release can have, and can import it to try straight away.

        .DESCRIPTION
            Builds the project with Build-MFProject, from anywhere inside it, as it finds the project root by walking up to
            moduleForgeConfig.xml.

            Local builds are version 0.0.0, with a zprev prerelease that counts up with each build: 0.0.0-zprev001, then
            0.0.0-zprev002, read from the last build in the build folder. So a local build is never mistaken for a release:
            0.0.0 sorts below every real version, and can't clash with a version Build and Release makes. -Version builds a
            version you choose instead.

            -Import removes the module from the session, if it's loaded, and imports the new build, so the session runs
            what's in source/. Validators, which the build loads through ScriptsToProcess, are loaded into the session that
            ran this, as a top-level Import-Module would, so functions using them work straight away.

            PowerShell can't reload classes or enums in a session that has already loaded them, so
            importing again, into a session that had the module, warns when the project has classes, enums or validators:
            start a new session to use changes to them, or use Invoke-MFPreFlight, which builds in a new process.

            Returns the version it built.

            Before ModuleForge 1.5.0, this built the next prerelease of the project's own version, such as 1.2.0-prev004.

        .EXAMPLE
            Invoke-MFBuildPreRelease -Import

            #### DESCRIPTION
            Builds the next local version, and imports it into the session.

            #### OUTPUT
            Major  Minor  Patch  PreReleaseLabel BuildLabel
            -----  -----  -----  --------------- ----------
            0      0      0      zprev003

        .EXAMPLE
            Invoke-MFBuildPreRelease -ModulePath 'C:\Projects\MyModule' -Version 0.0.0-zprev001

            #### DESCRIPTION
            Builds the project in C:\Projects\MyModule as 0.0.0-zprev001, starting the count again.

            #### OUTPUT
            Major  Minor  Patch  PreReleaseLabel BuildLabel
            -----  -----  -----  --------------- ----------
            0      0      0      zprev001

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFDynamicCodeScriptBlock', '', Justification = "Dot-sources the ScriptsToProcess of the module it has just built, named in that build's own manifest, in the caller's scope, as a top-level import would")]
    [OutputType([semver])]
    PARAM(
        #Root path of the module. Searches upward from the current working directory if not supplied
        [Parameter(ValueFromPipeline,ValueFromPipelineByPropertyName)]
        [alias('Path')]
        [string]$ModulePath,
        #The version to build, as a semantic version, in place of the next 0.0.0-zprev
        [Parameter()]
        [ValidateScript({ [bool](ConvertTo-MFSemver -InputObject $_) }, ErrorMessage = "'{0}' isn't a semantic version. Give major.minor.patch, with an optional -prerelease, such as 0.0.0-zprev001")]
        [string]$Version,
        #Remove the module from the session and import the new build
        [switch]$Import,
        #The folder to put the module's folder in, instead of the project's build folder. Invoke-MFPreFlight gives a temporary one
        [Parameter(DontShow)]
        [string]$OutputFolder,
        #Name of the ModuleForge config file
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        #The local builds' prerelease label, before its v and counter. z sorts it after other labels on the same version
        $localLabel = 'zpre'
    }
    process{
        $getRootSplat = @{ConfigFile = $ConfigFile}
        if($ModulePath){$getRootSplat.ModulePath = $ModulePath}
        $root = Get-MFProjectRoot @getRootSplat
        write-verbose "Project root: $root"

        if($Version)
        {
            $nextVersion = ConvertTo-MFSemver -InputObject $Version
        }else{
            #Count on from the last local build, or start at 001 when there isn't one, or the last build was something else
            $lastBuild = try{ Get-MFLatestSemverFromBuildManifest -ModulePath $root -ConfigFile $ConfigFile -ErrorAction Stop }catch{ $null }
            $isLocalBuild = $lastBuild -and $lastBuild.Major -eq 0 -and $lastBuild.Minor -eq 0 -and $lastBuild.Patch -eq 0 -and "$($lastBuild.PreReleaseLabel)" -match "^$($localLabel)v\d+$"
            $nextVersion = if($isLocalBuild)
            {
                Get-MFNextSemver -Version $lastBuild -PreRelease -PreReleaseLabel $localLabel
            }else{
                [semver]::new(0, 0, 0, "$($localLabel)v001")
            }
        }
        write-verbose "Building $nextVersion"
        #Only the version is returned. Build-MFProject reports what it did on the information stream
        $null = Build-MFProject -Version $nextVersion -ModulePath $root -ConfigFile $ConfigFile -OutputFolder $OutputFolder

        if($Import)
        {
            $moduleName = (Read-MFProjectConfig -Path (Join-Path -Path $root -ChildPath $ConfigFile)).moduleName
            $buildFolder = if($OutputFolder){ $OutputFolder }else{ Join-Path -Path $root -ChildPath 'build' }
            $manifest = Join-Path -Path $buildFolder -ChildPath $moduleName -AdditionalChildPath "$moduleName.psd1"
            #An old copy left loaded would hide the new build's changes. Classes from it can only be stale if there was one
            $wasLoaded = [bool](Get-Module -Name $moduleName)
            #It may not be loaded, which is fine: this only makes sure no old copy is
            Remove-Module -Name $moduleName -ErrorAction SilentlyContinue
            #ScriptsToProcess, which carry the validators, run in the scope that calls Import-Module. Here that's ModuleForge's
            #own, where the session can't see them. So run them first in the caller's scope, as a top-level import would
            $manifestFolder = Split-Path -Path $manifest -Parent
            foreach($script in @((Import-PowerShellDataFile -LiteralPath $manifest).ScriptsToProcess | Where-Object { $_ }))
            {
                $scriptPath = Join-Path -Path $manifestFolder -ChildPath $script
                write-verbose "Running $script in the caller's scope"
                $dotSource = [scriptblock]::Create(". '$($scriptPath.Replace("'", "''"))'")
                $null = $PSCmdlet.SessionState.InvokeCommand.InvokeScript($PSCmdlet.SessionState, $dotSource, @())
            }
            #-Global, or the module is only imported into ModuleForge's own scope
            Import-Module -Name $manifest -Force -Global
            write-verbose "Imported $moduleName $nextVersion"

            $typeFiles = if($wasLoaded)
            {
                foreach($folder in 'classes','enums','validationClasses')
                {
                    Get-ChildItem -Path (Join-Path -Path $root -ChildPath 'source' -AdditionalChildPath $folder) -Filter '*.ps1' -File -Recurse -ErrorAction Ignore |
                        Where-Object { $_.Name -notlike '*.Tests.ps1' }
                }
            }
            if($typeFiles)
            {
                Write-Warning "$moduleName has classes, enums or validators, and PowerShell keeps the ones it first loaded for the rest of the session. Start a new session to use changes to them, or check with Invoke-MFPreFlight, which builds in a new process"
            }
        }
        $nextVersion
    }
}
