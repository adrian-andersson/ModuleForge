[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $WarningPreference = 'SilentlyContinue'
    $currentPath = $(get-location).path
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    #Dependencies by filename anywhere under source/, loaded in this order. Throws if a name is missing or found more than once
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Read-MFProjectConfig.ps1'
        'Get-MFLatestSemverFromBuildManifest.ps1'
        'ConvertTo-MFSemver.ps1'
        'Get-MFNextSemver.ps1'
        'Get-MFProjectRoot.ps1'
    )
    $dependencies.ForEach{ . $_ }
    #Stub BuildMFProject so we can check the parameters sent to it without actually running a build
    function Build-MFProject {
        param(
            [Parameter()]$Version,
            [Parameter()]$ModulePath,
            [Parameter()]$ConfigFile,
            [Parameter()]$OutputFolder
        )
        throw "Stub should be mocked"
    }

    $global:__BuildMFProjectCalls = @()

    #Load This File
     $fileName = ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
     $functionName = 'Invoke-MFBuildPreRelease'
    . $fileName
}


Describe 'Check Clean Environment' {
    BeforeAll {
        write-warning "PSCommandPath: $psCommandPath; scriptToLoad: $(($PSCommandPath -replace '\.tests\.ps1$','.ps1'))"
    }
    It 'Should have loaded the script directly, not from the module' {
        ($PSCommandPath -replace '\.tests\.ps1$','.ps1')|should -be $fileName
        (get-command $functionName).source |should -BeNullOrEmpty
    }
}

Describe 'Invoke-MFBuildPreRelease' {
    BeforeAll{
        #A project, with the build folder holding a manifest of the version given, as the last build left it
        $newProject = {
            param([string]$LastBuild)
            $root = Join-Path $TestDrive ([guid]::NewGuid().Guid)
            $null = New-Item -ItemType Directory -Path $root
            @{moduleName = 'TestModule'} | Export-Clixml (Join-Path $root 'moduleForgeConfig.xml')
            if($LastBuild)
            {
                $version = [semver]$LastBuild
                $moduleFolder = Join-Path $root 'build' 'TestModule'
                $null = New-Item -ItemType Directory -Path $moduleFolder -Force
                $manifest = @{ Path = (Join-Path $moduleFolder 'TestModule.psd1'); ModuleVersion = "$($version.Major).$($version.Minor).$($version.Patch)"; Description = 'Test manifest' }
                if($version.PreReleaseLabel){ $manifest.Prerelease = $version.PreReleaseLabel }
                New-ModuleManifest @manifest
            }
            $root
        }
        Mock Build-MFProject {}
    }

    It 'Should build 0.0.0-zprev001 when there''s no build yet' {
        $built = Invoke-MFBuildPreRelease -ModulePath (& $newProject)
        "$built" | Should -Be '0.0.0-zprev001'
        Should -Invoke Build-MFProject -Times 1 -Exactly -ParameterFilter { "$Version" -eq '0.0.0-zprev001' }
    }

    It 'Should count on from the last local build' {
        "$(Invoke-MFBuildPreRelease -ModulePath (& $newProject '0.0.0-zprev004'))" | Should -Be '0.0.0-zprev005'
    }

    It 'Should start again at 0.0.0-zprev001 after a build of a real version, so it never builds a version a release could have' {
        $root = & $newProject '1.0.0-prev001'
        "$(Invoke-MFBuildPreRelease -ModulePath $root)" | Should -Be '0.0.0-zprev001'
        Should -Invoke Build-MFProject -Times 0 -Exactly -ParameterFilter { "$Version" -like '1.*' }
    }

    It 'Should sort below every real version' {
        [semver]"$(Invoke-MFBuildPreRelease -ModulePath (& $newProject '0.0.0-zprev098'))" | Should -BeLessThan ([semver]'0.0.1-prev001')
    }

    It 'Should build the version given with -Version' {
        $root = & $newProject '0.0.0-zprev004'
        "$(Invoke-MFBuildPreRelease -ModulePath $root -Version '0.0.0-zprev001')" | Should -Be '0.0.0-zprev001'
    }

    It 'Should refuse a -Version that isn''t a semantic version' {
        { Invoke-MFBuildPreRelease -ModulePath (& $newProject) -Version '1.5' } | Should -Throw "*'1.5' isn't a semantic version*"
    }

    It 'Should pass the project root to Build-MFProject, from a folder inside the project' {
        $root = & $newProject
        $subDir = Join-Path $root 'source' 'functions'
        $null = New-Item -ItemType Directory -Path $subDir -Force
        $null = Invoke-MFBuildPreRelease -ModulePath $subDir
        Should -Invoke Build-MFProject -Times 1 -Exactly -ParameterFilter { $ModulePath -eq $root }
    }

    It 'Should return only the version, not what Build-MFProject outputs' {
        Mock Build-MFProject { 'build output' }
        $result = @(Invoke-MFBuildPreRelease -ModulePath (& $newProject))
        $result.Count | Should -Be 1
        $result[0] | Should -BeOfType [semver]
    }
}

Describe 'Invoke-MFBuildPreRelease -Import' {
    BeforeAll{
        #Build-MFProject stood in by one that writes a small module into the build folder, with a function to find
        Mock Build-MFProject {
            $moduleFolder = Join-Path $ModulePath 'build' 'ImportTestModule'
            $null = New-Item -ItemType Directory -Path $moduleFolder -Force
            Set-Content -Path (Join-Path $moduleFolder 'ImportTestModule.psm1') -Value "function Get-ImportTestBuild { '$Version' }"
            New-ModuleManifest -Path (Join-Path $moduleFolder 'ImportTestModule.psd1') -RootModule 'ImportTestModule.psm1' -ModuleVersion '0.0.0' -FunctionsToExport 'Get-ImportTestBuild'
        }
        $root = Join-Path $TestDrive 'importProject'
        $null = New-Item -ItemType Directory -Path $root
        @{moduleName = 'ImportTestModule'} | Export-Clixml (Join-Path $root 'moduleForgeConfig.xml')
    }

    AfterAll{
        Remove-Module -Name ImportTestModule -ErrorAction SilentlyContinue
    }

    It 'Should import the new build into the session, replacing one already loaded' {
        $null = Invoke-MFBuildPreRelease -ModulePath $root -Import
        Get-ImportTestBuild | Should -Be '0.0.0-zprev001'
        $null = Invoke-MFBuildPreRelease -ModulePath $root -Version '0.0.0-zprev002' -Import
        Get-ImportTestBuild | Should -Be '0.0.0-zprev002'
        @(Get-Module -Name ImportTestModule).Count | Should -Be 1
    }

    It 'Should warn that classes and enums aren''t reloaded, when the project has them and the module was loaded' {
        $classes = Join-Path $root 'source' 'classes'
        $null = New-Item -ItemType Directory -Path $classes -Force
        Set-Content -Path (Join-Path $classes 'Widget.ps1') -Value 'class Widget {}'
        Remove-Module -Name ImportTestModule -ErrorAction SilentlyContinue
        $first = @(Invoke-MFBuildPreRelease -ModulePath $root -Import -WarningAction Continue 3>&1 | Where-Object { $_ -is [Management.Automation.WarningRecord] })
        $first | Should -BeNullOrEmpty -Because 'nothing was loaded, so nothing can be stale'
        $again = @(Invoke-MFBuildPreRelease -ModulePath $root -Import -WarningAction Continue 3>&1 | Where-Object { $_ -is [Management.Automation.WarningRecord] })
        "$again" | Should -BeLike '*classes, enums or validators*new session*Invoke-MFPreFlight*'
    }

    It 'Should make validators from ScriptsToProcess work, imported from inside a module as ModuleForge is' {
        #A module standing in for ModuleForge, as the bug only shows across a module boundary: ScriptsToProcess runs in
        #the scope that calls Import-Module, which would be the module's own, so the session can't find the validator
        $functionFiles = @($dependencies) + @($fileName)
        $standIn = New-Module -Name MFImportStandIn -ArgumentList (, $functionFiles) -ScriptBlock {
            param([string[]]$Files)
            foreach($file in $Files){ . $file }
            #Writes a module with a validator in ScriptsToProcess, and a function using it, as Build-MFProject would
            function Build-MFProject {
                param($Version, $ModulePath, $ConfigFile)
                $moduleFolder = Join-Path $ModulePath 'build' 'ValidatorTestModule'
                $null = New-Item -ItemType Directory -Path $moduleFolder -Force
                Set-Content -Path (Join-Path $moduleFolder 'validators.ps1') -Value @'
class ValidateMFImportTestAttribute : System.Management.Automation.ValidateArgumentsAttribute {
    [void] Validate([object]$arguments, [System.Management.Automation.EngineIntrinsics]$engineIntrinsics) {
        if("$arguments" -notlike 'ok*'){ throw "not ok: $arguments" }
    }
}
'@
                Set-Content -Path (Join-Path $moduleFolder 'ValidatorTestModule.psm1') -Value 'function Get-ValidatedThing { [CmdletBinding()] param([ValidateMFImportTest()][string]$Name) "got $Name" }'
                New-ModuleManifest -Path (Join-Path $moduleFolder 'ValidatorTestModule.psd1') -RootModule 'ValidatorTestModule.psm1' -ModuleVersion '0.0.0' -FunctionsToExport 'Get-ValidatedThing' -ScriptsToProcess 'validators.ps1'
            }
            Export-ModuleMember -Function Invoke-MFBuildPreRelease
        }
        $validatorProject = Join-Path $TestDrive 'validatorProject'
        $null = New-Item -ItemType Directory -Path $validatorProject
        @{moduleName = 'ValidatorTestModule'} | Export-Clixml (Join-Path $validatorProject 'moduleForgeConfig.xml')
        try{
            #The module's command, called from here, as a person calls ModuleForge's. Not & $standIn {}, which runs inside the module
            $null = & $standIn.ExportedCommands['Invoke-MFBuildPreRelease'] -ModulePath $validatorProject -Import
            Get-ValidatedThing -Name 'okay' | Should -Be 'got okay'
            { Get-ValidatedThing -Name 'bad' } | Should -Throw '*not ok: bad*'
            #And in the caller's own code, as a top-level Import-Module allows
            $callerFunction = [scriptblock]::Create('param([ValidateMFImportTest()][string]$Value) $Value')
            & $callerFunction -Value 'okay too' | Should -Be 'okay too'
        }finally{
            Remove-Module -Name ValidatorTestModule, MFImportStandIn -ErrorAction SilentlyContinue
        }
    }

    It 'Should not warn about classes when the project has none' {
        $plain = Join-Path $TestDrive 'plainProject'
        $null = New-Item -ItemType Directory -Path $plain
        @{moduleName = 'ImportTestModule'} | Export-Clixml (Join-Path $plain 'moduleForgeConfig.xml')
        $warnings = @(Invoke-MFBuildPreRelease -ModulePath $plain -Import -WarningAction Continue 3>&1 | Where-Object { $_ -is [Management.Automation.WarningRecord] })
        $warnings | Should -BeNullOrEmpty
    }
}

Describe 'Invoke-MFBuildPreRelease Error Handling' {
    BeforeAll{
        Mock Build-MFProject {}
    }
    It 'should throw when no moduleForgeConfig.xml is found' {
        $emptyDir = join-path ([System.IO.Path]::GetTempPath())"MFEmpty_$([System.IO.Path]::GetRandomFileName())"
        New-Item -ItemType Directory -Path $emptyDir | Out-Null
        try{
            {Invoke-MFBuildPreRelease -ModulePath $emptyDir} | Should -Throw "*Unable to locate 'moduleForgeConfig.xml'*"
        }finally{
            Remove-Item $emptyDir -Force -Recurse -ErrorAction SilentlyContinue -ProgressAction SilentlyContinue
        }
    }
}

Describe 'Check we still have a Clean Environment' {
    BeforeAll {
        write-warning "PSCommandPath: $psCommandPath; scriptToLoad: $(($PSCommandPath -replace '\.tests\.ps1$','.ps1'))"
    }
    It 'Should have loaded the script directly, not from the module' {
        ($PSCommandPath -replace '\.tests\.ps1$','.ps1')|should -be $fileName
        (get-command $functionName).source |should -BeNullOrEmpty
    }
}
