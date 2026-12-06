[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFProjectRoot.ps1'
        'Test-MFVersionInRange.ps1'
        'Invoke-MFChildPowerShell.ps1'
        'ConvertTo-MFSemver.ps1'
        'Get-MFGitVersionTag.ps1'
    )
    $dependencies.ForEach{ . $_ }
    #Stand-ins, mocked in each test, for what the release notes check calls
    function Get-MFGitChangeLog { param([switch]$FromLastTag, [switch]$FromLastStable) }

    #Load This File
    $functionName = 'Invoke-MFPreFlight'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A project with the scripts and folders the checks look for, and a pin for ModuleForge
    $newProject = {
        param([string]$Name, [switch]$NoScripts, [switch]$NoBuildTest)
        $root = Join-Path $TestDrive $Name
        $null = New-Item -ItemType Directory -Path $root
        @{ moduleName = 'TestModule' } | Export-Clixml (Join-Path $root 'moduleForgeConfig.xml')
        Set-Content -Path (Join-Path $root 'BuildDependencies.psd1') -Value "@{ ModuleForge = @{ version = '[1.5.0, 2.0.0)'; repository = 'PSGallery' } }"
        if(!$NoScripts)
        {
            $null = New-Item -ItemType Directory -Path (Join-Path $root 'scripts')
            $null = New-Item -ItemType File -Path (Join-Path $root 'scripts/Invoke-MFPester.ps1'), (Join-Path $root 'scripts/Invoke-MFProjectRules.ps1')
        }
        if(!$NoBuildTest){ $null = New-Item -ItemType Directory -Path (Join-Path $root 'buildTest') }
        $root
    }
    #What each check's new process gives back when all is well, picked by what its script runs
    $passingRun = {
        switch -Wildcard ($Script)
        {
            '*Invoke-MFPester.ps1*'       { [PSCustomObject]@{ Passed = 10; Failed = 0; Result = 'Passed'; FailedContainers = 0; Coverage = 95; FailedTests = @() } }
            '*Invoke-ScriptAnalyzer*'     { [PSCustomObject]@{ Files = 4; Errors = 0; Warnings = 0; Informations = 0; Top = @() } }
            '*Invoke-MFProjectRules.ps1*' { [PSCustomObject]@{ HasRuleSets = $true; RuleSets = @([PSCustomObject]@{ Name = 'HelpExamples'; Status = 'Clean'; Findings = 0 }) } }
            '*Invoke-MFBuildPreRelease*'  { [PSCustomObject]@{ Version = '0.0.0-zprev003' } }
            '*buildTest*'                 { [PSCustomObject]@{ Passed = 5; Failed = 0; Result = 'Passed'; FailedContainers = 0; FailedTests = @() } }
        }
    }
    $statusOf = { param($Results, $Step) $Results.Where({ $_.Step -eq $Step }, 'First')[0] }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Invoke-MFPreFlight when everything passes' {
    BeforeAll{
        Mock Invoke-MFChildPowerShell $passingRun
        Mock Get-MFGitVersionTag { [PSCustomObject]@{ Tag = 'v1.2.0-prev003'; Version = [semver]'1.2.0-prev003' } }
        Mock Get-MFGitChangeLog { "# Change Log`n`n## New Features`n`n- a feature`n- Get-Thing`n  - a scoped feature" }
        $project = & $newProject 'passing'
        $results = @(Invoke-MFPreFlight -ModulePath $project)
    }

    It 'Should report every check, in order' {
        $results.Step | Should -Be @('ModuleForge','Tests','Lint','ProjectRules','Build','BuildTest','ReleaseNotes')
    }

    It 'Should pass <_>' -ForEach @('Tests','Lint','ProjectRules','Build','BuildTest','ReleaseNotes') {
        (& $statusOf $results $_).Status | Should -Be 'Passed'
    }

    It 'Should summarise the tests with their coverage' {
        (& $statusOf $results 'Tests').Summary | Should -Be '10 passed, 0 failed, coverage 95%'
    }

    It 'Should name the version it built, and test against it' {
        (& $statusOf $results 'Build').Summary | Should -Be '0.0.0-zprev003'
        (& $statusOf $results 'BuildTest').Summary | Should -BeLike '*against 0.0.0-zprev003'
    }

    It 'Should give the release notes with the title Build and Release adds, counting the entries' {
        $notes = & $statusOf $results 'ReleaseNotes'
        $notes.Detail | Should -BeLike "# Prerelease Change Log`n_Changes since v1.2.0-prev003._`n`n## New Features*"
        $notes.Detail | Should -Not -BeLike '*# Change Log*'
        $notes.Summary | Should -Be 'Prerelease Change Log since v1.2.0-prev003: 2 entries'
    }

    It 'Should run each check but the release notes in a new process, from the project root' {
        Should -Invoke Invoke-MFChildPowerShell -Times 5 -Exactly -Scope Describe -ParameterFilter { $WorkingDirectory -eq $project }
    }

    It 'Should show the step, status and summary, and keep the detail for when it''s asked for' {
        ($results[0] | Format-Table | Out-String) | Should -Not -BeLike '*Detail*'
    }
}

Describe 'Invoke-MFPreFlight when checks fail' {
    It 'Should fail the tests, listing the failures, when a test fails' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 9; Failed = 1; Result = 'Failed'; FailedContainers = 0; Coverage = 90; FailedTests = @('Get-Thing.Should work') } } -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' }
        $tests = @(Invoke-MFPreFlight -ModulePath (& $newProject 'failingTest') -Skip ModuleForge,Lint,ProjectRules,Build,BuildTest,ReleaseNotes)[0]
        $tests.Status | Should -Be 'Failed'
        $tests.Detail | Should -Be @('Get-Thing.Should work')
    }

    It 'Should fail the tests when a test file fails outside a test, though every test passed' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 10; Failed = 0; Result = 'Failed'; FailedContainers = 1; FailedTests = @('Container: x') } } -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' }
        $tests = @(Invoke-MFPreFlight -ModulePath (& $newProject 'failingContainer') -Skip ModuleForge,Lint,ProjectRules,Build,BuildTest,ReleaseNotes)[0]
        $tests.Status | Should -Be 'Failed'
        $tests.Summary | Should -BeLike '*1 test files failed outside a test*'
    }

    It 'Should fail a check whose process gives an error' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'Pester 6 is not installed' } } -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' }
        $tests = @(Invoke-MFPreFlight -ModulePath (& $newProject 'erroring') -Skip ModuleForge,Lint,ProjectRules,Build,BuildTest,ReleaseNotes)[0]
        $tests.Status | Should -Be 'Failed'
        $tests.Summary | Should -BeLike '*Pester 6 is not installed*'
    }

    It 'Should report lint and Project Rules findings as Findings, as both are advisory' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Files = 4; Errors = 1; Warnings = 2; Informations = 0; Top = @('PSAvoidUsingWriteHost: 2') } } -ParameterFilter { $Script -like '*Invoke-ScriptAnalyzer*' }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ HasRuleSets = $true; RuleSets = @([PSCustomObject]@{ Name = 'CrossPlatform'; Status = 'Findings'; Findings = 3 }, [PSCustomObject]@{ Name = 'HelpExamples'; Status = 'Clean'; Findings = 0 }) } } -ParameterFilter { $Script -like '*Invoke-MFProjectRules.ps1*' }
        $results = @(Invoke-MFPreFlight -ModulePath (& $newProject 'findings') -Skip ModuleForge,Tests,Build,BuildTest,ReleaseNotes)
        (& $statusOf $results 'Lint').Status | Should -Be 'Findings'
        (& $statusOf $results 'Lint').Summary | Should -Be '1 errors, 2 warnings, 0 information, in 4 files'
        (& $statusOf $results 'ProjectRules').Status | Should -Be 'Findings'
        (& $statusOf $results 'ProjectRules').Summary | Should -Be 'CrossPlatform 3, HelpExamples Clean'
    }

    It 'Should skip Build Test when the build failed, as there''s nothing to test' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'Unable to read source/functions/Get-Thing.ps1' } } -ParameterFilter { $Script -like '*Invoke-MFBuildPreRelease*' }
        $results = @(Invoke-MFPreFlight -ModulePath (& $newProject 'failedBuild') -Skip ModuleForge,Tests,Lint,ProjectRules,ReleaseNotes)
        (& $statusOf $results 'Build').Status | Should -Be 'Failed'
        (& $statusOf $results 'BuildTest').Status | Should -Be 'Skipped'
    }
}

Describe 'Invoke-MFPreFlight skips what the project doesn''t have' {
    BeforeAll{
        Mock Invoke-MFChildPowerShell $passingRun
    }

    It 'Should skip the tests and Project Rules, pointing to Update-MFProjectTemplate, when their scripts are missing' {
        $results = @(Invoke-MFPreFlight -ModulePath (& $newProject 'noScripts' -NoScripts) -Skip ModuleForge,Lint,Build,BuildTest,ReleaseNotes)
        foreach($step in 'Tests','ProjectRules')
        {
            (& $statusOf $results $step).Status | Should -Be 'Skipped'
            (& $statusOf $results $step).Summary | Should -BeLike '*Update-MFProjectTemplate*'
        }
    }

    It 'Should skip Build Test when there''s no buildTest folder' {
        $results = @(Invoke-MFPreFlight -ModulePath (& $newProject 'noBuildTest' -NoBuildTest) -Skip ModuleForge,Tests,Lint,ProjectRules,ReleaseNotes)
        (& $statusOf $results 'BuildTest').Status | Should -Be 'Skipped'
    }

    It 'Should skip Project Rules when the project has none' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ HasRuleSets = $false; RuleSets = @() } } -ParameterFilter { $Script -like '*Invoke-MFProjectRules.ps1*' }
        $rules = @(Invoke-MFPreFlight -ModulePath (& $newProject 'noRules') -Skip ModuleForge,Tests,Lint,Build,BuildTest,ReleaseNotes)[0]
        $rules.Status | Should -Be 'Skipped'
        $rules.Summary | Should -BeLike '*Add-MFProjectRules*'
    }

    It 'Should skip lint when PSScriptAnalyzer isn''t installed' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ NotAvailable = $true } } -ParameterFilter { $Script -like '*Invoke-ScriptAnalyzer*' }
        (@(Invoke-MFPreFlight -ModulePath (& $newProject 'noAnalyzer') -Skip ModuleForge,Tests,ProjectRules,Build,BuildTest,ReleaseNotes)[0]).Status | Should -Be 'Skipped'
    }

    It 'Should leave out the checks in -Skip, and not run them' {
        $results = @(Invoke-MFPreFlight -ModulePath (& $newProject 'skip') -Skip Tests,Lint,ProjectRules,Build,BuildTest,ReleaseNotes)
        $results.Step | Should -Be @('ModuleForge')
        Should -Invoke Invoke-MFChildPowerShell -Times 0 -Exactly
    }

    It 'Should skip the release notes when git can''t read the history' {
        Mock Get-MFGitVersionTag { throw 'Unable to read the git tags: fatal: not a git repository' }
        $notes = @(Invoke-MFPreFlight -ModulePath (& $newProject 'noGit') -Skip ModuleForge,Tests,Lint,ProjectRules,Build,BuildTest)[0]
        $notes.Status | Should -Be 'Skipped'
        $notes.Summary | Should -BeLike '*not a git repository*'
    }
}

Describe 'Invoke-MFPreFlight -ReleaseNotes Stable' {
    It 'Should preview the whole series since the last stable release' {
        Mock Get-MFGitVersionTag { @(
            [PSCustomObject]@{ Tag = 'v1.2.0-prev003'; Version = [semver]'1.2.0-prev003' }
            [PSCustomObject]@{ Tag = 'v1.1.0'; Version = [semver]'1.1.0' }
        ) }
        Mock Get-MFGitChangeLog { "# Change Log`n`n## Bug Fixes`n`n- a fix" } -ParameterFilter { $FromLastStable }
        $notes = @(Invoke-MFPreFlight -ModulePath (& $newProject 'stable') -Skip ModuleForge,Tests,Lint,ProjectRules,Build,BuildTest -ReleaseNotes Stable)[0]
        $notes.Detail | Should -BeLike "# Complete Series Change Log`n_Everything since v1.1.0, the last stable release._*- a fix*"
        Should -Invoke Get-MFGitChangeLog -Times 1 -Exactly -ParameterFilter { $FromLastStable }
    }
}
