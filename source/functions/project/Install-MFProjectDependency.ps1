function Install-MFProjectDependency
{
    <#
        .SYNOPSIS
            Saves the modules a project depends on, as its pipelines do, and checks each came from the repository the project names

        .DESCRIPTION
            Runs the script the pipelines run, ModuleForge's own copy of scripts/Install-MFBuildDependencies.ps1, on this
            machine. It saves every module BuildDependencies.psd1 lists, apart from the build tools, at the version it
            pins and from the repository it names, into a folder of the project's own. Then it:
              - checks where each module came from. One that came from another repository than its entry names, or a
                dependency of a module that came from another repository than that module, stops it, naming the module
              - writes the build setup file, mfBuildSetup.json, in the folder: each module's version, repository and
                hashes, and what it depends on, with the build tools and the PowerShell and OS used
              - puts the folder first on this session's PSModulePath, so tests and the build test import what the
                project pins, not whatever else is installed

            It uses the repositories already registered on this machine. Nothing is registered or unregistered, as a
            pipeline's runner does under the SemiStrict and Strict policies, but the project's BuildRepositories.psd1 and
            BuildDependencies.psd1 are still checked against the policy's rules, and breaking one stops it.

            The build tools, ModuleForge, Pester, PSScriptAnalyzer and the others Get-MFProject's Dependencies marks, are
            left as they are installed. scripts/Install-MFBuildDependencies.ps1 -Bootstrap installs those.

            Without -SavePath, the folder is the project's own under ModuleForge/dependencies in the temporary folder, and
            it's emptied first, so it only ever holds what the project lists now. A folder given with -SavePath is never
            emptied: a module in it that the project doesn't list, and nothing needs, stops the check.

        .EXAMPLE
            Install-MFProjectDependency

            #### DESCRIPTION
            Saves the dependencies of the project in the current folder, and puts them first on PSModulePath.

            #### OUTPUT
            SavePath              : C:\Users\me\AppData\Local\Temp\ModuleForge\dependencies\MyModule-3f2a1b9c
            SetupFile             : C:\Users\me\AppData\Local\Temp\ModuleForge\dependencies\MyModule-3f2a1b9c\mfBuildSetup.json
            Policy                : Default
            Modules               : {@{Name=ImportExcel; Version=7.8.10; ...}}
            Dependencies          : {@{Name=ImportExcel; Version=7.8.10; Repository=PSGallery; ...}}
            BuildToolDependencies : {@{Name=Pester; Version=6.3.0; ...}}
            Environment           : @{PSVersion=7.6.0; PSEdition=Core; ...}

        .EXAMPLE
            (Install-MFProjectDependency -SavePath ./dependencies).Dependencies | Select-Object Name, Version, Repository, ContentSHA256

            #### DESCRIPTION
            Saves into a folder of your choice, and shows what the module was built against.

            #### OUTPUT
            Name        Version Repository ContentSHA256
            ----        ------- ---------- -------------
            ImportExcel 7.8.10  PSGallery  5d6b66ca...

        .OUTPUTS
            [PSCustomObject] - SavePath, SetupFile, Policy, Modules, Dependencies, BuildToolDependencies and Environment

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFDynamicCodePath', '', Justification = "Runs ModuleForge's own resource/scripts/Install-MFBuildDependencies.ps1, which ships with the module")]
    [OutputType([PSCustomObject])]
    PARAM(
        #Root path of the module. Searches upward from the current working directory if not supplied
        [Parameter(ValueFromPipelineByPropertyName)]
        [alias('Path')]
        [string]$ModulePath,
        #The folder to save the modules in. The project's own folder under ModuleForge/dependencies in the temporary folder by default
        [Parameter()]
        [string]$SavePath,
        #Only save these modules, of the ones BuildDependencies.psd1 lists. Every one but the build tools by default
        [Parameter()]
        [string[]]$Name,
        #Module Config reference
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        if($mockPsScriptRoot)
        {
            #Assume we are in pester test, and use the $mockPsScriptRoot param
            write-verbose 'Assuming PSScriptRoot from $mockPsScriptRoot. This should only be done for testing'
            $resourceFolder = Join-Path -Path $mockPsScriptRoot -ChildPath 'resource'
        }else{
            $resourceFolder = Join-Path -Path $PSScriptRoot -ChildPath 'resource'
        }
    }
    process{
        $getRootSplat = @{ ConfigFile = $ConfigFile }
        if($ModulePath){ $getRootSplat.ModulePath = $ModulePath }
        $root = Get-MFProjectRoot @getRootSplat

        if($SavePath)
        {
            #A full path, as the script and .NET resolve a relative one from different folders
            $SavePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SavePath)
        }else{
            $SavePath = Get-MFProjectDependencyPath -ModulePath $root
            #ModuleForge's own folder for this project, so what an earlier run left is cleared, and it holds only what the project lists now
            if(Test-Path -LiteralPath $SavePath)
            {
                write-verbose "Emptying $SavePath"
                Remove-Item -LiteralPath $SavePath -Recurse -Force -ErrorAction Stop
            }
        }
        if(!(Test-Path -LiteralPath $SavePath)){ $null = New-Item -ItemType Directory -Path $SavePath -Force }

        #ModuleForge's own copy, so it works before the project's templates are updated. Never as a runner, so no repository is registered or unregistered
        $installScript = Join-Path -Path $resourceFolder -ChildPath 'scripts' -AdditionalChildPath 'Install-MFBuildDependencies.ps1'
        $installSplat = @{ ProjectPath = $root; SavePath = $SavePath; OnRunner = $false }
        if($Name){ $installSplat.Name = $Name }
        $modules = @(& $installScript @installSplat)

        #First on this session's PSModulePath, as a pipeline's later steps have it, so an import finds the pinned copy
        $separator = [IO.Path]::PathSeparator
        $paths = @($env:PSModulePath -split $separator | Where-Object { $_ -and $_ -ne $SavePath })
        $env:PSModulePath = @($SavePath) + $paths -join $separator

        $setupFile = Join-Path -Path $SavePath -ChildPath 'mfBuildSetup.json'
        $setup = Get-Content -LiteralPath $setupFile -Raw -ErrorAction Stop | ConvertFrom-Json
        [PSCustomObject][ordered]@{
            SavePath = $SavePath
            SetupFile = $setupFile
            Policy = $setup.Policy
            Modules = $modules
            Dependencies = @($setup.Dependencies)
            BuildToolDependencies = @($setup.BuildToolDependencies)
            Environment = $setup.Environment
        }
    }
}
