# NOTE: This lives in the dedicated /tests folder as the script under test is a resource template,
# and neither source/resource nor its tests are discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent }
    $scriptPath = Join-Path $projectRoot 'source/resource/scripts/Invoke-MFBuildTest.ps1'

    #A project with a built module in build/, and the build tests given
    $newProject = {
        param([string]$Name, [hashtable]$Tests = @{}, [string]$RequiredModules = '@()', [string]$Dependencies)
        $root = Join-Path $TestDrive $Name
        $moduleBase = Join-Path $root "build/BuildMod/1.0.0"
        $null = New-Item -ItemType Directory -Path $moduleBase, (Join-Path $root 'buildTest') -Force
        [PSCustomObject]@{ moduleName = 'BuildMod' } | Export-Clixml -Path (Join-Path $root 'moduleForgeConfig.xml')
        Set-Content -Path (Join-Path $moduleBase 'BuildMod.psm1') -Value 'function Get-BuildModThing { ''thing'' }'
        Set-Content -Path (Join-Path $moduleBase 'BuildMod.psd1') -Value "@{ RootModule = 'BuildMod.psm1'; ModuleVersion = '1.0.0'; GUID = '$([guid]::NewGuid())'; FunctionsToExport = @('Get-BuildModThing'); RequiredModules = $RequiredModules }"
        foreach($file in $Tests.Keys){ Set-Content -Path (Join-Path $root "buildTest/$file") -Value $Tests[$file] }
        if($Dependencies){ Set-Content -Path (Join-Path $root 'BuildDependencies.psd1') -Value $Dependencies }
        $root
    }
    $passing = "Describe 'BuildMod' { It 'Should give a thing' { Import-Module BuildMod; Get-BuildModThing | Should -Be 'thing' } }"
    $failing = "Describe 'BuildMod' {`n    It 'Should give something else' {`n        Import-Module BuildMod; Get-BuildModThing | Should -Be 'other'`n    }`n}"

    #In a new process, as the script runs Pester itself. -Prelude runs first, such as a stand-in for Save-PSResource
    $runScript = {
        param([string]$Project, [string]$Arguments = '', [string]$Prelude = '')
        $run = "$Prelude`n`$r = & '$scriptPath' -ProjectPath '$Project' -Output None $Arguments 3>`$null; `$r | ConvertTo-Json -Depth 4 -Compress"
        $output = '' | pwsh -NoProfile -NonInteractive -Command $run
        $output | Select-Object -Last 1 | ConvertFrom-Json
    }
}

Describe 'Invoke-MFBuildTest' {
    It 'Should run buildTest/ against the module in build/, and pass' {
        $project = & $newProject 'passes' -Tests @{ 'BuildMod.Tests.ps1' = $passing }
        $result = & $runScript $project
        $result.Result | Should -Be 'Passed'
        $result.Passed | Should -Be 1
        $result.ModuleBase | Should -BeLike "*passes*build*BuildMod*"
    }

    It 'Should fail, naming each failed test with its file and line' {
        $project = & $newProject 'fails' -Tests @{ 'BuildMod.Tests.ps1' = $failing }
        $result = & $runScript $project
        $result.Result | Should -Be 'Failed'
        $result.Failed | Should -Be 1
        @($result.FailedTests)[0] | Should -BeLike '*Should give something else (buildTest/BuildMod.Tests.ps1:2): Expected strings to be the same*'
    }

    It 'Should fail when a test file fails to load, which no test counts' {
        $project = & $newProject 'broken' -Tests @{ 'BuildMod.Tests.ps1' = $passing; 'Broken.Tests.ps1' = "throw 'Broken on purpose'" }
        $result = & $runScript $project
        $result.Result | Should -Be 'Failed'
        $result.FailedContainers | Should -Be 1
        "$($result.FailedTests)" | Should -BeLike '*Broken on purpose*'
    }

    It 'Should skip, saying why, when buildTest/ has no tests' {
        $project = & $newProject 'empty'
        $result = & $runScript $project
        $result.Result | Should -Be 'Skipped'
        $result.Note | Should -BeLike '*No *.Tests.ps1 in buildTest/*'
    }

    It 'Should fail before any test runs when a required module isn''t in BuildDependencies.psd1, naming it' {
        $project = & $newProject 'missing' -Tests @{ 'BuildMod.Tests.ps1' = $passing } -RequiredModules "@('Pester', @{ ModuleName = 'Not.Listed'; ModuleVersion = '1.0' })" -Dependencies "@{ 'Pester' = @{ version = '[6.3.0, 7.0.0)'; repository = 'PSGallery' } }"
        $result = & $runScript $project
        $result.Result | Should -Be 'Failed'
        @($result.MissingDependencies) | Should -Be @('Not.Listed')
        $result.Passed | Should -Be 0
        $result.Note | Should -BeLike '*Not.Listed, not in BuildDependencies.psd1*'
    }

    It 'Should run when every required module is in BuildDependencies.psd1' {
        $project = & $newProject 'listed' -Tests @{ 'BuildMod.Tests.ps1' = $passing } -RequiredModules "@('Pester')" -Dependencies "@{ 'pester' = @{ version = '[6.3.0, 7.0.0)'; repository = 'PSGallery' } }"
        $result = & $runScript $project
        $result.Result | Should -Be 'Passed'
    }

    It 'Should save the version from -Repository into a folder of its own, and fix a lowercase folder name' {
        $project = & $newProject 'repository' -Tests @{ 'BuildMod.Tests.ps1' = $passing }
        $package = Join-Path $project 'build/BuildMod'
        #Saves as a feed that lowercases the package id would, and records what it was asked for
        $prelude = "function Save-PSResource { param(`$Name, `$Version, [switch]`$Prerelease, `$Repository, `$Path, [switch]`$TrustRepository, [switch]`$SkipDependencyCheck) Copy-Item -Path '$package' -Destination (Join-Path `$Path `$Name.ToLower()) -Recurse; Set-Content -Path '$(Join-Path $project 'asked.txt')' -Value `"`$Repository `$Version `$SkipDependencyCheck`" }"
        $result = & $runScript $project -Arguments '-Repository LocalTestRepository -Version 1.0.0' -Prelude $prelude
        $result.Result | Should -Be 'Passed'
        $result.ModuleBase | Should -Not -BeLike "*$([IO.Path]::GetFileName($project))*build*"
        Split-Path (Split-Path $result.ModuleBase -Parent) -Leaf | Should -BeExactly 'BuildMod'
        Get-Content (Join-Path $project 'asked.txt') | Should -Be 'LocalTestRepository 1.0.0 True'
    }
}
