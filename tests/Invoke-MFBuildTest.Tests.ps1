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

    #Each project, with the script's arguments. -Prelude runs first, such as a stand-in for Save-PSResource
    $projects = @{
        passes = @{ Path = & $newProject 'passes' -Tests @{ 'BuildMod.Tests.ps1' = $passing } }
        fails = @{ Path = & $newProject 'fails' -Tests @{ 'BuildMod.Tests.ps1' = $failing } }
        broken = @{ Path = & $newProject 'broken' -Tests @{ 'BuildMod.Tests.ps1' = $passing; 'Broken.Tests.ps1' = "throw 'Broken on purpose'" } }
        empty = @{ Path = & $newProject 'empty' }
        missing = @{ Path = & $newProject 'missing' -Tests @{ 'BuildMod.Tests.ps1' = $passing } -RequiredModules "@('Pester', @{ ModuleName = 'Not.Listed'; ModuleVersion = '1.0' })" -Dependencies "@{ 'Pester' = @{ version = '[6.3.0, 7.0.0)'; repository = 'PSGallery' } }" }
        listed = @{ Path = & $newProject 'listed' -Tests @{ 'BuildMod.Tests.ps1' = $passing } -RequiredModules "@('Pester')" -Dependencies "@{ 'pester' = @{ version = '[6.3.0, 7.0.0)'; repository = 'PSGallery' } }" }
        repository = @{ Path = & $newProject 'repository' -Tests @{ 'BuildMod.Tests.ps1' = $passing }; Arguments = '-Repository LocalTestRepository -Version 1.0.0' }
    }
    #Two under the Strict policy, and one that isn't, each with a folder of modules on PSModulePath. A test puts a module there, as an install does
    $installs = "Describe 'BuildMod' { It 'Should give a thing' { `$new = New-Item -ItemType Directory -Force -Path (Join-Path `$env:MFTestModules 'Sneaky/2.1.0'); Set-Content -Path (Join-Path `$new 'Sneaky.psd1') -Value '@{}'; 1 | Should -Be 1 } }"
    foreach($name in 'arrives', 'quiet', 'default')
    {
        $path = & $newProject $name -Tests @{ 'BuildMod.Tests.ps1' = if($name -eq 'quiet'){ $passing }else{ $installs } }
        $null = New-Item -ItemType Directory -Path (Join-Path $path 'modules/Already/1.0.0') -Force
        if($name -ne 'default'){ Set-Content -Path (Join-Path $path 'BuildRepositories.psd1') -Value "@{ Policy = 'Strict' }" }
        $projects[$name] = @{ Path = $path; Prelude = "`$env:MFTestModules = '$(Join-Path $path 'modules')'; `$env:PSModulePath += [IO.Path]::PathSeparator + `$env:MFTestModules" }
    }
    $repositoryPath = $projects.repository.Path
    #Saves as a feed that lowercases the package id would, and records what it was asked for
    $projects.repository.Prelude = "function Save-PSResource { param(`$Name, `$Version, [switch]`$Prerelease, `$Repository, `$Path, [switch]`$TrustRepository, [switch]`$SkipDependencyCheck) Copy-Item -Path '$(Join-Path $repositoryPath 'build/BuildMod')' -Destination (Join-Path `$Path `$Name.ToLower()) -Recurse; Set-Content -Path '$(Join-Path $repositoryPath 'asked.txt')' -Value `"`$Repository `$Version `$SkipDependencyCheck`" }"

    #Each in a new process, as the script runs Pester itself. Several at once, as starting them is nearly all of the time
    $results = @{}
    $projects.GetEnumerator() | ForEach-Object -ThrottleLimit 4 -Parallel {
        $project = $_.Value
        $run = "$($project.Prelude)`n`$r = & '$using:scriptPath' -ProjectPath '$($project.Path)' -Output None $($project.Arguments) 3>`$null; `$r | ConvertTo-Json -Depth 4 -Compress"
        [PSCustomObject]@{ Name = $_.Key; Json = '' | pwsh -NoProfile -NonInteractive -Command $run | Select-Object -Last 1 }
    } | ForEach-Object { $results[$_.Name] = $_.Json | ConvertFrom-Json }
}

Describe 'Invoke-MFBuildTest' {
    It 'Should run buildTest/ against the module in build/, and pass' {
        $result = $results.passes
        $result.Result | Should -Be 'Passed'
        $result.Passed | Should -Be 1
        $result.ModuleBase | Should -BeLike "*passes*build*BuildMod*"
    }

    It 'Should fail, naming each failed test with its file and line' {
        $result = $results.fails
        $result.Result | Should -Be 'Failed'
        $result.Failed | Should -Be 1
        @($result.FailedTests)[0] | Should -BeLike '*Should give something else (buildTest/BuildMod.Tests.ps1:2): Expected strings to be the same*'
    }

    It 'Should fail when a test file fails to load, which no test counts' {
        $result = $results.broken
        $result.Result | Should -Be 'Failed'
        $result.FailedContainers | Should -Be 1
        "$($result.FailedTests)" | Should -BeLike '*Broken on purpose*'
    }

    It 'Should skip, saying why, when buildTest/ has no tests' {
        $result = $results.empty
        $result.Result | Should -Be 'Skipped'
        $result.Note | Should -BeLike '*No *.Tests.ps1 in buildTest/*'
    }

    It 'Should fail before any test runs when a required module isn''t in BuildDependencies.psd1, naming it' {
        $result = $results.missing
        $result.Result | Should -Be 'Failed'
        @($result.MissingDependencies) | Should -Be @('Not.Listed')
        $result.Passed | Should -Be 0
        $result.Note | Should -BeLike '*Not.Listed, not in BuildDependencies.psd1*'
    }

    It 'Should run when every required module is in BuildDependencies.psd1' {
        $results.listed.Result | Should -Be 'Passed'
    }

    It 'Should save the version from -Repository into a folder of its own, and fix a lowercase folder name' {
        $result = $results.repository
        $result.Result | Should -Be 'Passed'
        $result.ModuleBase | Should -Not -BeLike "*$([IO.Path]::GetFileName($repositoryPath))*build*"
        Split-Path (Split-Path $result.ModuleBase -Parent) -Leaf | Should -BeExactly 'BuildMod'
        Get-Content (Join-Path $repositoryPath 'asked.txt') | Should -Be 'LocalTestRepository 1.0.0 True'
    }

    It 'Should fail under the Strict policy when a module arrived while the tests ran, naming it, though every test passed' {
        $result = $results.arrives
        $result.Failed | Should -Be 0
        $result.Result | Should -Be 'Failed'
        $result.AppearedModules | Should -HaveCount 1
        $result.AppearedModules[0].Name | Should -Be 'Sneaky'
        $result.AppearedModules[0].Version | Should -Be '2.1.0'
        $result.Note | Should -BeLike 'Under the Strict policy, no module may arrive*one did: Sneaky 2.1.0 in *'
    }

    It 'Should pass under the Strict policy when none did' {
        $result = $results.quiet
        $result.Result | Should -Be 'Passed'
        $result.AppearedModules | Should -HaveCount 0
        $result.Note | Should -BeNullOrEmpty
    }

    It 'Should not look under the Default policy' {
        $result = $results.default
        $result.Result | Should -Be 'Passed'
        $result.AppearedModules | Should -HaveCount 0
    }
}
