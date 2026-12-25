[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Add-MFDefaultProperty.ps1'
        'Get-MFWorkingTree.ps1'
        'Get-MFPreFlightRecord.ps1'
        'Save-MFPreFlightRecord.ps1'
        'Get-MFPreFlightReuse.ps1'
        'Get-MFPreFlightSince.ps1'
        'Get-MFPreFlightAuditResult.ps1'
        'Get-MFPreFlightBuildResult.ps1'
        'Get-MFPreFlightGitResult.ps1'
        'Get-MFPreFlightBuildTestResult.ps1'
        'Get-MFPreFlightCommitResult.ps1'
        'Get-MFPreFlightExceptionResult.ps1'
        'Get-MFPreFlightLintResult.ps1'
        'Get-MFPreFlightModuleForgeResult.ps1'
        'Get-MFPreFlightNextReleaseResult.ps1'
        'Get-MFRemoteVersionTag.ps1'
        'Get-MFPreFlightProjectRuleResult.ps1'
        'Get-MFPreFlightReleaseNoteResult.ps1'
        'Get-MFPreFlightSnapshotResult.ps1'
        'Get-MFPreFlightTemplateResult.ps1'
        'Get-MFPreFlightTestResult.ps1'
        'Read-MFProjectConfig.ps1'
        'ConvertTo-MFStartVersion.ps1'
        'Get-MFProjectRoot.ps1'
        'Test-MFVersionInRange.ps1'
        'Get-MFDependencyPinStatus.ps1'
        'Find-MFGalleryModuleVersion.ps1'
        'Get-MFGalleryVersionStatus.ps1'
        'Invoke-MFChildPowerShell.ps1'
        'ConvertTo-MFSemver.ps1'
        'Get-MFGitVersionTag.ps1'
        'Get-MFChangeLogPrefix.ps1'
        'Get-MFGitCommit.ps1'
        'ConvertFrom-MFCommitMessage.ps1'
        'Get-MFNextRelease.ps1'
        'Get-MFChangedTest.ps1'
        'Get-MFSharedChange.ps1'
        'Expand-MFPreFlightScope.ps1'
        'Get-MFCheckSetting.ps1'
        'Get-MFIgnoredOutput.ps1'
        'Get-MFDefaultBranch.ps1'
        'Get-MFProjectFacts.ps1'
        'New-MFProject.ps1'
        'Compare-MFProjectDefault.ps1'
        'ConvertTo-MFJson.ps1'
        'Get-MFLinkItem.ps1'
        'New-MFPreFlightSnapshot.ps1'
        'Remove-MFPreFlightSnapshot.ps1'
        'Save-MFPreFlightDetail.ps1'
        'Get-MFGitReadiness.ps1'
    )
    $dependencies.ForEach{ . $_ }
    #The test projects are folders in TestDrive, not repositories. They stand for one with commits, unless a test says otherwise
    Mock Get-MFGitReadiness { [PSCustomObject]@{ State = 'Ready'; Reason = $null; Fix = $null } }
    #Never ask a real remote for its tags, or the real gallery, from these tests
    Mock Get-MFRemoteVersionTag { }
    Mock Find-MFGalleryModuleVersion { [PSCustomObject]@{ Stable = [semver]'1.4.1'; Latest = [semver]'1.5.0-prev017' } }
    #Nor write every finding to the real temporary folder
    Mock Save-MFPreFlightDetail { if($Finding){ "C:/temp/ModuleForge/preflight/$Step.json" } }
    #Stand-ins, mocked in each test, for what the release notes check calls
    function Get-MFGitChangeLog { param([switch]$FromLastTag, [switch]$FromLastStable) }
    function Get-MFProjectTemplate { param([string]$ModulePath, [string]$ConfigFile) }
    #For the Templates check. Get-MFPreFlightTemplateResult's own tests cover a script that isn't there
    function Get-MFTemplateCatalog { param([string]$ResourceFolder) [PSCustomObject]@{ ProjectPath = 'scripts/Invoke-MFPester.ps1' } }
    function Get-MFWorkflowScript { param([string]$ModulePath, [PSCustomObject[]]$Catalog) }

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
            $null = New-Item -ItemType File -Path (Join-Path $root 'scripts/Invoke-MFPester.ps1'), (Join-Path $root 'scripts/Invoke-MFProjectRules.ps1'), (Join-Path $root 'scripts/Invoke-MFModuleAudit.ps1'), (Join-Path $root 'scripts/Get-MFRuleException.ps1')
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
            '*Invoke-MFModuleAudit.ps1*'  { [PSCustomObject]@{ Checks = @('LeftOut', 'Untested', 'Uncalled', 'Undefined' | ForEach-Object { [PSCustomObject]@{ Name = $_; Status = 'Clean'; Findings = 0; Where = @() } }) } }
            '*Get-MFRuleException.ps1*'  { [PSCustomObject]@{ Exceptions = @() } }
            '*Invoke-MFBuildPreRelease*'  { [PSCustomObject]@{ Version = '0.0.0-zprev003' } }
            '*buildTest*'                 { [PSCustomObject]@{ Passed = 5; Failed = 0; Result = 'Passed'; FailedContainers = 0; FailedTests = @() } }
        }
    }
    $statusOf = { param($Results, $Step) $Results.Where({ $_.Step -eq $Step }, 'First')[0] }
    #-Skip (& $skipAllBut 'ModuleForge','Tests','Lint','ProjectRules','Build','BuildTest','ReleaseNotes') every check but those given, so each test runs only what it's about
    $allSteps = @('ModuleForge','Templates','Commits','Tests','Lint','ProjectRules','Exceptions','Audit','Build','BuildTest','NextRelease','ReleaseNotes')
    $skipAllBut = { param([string[]]$Keep) $allSteps.Where({ $_ -notin $Keep }) }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Invoke-MFPreFlight when everything passes' {
    BeforeAll{
        Mock Get-MFProjectFacts { [PSCustomObject]@{ ModuleName = 'TestModule' } }
        Mock Compare-MFProjectDefault {}
        Mock Invoke-MFChildPowerShell $passingRun
        Mock Get-MFGitVersionTag { [PSCustomObject]@{ Tag = 'v1.2.0-prev003'; Version = [semver]'1.2.0-prev003' } }
        Mock Get-MFProjectTemplate { [PSCustomObject]@{ Path = '.github/workflows/pesterTest.yml'; Status = 'Current' } }
        Mock Get-MFGitCommit { [PSCustomObject]@{ ShortHash = 'abc1234'; Subject = 'fix(Get-Thing): handles an empty list'; Body = '' } }
        Mock Get-MFGitChangeLog { "# Change Log`n`n## New Features`n`n- a feature`n- Get-Thing`n  - a scoped feature" }
        $project = & $newProject 'passing'
        $results = @(Invoke-MFPreFlight -ModulePath $project)
    }

    It 'Should report every check, in order' {
        $results.Step | Should -Be $allSteps
    }

    It 'Should pass <_>' -ForEach @('Templates','Commits','Tests','Lint','ProjectRules','Exceptions','Audit','Build','BuildTest','NextRelease','ReleaseNotes') {
        (& $statusOf $results $_).Status | Should -Be 'Passed'
    }

    It 'Should summarise the tests with their coverage' {
        (& $statusOf $results 'Tests').Summary | Should -Be '10 passed, 0 failed, coverage 95% against 75%'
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
        Should -Invoke Invoke-MFChildPowerShell -Times 7 -Exactly -Scope Describe -ParameterFilter { $WorkingDirectory -eq $project }
    }

    It 'Should give each result in the shape its schema gives, which Get-MFVersion -Schema reports' {
        $schema = (Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath 'resource/schemas/Invoke-MFPreFlight.psd1')).Schema
        $read = @(Invoke-MFPreFlight -ModulePath $project -AsJson | ConvertFrom-Json)
        @($read[0].PSObject.Properties.Name | Sort-Object) | Should -Be @($schema.items.properties.Keys | Sort-Object) -Because 'a change to the output''s fields needs its schema updated, and its Version raised'
        $read.Step | ForEach-Object { $schema.items.properties.Step.enum | Should -Contain $_ }
        $read.Status | ForEach-Object { $schema.items.properties.Status.enum | Should -Contain $_ }
    }

    It 'Should show the step, status and summary, and keep the detail for when it''s asked for' {
        ($results[0] | Format-Table | Out-String) | Should -Not -BeLike '*Detail*'
    }
}

Describe 'Invoke-MFPreFlight in a new project' {
    BeforeAll{
        Mock Invoke-MFChildPowerShell $passingRun
        Mock Get-MFProjectTemplate { [PSCustomObject]@{ Path = '.github/workflows/pesterTest.yml'; Status = 'Current' } }
        #What the checks that read git history call. None should be, without a repository
        Mock Get-MFGitVersionTag { throw 'Unable to read the git tags: fatal: not a git repository' }
        Mock Get-MFGitCommit { throw 'should not be read' }
        Mock Get-MFGitChangeLog { throw 'should not be read' }
        $project = & $newProject 'newProject'
        $firstCommit = "git add -A, then git commit -m 'chore: start the project'"
    }

    Context 'With no git repository' {
        BeforeAll{
            Mock Get-MFGitReadiness { [PSCustomObject]@{ State = 'NotARepository'; Reason = "This project isn't in a git repository yet"; Fix = "Run git init, then make a first commit: $firstCommit" } }
            $results = @(Invoke-MFPreFlight -ModulePath $project)
        }

        It 'Should say so once, first, as a warning, with what''s skipped and what to do' {
            $results[0].Step | Should -Be 'Git'
            $results[0].Status | Should -Be 'Warning'
            $results[0].Summary | Should -Be "This project isn't in a git repository yet, so Commits, Exceptions, NextRelease and ReleaseNotes are skipped. The other checks don't need git. Run git init, then make a first commit: $firstCommit"
            @($results.Where({ $_.Step -eq 'Git' })).Count | Should -Be 1
        }

        It 'Should skip <_>, pointing at the Git check, without repeating git''s error' -ForEach @('Commits','Exceptions','NextRelease','ReleaseNotes') {
            $result = & $statusOf $results $_
            $result.Status | Should -Be 'Skipped'
            $result.Summary | Should -Be 'Needs a git repository. See the Git check'
        }

        It 'Should still run <_>, which doesn''t need git' -ForEach @('Tests','Lint','ProjectRules','Audit','Build','BuildTest') {
            (& $statusOf $results $_).Status | Should -Be 'Passed'
        }

        It 'Should report every check after it, in order, and read no git history' {
            $results.Step | Should -Be (@('Git') + $allSteps)
            Should -Invoke Get-MFGitCommit -Times 0 -Exactly -Scope Context
            Should -Invoke Get-MFGitChangeLog -Times 0 -Exactly -Scope Context
        }

        It 'Should name only the checks being run as skipped' {
            $some = @(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'Commits','Lint'))
            $some[0].Summary | Should -BeLike "This project isn't in a git repository yet, so Commits is skipped. The other checks don't need git. Run git init*"
            $none = @(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'Lint'))
            $none[0].Summary | Should -BeLike "This project isn't in a git repository yet, which the checks being run don't need. Run git init*"
        }

        It 'Should not fail the run with -FailOnError, as it''s a warning' {
            { Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'Commits','Lint') -FailOnError } | Should -Not -Throw
        }

        It 'Should give the Git check in the shape the schema gives' {
            $schema = (Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath 'resource/schemas/Invoke-MFPreFlight.psd1')).Schema
            $read = @(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'Lint') -AsJson | ConvertFrom-Json)
            $read[0].Step | Should -Be 'Git'
            $schema.items.properties.Step.enum | Should -Contain 'Git'
        }
    }

    Context 'With git missing' {
        It 'Should say git isn''t installed, and skip the same checks' {
            Mock Get-MFGitReadiness { [PSCustomObject]@{ State = 'NoGit'; Reason = "git isn't installed, or isn't on the path"; Fix = 'Install git, then run git init and make a first commit' } }
            $results = @(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'Commits','Lint'))
            $results[0].Summary | Should -Be "git isn't installed, or isn't on the path, so Commits is skipped. The other checks don't need git. Install git, then run git init and make a first commit"
            (& $statusOf $results 'Commits').Status | Should -Be 'Skipped'
        }
    }

    Context 'With a repository that has no commits yet' {
        BeforeAll{
            Mock Get-MFGitReadiness { [PSCustomObject]@{ State = 'NoCommits'; Reason = 'This repository has no commits yet'; Fix = "Make a first commit: $firstCommit" } }
            Mock Get-MFGitVersionTag { }
            Mock Get-MFGitCommit { }
            Mock Get-MFGitChangeLog { '# Change Log' }
            $results = @(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'Commits','NextRelease','ReleaseNotes'))
        }

        It 'Should say so, with the first commit to make' {
            $results[0].Step | Should -Be 'Git'
            $results[0].Status | Should -Be 'Warning'
            $results[0].Summary | Should -Be "This repository has no commits yet, so there's nothing yet to compare your work with. Make a first commit: $firstCommit"
        }

        It 'Should still run the checks that read history, as an empty history can be read' {
            (& $statusOf $results 'Commits').Summary | Should -Be 'No commits since the first commit'
            (& $statusOf $results 'NextRelease').Status | Should -Be 'Passed'
            (& $statusOf $results 'ReleaseNotes').Status | Should -Be 'Passed'
        }
    }

    Context 'With nothing to build yet' {
        It 'Should skip the build, with the build''s own words, and the build test with it' {
            Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'Nothing to build yet, as there are no .ps1 files to build under C:\project\source. New-MFFunction -Name Get-Thing adds a first function, with its test' } } -ParameterFilter { $Script -like '*Invoke-MFBuildPreRelease*' }
            $results = @(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'Build','BuildTest') -FailOnError)
            (& $statusOf $results 'Build').Status | Should -Be 'Skipped'
            (& $statusOf $results 'Build').Summary | Should -BeLike 'Nothing to build yet, as there are no .ps1 files to build under *. New-MFFunction -Name Get-Thing adds a first function, with its test'
            (& $statusOf $results 'BuildTest').Status | Should -Be 'Skipped'
        }

        It 'Should still fail on any other build error' {
            Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'The module manifest could not be written' } } -ParameterFilter { $Script -like '*Invoke-MFBuildPreRelease*' }
            $results = @(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'Build'))
            (& $statusOf $results 'Build').Status | Should -Be 'Failed'
        }
    }
}

Describe 'Invoke-MFPreFlight when checks fail' {
    It 'Should fail the tests, listing the failures, when a test fails' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 9; Failed = 1; Result = 'Failed'; FailedContainers = 0; Coverage = 90; FailedTests = @('Get-Thing.Should work') } } -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' }
        $tests = @(Invoke-MFPreFlight -ModulePath (& $newProject 'failingTest') -Skip (& $skipAllBut 'Tests'))[0]
        $tests.Status | Should -Be 'Failed'
        $tests.Detail | Should -Be @('Get-Thing.Should work')
    }

    It 'Should only warn of a failing test when pesterCoverageTestsMustPass is off, as the Pester check passes' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 9; Failed = 1; Result = 'Failed'; FailedContainers = 0; Coverage = 90; FailedTests = @('Get-Thing.Should work') } } -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' }
        $project = & $newProject 'failingTestAllowed'
        @{ moduleName = 'TestModule'; pesterCoverageTestsMustPass = $false } | Export-Clixml (Join-Path $project 'moduleForgeConfig.xml')
        $tests = @(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'Tests'))[0]
        $tests.Status | Should -Be 'Warning'
        $tests.Summary | Should -BeLike '*Not failing the check: failing tests, which pesterCoverageTestsMustPass lets pass'
    }
}

Describe 'Invoke-MFPreFlight coverage, from the project''s settings' {
    BeforeAll{
        #A full run, with two files below the per-file target, one of them at 0%, and one with nothing to measure
        $coverageRun = {
            [PSCustomObject]@{
                Passed = 10; Failed = 0; Result = 'Passed'; FailedContainers = 0; Coverage = 80; FailedTests = @()
                FileCoverage = [PSCustomObject]@{
                    Average = 70.5; BelowTarget = 2; ZeroCoverage = @('source/private/Get-Unused.ps1'); NothingToMeasure = @('source/private/Data.ps1')
                    LeastCovered = @('source/private/Get-Unused.ps1 0%', 'source/public/Get-Thing.ps1 50%', 'source/public/Set-Thing.ps1 100%')
                    Below = @('source/private/Get-Unused.ps1 0%', 'source/public/Get-Thing.ps1 50%')
                }
            }
        }
        $testsWith = {
            param([string]$Name, [hashtable]$Settings = @{})
            $project = & $newProject $Name
            $config = @{ moduleName = 'TestModule' }
            foreach($key in $Settings.Keys){ $config[$key] = $Settings[$key] }
            $config | Export-Clixml (Join-Path $project 'moduleForgeConfig.xml')
            @(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'Tests'))[0]
        }
    }

    BeforeEach{
        Mock Invoke-MFChildPowerShell $coverageRun -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' }
    }

    It 'Should give the total against its target, the average for each file, how many are below, and the three least covered' {
        (& $testsWith 'coverageSummary').Summary | Should -BeLike '10 passed, 0 failed, coverage 80% against 75%. Files average 70.5%, 2 below 75%, least covered source/private/Get-Unused.ps1 0%, source/public/Get-Thing.ps1 50%, source/public/Set-Thing.ps1 100%*'
    }

    It 'Should list the files below the target, and those with nothing to measure, in the Detail' {
        (& $testsWith 'coverageDetail').Detail | Should -Be @(
            'Below 75%: source/private/Get-Unused.ps1 0%'
            'Below 75%: source/public/Get-Thing.ps1 50%'
            'Nothing to measure, so tested through the code that uses it: source/private/Data.ps1'
        )
    }

    It 'Should warn of files below the target in a project that hasn''t set it, as the per-file target never failed before' {
        $tests = & $testsWith 'coverageDefaults'
        $tests.Status | Should -Be 'Warning'
        $tests.Summary | Should -BeLike '*. Not failing the check: 2 files below 75%'
    }

    It 'Should fail when fileCoverageMustPass is on' {
        $tests = & $testsWith 'fileMustPass' @{ fileCoverageMustPass = $true }
        $tests.Status | Should -Be 'Failed'
        $tests.Summary | Should -BeLike '*. Fails the check: file coverage'
    }

    It 'Should fail below the total target only when coverageMustPass is on, as coverage was advisory before the setting' {
        $failing = & $testsWith 'totalBelow' @{ coverageTarget = 85; coverageMustPass = $true }
        $failing.Status | Should -Be 'Failed'
        $failing.Summary | Should -BeLike '*coverage 80% against 85%*. Fails the check: coverage'
        $warning = & $testsWith 'totalBelowAllowed' @{ coverageTarget = 85 }
        $warning.Status | Should -Be 'Warning'
        $warning.Summary | Should -BeLike '*. Not failing the check: coverage below its target, 2 files below 75%'
    }

    It 'Should fail on a file at 0% only when noFilesWithZeroCoverage is on' {
        (& $testsWith 'zeroFilesAllowed').Summary | Should -Not -BeLike '*at 0%*'
        $tests = & $testsWith 'zeroFiles' @{ noFilesWithZeroCoverage = $true }
        $tests.Status | Should -Be 'Failed'
        $tests.Summary | Should -BeLike '*. Fails the check: 1 files at 0%'
    }

    It 'Should pass when everything meets the settings' {
        Mock Invoke-MFChildPowerShell {
            [PSCustomObject]@{
                Passed = 10; Failed = 0; Result = 'Passed'; FailedContainers = 0; Coverage = 90; FailedTests = @()
                FileCoverage = [PSCustomObject]@{ Average = 90; BelowTarget = 0; ZeroCoverage = @(); NothingToMeasure = @(); LeastCovered = @('source/public/Get-Thing.ps1 90%'); Below = @() }
            }
        } -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' }
        $tests = & $testsWith 'coverageMet' @{ fileCoverageMustPass = $true; noFilesWithZeroCoverage = $true }
        $tests.Status | Should -Be 'Passed'
        $tests.Detail | Should -BeNullOrEmpty
    }
}

Describe 'Invoke-MFPreFlight when checks fail, continued' {

    It 'Should list each failed test with its file, line and error, and the Expected and But was lines, from a real run' {
        #A real Pester run in a new process, with a project script that runs the fixture's tests as Invoke-MFPester.ps1 would
        $project = & $newProject 'realFailures'
        Set-Content -Path (Join-Path $project 'scripts/Invoke-MFPester.ps1') -Value 'param($Verbosity, [switch]$SkipCodeCoverage, $TestPath) Invoke-Pester -Path (Join-Path $PSScriptRoot ''..'' ''tests'') -PassThru -Output None'
        $null = New-Item -ItemType Directory -Path (Join-Path $project 'tests')
        Set-Content -Path (Join-Path $project 'tests/Get-Thing.Tests.ps1') -Value @'
Describe 'Get-Thing' {
    It 'adds' { 1 + 1 | Should -Be 3 }
    It 'names' { 'abc' | Should -Be 'abdef' }
}
Describe 'Setup' {
    BeforeAll { throw 'setup broke' }
    It 'never runs' { }
}
'@
        Set-Content -Path (Join-Path $project 'tests/Broken.Tests.ps1') -Value "throw 'cannot load'"
        $tests = @(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'Tests'))[0]
        $tests.Status | Should -Be 'Failed'
        $tests.Detail | Should -Contain 'tests/Get-Thing.Tests.ps1:2 Get-Thing.adds: Expected 3, but got 2.'
        #Strings of different lengths, where Pester gives both lengths before Expected and But was
        $tests.Detail | Should -Contain 'tests/Get-Thing.Tests.ps1:3 Get-Thing.names: Expected strings to be the same, but they were different. | Expected: ''abdef'' | But was:  ''abc'''
        $tests.Detail | Should -Contain 'tests/Get-Thing.Tests.ps1:7 Setup.never runs: setup broke'
        @($tests.Detail | Where-Object { $_ -like "Test file that didn't run: tests/Broken.Tests.ps1: cannot load*" }).Count | Should -Be 1
        #Get-Thing.Tests.ps1 only has failing tests, already listed, so it isn't listed again as a file
        @($tests.Detail | Where-Object { $_ -like '*didn''t run: tests/Get-Thing.Tests.ps1*' }).Count | Should -Be 0
    }

    It 'Should fail the tests when a test file fails outside a test, though every test passed' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 10; Failed = 0; Result = 'Failed'; FailedContainers = 1; FailedTests = @("Test file that didn't run: x") } } -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' }
        $tests = @(Invoke-MFPreFlight -ModulePath (& $newProject 'failingContainer') -Skip (& $skipAllBut 'Tests'))[0]
        $tests.Status | Should -Be 'Failed'
        $tests.Summary | Should -BeLike '*1 test files failed outside a test*'
    }

    It 'Should fail a check whose process gives an error' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'Pester 6 is not installed' } } -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' }
        $tests = @(Invoke-MFPreFlight -ModulePath (& $newProject 'erroring') -Skip (& $skipAllBut 'Tests'))[0]
        $tests.Status | Should -Be 'Failed'
        $tests.Summary | Should -BeLike '*Pester 6 is not installed*'
    }

    It 'Should report lint and Project Rules findings as Findings, as both are advisory' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Files = 4; Errors = 1; Warnings = 2; Informations = 0; Top = @('PSAvoidUsingWriteHost: 2') } } -ParameterFilter { $Script -like '*Invoke-ScriptAnalyzer*' }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ HasRuleSets = $true; RuleSets = @([PSCustomObject]@{ Name = 'CrossPlatform'; Status = 'Findings'; Findings = 3 }, [PSCustomObject]@{ Name = 'HelpExamples'; Status = 'Clean'; Findings = 0 }) } } -ParameterFilter { $Script -like '*Invoke-MFProjectRules.ps1*' }
        $results = @(Invoke-MFPreFlight -ModulePath (& $newProject 'findings') -Skip (& $skipAllBut 'Lint','ProjectRules'))
        (& $statusOf $results 'Lint').Status | Should -Be 'Findings'
        (& $statusOf $results 'Lint').Summary | Should -Be '1 errors, 2 warnings, 0 information, in 4 files'
        (& $statusOf $results 'ProjectRules').Status | Should -Be 'Findings'
        (& $statusOf $results 'ProjectRules').Summary | Should -Be 'CrossPlatform 3, HelpExamples Clean'
    }

    It 'Should fail lint findings when lintMustPass is on, and the Project Rules sets projectRulesMustPass names' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Files = 4; Errors = 1; Warnings = 2; Informations = 0; Top = @('PSAvoidUsingWriteHost: 2') } } -ParameterFilter { $Script -like '*Invoke-ScriptAnalyzer*' }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ HasRuleSets = $true; RuleSets = @([PSCustomObject]@{ Name = 'CrossPlatform'; Status = 'Findings'; Findings = 3 }, [PSCustomObject]@{ Name = 'SecretsScan'; Status = 'Findings'; Findings = 1 }, [PSCustomObject]@{ Name = 'HelpExamples'; Status = 'Clean'; Findings = 0 }) } } -ParameterFilter { $Script -like '*Invoke-MFProjectRules.ps1*' }
        $project = & $newProject 'findingsMustPass'
        @{ moduleName = 'TestModule'; lintMustPass = $true; projectRulesMustPass = [string[]]@('secretsscan', 'HelpExamples') } | Export-Clixml (Join-Path $project 'moduleForgeConfig.xml')
        $results = @(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'Lint','ProjectRules'))
        (& $statusOf $results 'Lint').Status | Should -Be 'Failed'
        (& $statusOf $results 'Lint').Summary | Should -Be '1 errors, 2 warnings, 0 information, in 4 files. Fails the check, as lintMustPass is on'
        (& $statusOf $results 'ProjectRules').Status | Should -Be 'Failed'
        (& $statusOf $results 'ProjectRules').Summary | Should -Be "CrossPlatform 3, SecretsScan 1, HelpExamples Clean. Fails the check, as projectRulesMustPass names SecretsScan. SecretsScan only covers the module's PowerShell code: use a second secret scanner for the whole repository"
    }

    It 'Should keep findings advisory in the sets projectRulesMustPass doesn''t name' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ HasRuleSets = $true; RuleSets = @([PSCustomObject]@{ Name = 'CrossPlatform'; Status = 'Findings'; Findings = 3 }, [PSCustomObject]@{ Name = 'SecretsScan'; Status = 'Clean'; Findings = 0 }) } } -ParameterFilter { $Script -like '*Invoke-MFProjectRules.ps1*' }
        $project = & $newProject 'findingsAdvisory'
        @{ moduleName = 'TestModule'; projectRulesMustPass = [string[]]@('SecretsScan') } | Export-Clixml (Join-Path $project 'moduleForgeConfig.xml')
        (@(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'ProjectRules'))[0]).Status | Should -Be 'Findings'
    }

    It 'Should fail when projectRulesMustPass names a set that didn''t run, as the Project Rules workflow''s check does' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ HasRuleSets = $true; RuleSets = @([PSCustomObject]@{ Name = 'CrossPlatform'; Status = 'Clean'; Findings = 0 }) } } -ParameterFilter { $Script -like '*Invoke-MFProjectRules.ps1*' }
        $project = & $newProject 'findingsMissing'
        @{ moduleName = 'TestModule'; projectRulesMustPass = [string[]]@('SecretScan') } | Export-Clixml (Join-Path $project 'moduleForgeConfig.xml')
        $rules = @(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'ProjectRules'))[0]
        $rules.Status | Should -Be 'Failed'
        $rules.Summary | Should -Be 'CrossPlatform Clean. Fails the check, as projectRulesMustPass names SecretScan, which didn''t run'
    }

    It 'Should give the commonest lint rules, then where each finding is, naming the file with every finding when there are more' {
        Mock Invoke-MFChildPowerShell {
            [PSCustomObject]@{ Files = 4; Errors = 0; Warnings = 52; Informations = 0; Top = @('PSAvoidUsingWriteHost: 52'); All = @(1..52 | ForEach-Object { [PSCustomObject]@{ Path = 'source/private/Get-Thing.ps1'; Line = $_; RuleName = 'PSAvoidUsingWriteHost'; Severity = 'Warning'; Message = 'Uses Write-Host' } }) }
        } -ParameterFilter { $Script -like '*Invoke-ScriptAnalyzer*' }
        $project = & $newProject 'lintWhere'
        $lint = @(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'Lint'))[0]
        $lint.Detail[1] | Should -Be 'source/private/Get-Thing.ps1:1 PSAvoidUsingWriteHost (Warning): Uses Write-Host'
        $lint.Detail[-1] | Should -Be 'and 2 more, with every finding in C:/temp/ModuleForge/preflight/Lint.json'
        Should -Invoke Save-MFPreFlightDetail -Times 1 -Exactly -ParameterFilter { $Step -eq 'Lint' -and $ProjectRoot -eq (Resolve-Path -LiteralPath $project).ProviderPath -and @($Finding).Count -eq 52 }
    }

    It 'Should ask for every lint finding, from the project root' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Files = 0; Errors = 0; Warnings = 0; Informations = 0; Top = @(); All = @() } } -ParameterFilter { $Script -like '*Invoke-ScriptAnalyzer*' }
        $lint = @(Invoke-MFPreFlight -ModulePath (& $newProject 'lintAsks') -Skip (& $skipAllBut 'Lint'))[0]
        $lint.Detail | Should -BeNullOrEmpty
        Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script -like '*All = *GetRelativePath*' }
    }

    It 'Should keep where each rule set''s findings are in the Project Rules Detail' {
        Mock Invoke-MFChildPowerShell {
            [PSCustomObject]@{ HasRuleSets = $true; RuleSets = @([PSCustomObject]@{ Name = 'CrossPlatform'; Status = 'Findings'; Findings = 1; All = @([PSCustomObject]@{ Path = 'source/private/Get-Thing.ps1'; Line = 3; RuleName = 'Measure-MFCrossPlatformExe'; Severity = 'Warning'; Message = 'names a .exe' }) }) }
        } -ParameterFilter { $Script -like '*Invoke-MFProjectRules.ps1*' }
        $rules = @(Invoke-MFPreFlight -ModulePath (& $newProject 'rulesWhere') -Skip (& $skipAllBut 'ProjectRules'))[0]
        $rules.Detail[0].Where | Should -Be 'source/private/Get-Thing.ps1:3 Measure-MFCrossPlatformExe: names a .exe'
        Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script -like '*Invoke-MFProjectRules.ps1*' -and $Script -like '*All = @(*& $entry*' }
    }

    It 'Should skip Build Test when the build failed, as there''s nothing to test' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'Unable to read source/functions/Get-Thing.ps1' } } -ParameterFilter { $Script -like '*Invoke-MFBuildPreRelease*' }
        $results = @(Invoke-MFPreFlight -ModulePath (& $newProject 'failedBuild') -Skip (& $skipAllBut 'Build','BuildTest'))
        (& $statusOf $results 'Build').Status | Should -Be 'Failed'
        (& $statusOf $results 'BuildTest').Status | Should -Be 'Skipped'
    }
}

Describe 'Invoke-MFPreFlight progress and durations' {
    It 'Should give each check''s duration, in whole seconds, and show it' {
        Mock Invoke-MFChildPowerShell $passingRun
        $results = @(Invoke-MFPreFlight -ModulePath (& $newProject 'durations') -Skip (& $skipAllBut 'ModuleForge','Lint'))
        $results.Duration | ForEach-Object { $_ | Should -BeOfType [TimeSpan]; $_.Milliseconds | Should -Be 0 }
        ($results | Format-Table | Out-String) | Should -BeLike '*Duration*'
    }

    #Each line a little apart, as the progress is shown at most four times a second
    It 'Should show the test files Pester has finished, and the failures so far, as Pester writes them' {
        Mock Write-Progress {}
        Mock Invoke-MFChildPowerShell {
            foreach($line in @(
                'Running tests from 4 files.'
                '[+] C:\p\source\functions\Get-A.Tests.ps1 1.2s (3 tests)'
                '[-] Get-B.Should work 30ms'
                ' at <ScriptBlock>, C:\p\source\functions\Get-B.Tests.ps1:12'
                '[-] Discovery in C:\p\tests\Broken.Tests.ps1 failed with:'
            )){ Start-Sleep -Milliseconds 260; & $OnOutput $line ([TimeSpan]::FromSeconds(135)) }
            & $passingRun
        } -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' }
        $null = Invoke-MFPreFlight -ModulePath (& $newProject 'progress') -Skip (& $skipAllBut 'Tests')
        Should -Invoke Write-Progress -Times 1 -Exactly -ParameterFilter { $Status -eq 'Tests: 3 of 4 test files, 1 failed so far, 2m 15s' }
    }

    It 'Should show the last line a check wrote, with the time it''s taken' {
        Mock Write-Progress {}
        Mock Invoke-MFChildPowerShell { Start-Sleep -Milliseconds 260; & $OnOutput '3 of 9 files: Get-Thing.ps1' ([TimeSpan]::FromSeconds(4)); & $passingRun } -ParameterFilter { $Script -like '*Invoke-ScriptAnalyzer*' }
        $null = Invoke-MFPreFlight -ModulePath (& $newProject 'lintProgress') -Skip (& $skipAllBut 'Lint')
        Should -Invoke Write-Progress -Times 1 -Exactly -ParameterFilter { $Status -eq 'Lint: 3 of 9 files: Get-Thing.ps1, 4s' }
    }
}

Describe 'Invoke-MFPreFlight -TestScope Changed' {
    BeforeAll{
        Mock Invoke-MFChildPowerShell $passingRun
        #Not a git repository, so the changes are since the last release
        Mock Get-MFGitVersionTag { [PSCustomObject]@{ Tag = 'v1.2.0'; Version = [semver]'1.2.0' } }
    }

    It 'Should run only the tests for what changed, without coverage, and list the changes no test names' {
        Mock Get-MFChangedTest { [PSCustomObject]@{ ChangedFiles = @('source/functions/Get-A.ps1', 'source/functions/Get-B.ps1'); TestFiles = @('source/functions/Get-A.Tests.ps1'); Untested = @('source/functions/Get-B.ps1') } }
        $tests = @(Invoke-MFPreFlight -ModulePath (& $newProject 'changed') -Skip (& $skipAllBut 'Tests') -TestScope Changed)[0]
        $tests.Status | Should -Be 'Passed'
        $tests.Summary | Should -Be '10 passed, 0 failed, coverage 95% against 75%, from 1 test files for the 2 files changed since v1.2.0. Only these, so no coverage'
        $tests.Detail | Should -Be @('No test names it: source/functions/Get-B.ps1')
        Should -Invoke Get-MFChangedTest -Times 1 -Exactly -ParameterFilter { $Since -eq 'v1.2.0' }
        Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script -like '*-SkipCodeCoverage -TestPath*Get-A.Tests.ps1*' }
    }

    It 'Should add the tests for what uses the changes, with -TestScope Affected' {
        Mock Get-MFChangedTest { [PSCustomObject]@{ ChangedFiles = @('source/private/Get-B.ps1'); AffectedFiles = @('source/functions/Get-A.ps1', 'source/functions/Get-R.ps1'); TestFiles = @('source/functions/Get-A.Tests.ps1', 'source/functions/Get-R.Tests.ps1'); Untested = @() } }
        $tests = @(Invoke-MFPreFlight -ModulePath (& $newProject 'affected') -Skip (& $skipAllBut 'Tests') -TestScope Affected)[0]
        $tests.Summary | Should -Be '10 passed, 0 failed, coverage 95% against 75%, from 2 test files for the 1 files changed since v1.2.0, and 2 files that use them. Only these, so no coverage'
        Should -Invoke Get-MFChangedTest -Times 1 -Exactly -ParameterFilter { $Affected }
        Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script -like '*Get-A.Tests.ps1*Get-R.Tests.ps1*' }
    }

    It 'Should run every test, and check every file, when a shared file changed with -TestScope Affected, and say why' {
        Mock Get-MFSharedChange { 'scripts/Invoke-MFPester.ps1', 'moduleForgeConfig.xml' }
        Mock Get-MFChangedTest {}
        $results = @(Invoke-MFPreFlight -ModulePath (& $newProject 'affectedShared') -Skip (& $skipAllBut 'Tests','ProjectRules') -TestScope Affected)
        $tests = & $statusOf $results 'Tests'
        $tests.Summary | Should -Be '10 passed, 0 failed, coverage 95% against 75%. Every test, not only the affected ones, as any of them could depend on a shared file, and scripts/Invoke-MFPester.ps1 and 1 more changed'
        $tests.Detail | Should -Be 'Shared, so every test ran: scripts/Invoke-MFPester.ps1', 'Shared, so every test ran: moduleForgeConfig.xml'
        (& $statusOf $results 'ProjectRules').Summary | Should -Be 'HelpExamples Clean'
        Should -Invoke Get-MFSharedChange -Times 1 -Exactly -ParameterFilter { $Since -eq 'v1.2.0' }
        Should -Invoke Get-MFChangedTest -Times 0 -Exactly
        Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' -and $Script -notlike '*-TestPath*' }
    }

    It 'Should keep to the changed files with -TestScope Changed, whatever they are' {
        Mock Get-MFSharedChange { 'scripts/Invoke-MFPester.ps1' }
        Mock Get-MFChangedTest { [PSCustomObject]@{ ChangedFiles = @('scripts/Invoke-MFPester.ps1'); TestFiles = @('source/functions/Get-A.Tests.ps1'); Untested = @() } }
        $null = Invoke-MFPreFlight -ModulePath (& $newProject 'changedShared') -Skip (& $skipAllBut 'Tests') -TestScope Changed
        Should -Invoke Get-MFSharedChange -Times 0 -Exactly
        Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script -like '*-TestPath*' }
    }

    It 'Should only ask for what uses the changes with -TestScope Affected' {
        Mock Get-MFChangedTest { [PSCustomObject]@{ ChangedFiles = @('source/functions/Get-A.ps1'); TestFiles = @('source/functions/Get-A.Tests.ps1'); Untested = @() } }
        $null = Invoke-MFPreFlight -ModulePath (& $newProject 'changedOnly') -Skip (& $skipAllBut 'Tests') -TestScope Changed
        Should -Invoke Get-MFChangedTest -Times 1 -Exactly -ParameterFilter { !$Affected }
    }

    It 'Should skip the tests when no test goes with the changes' {
        Mock Get-MFChangedTest { [PSCustomObject]@{ ChangedFiles = @('README.md'); TestFiles = @(); Untested = @('README.md') } }
        $tests = @(Invoke-MFPreFlight -ModulePath (& $newProject 'changedNoTests') -Skip (& $skipAllBut 'Tests') -TestScope Changed)[0]
        $tests.Status | Should -Be 'Skipped'
        $tests.Summary | Should -Be 'No tests for the 1 files changed since v1.2.0'
        Should -Invoke Invoke-MFChildPowerShell -Times 0 -Exactly -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' }
    }

    It 'Should run every test when there''s nothing to compare the changes with' {
        Mock Get-MFGitVersionTag {}
        Mock Get-MFChangedTest {}
        $tests = @(Invoke-MFPreFlight -ModulePath (& $newProject 'changedNoRelease') -Skip (& $skipAllBut 'Tests') -TestScope Changed)[0]
        $tests.Summary | Should -BeLike '*every test, as there was nothing to compare the changes with'
        Should -Invoke Get-MFChangedTest -Times 0 -Exactly
        Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script -notlike '*-TestPath*' }
    }

    It 'Should check only the changed files against the Project Rules' {
        Mock Get-MFChangedTest { [PSCustomObject]@{ ChangedFiles = @('source/functions/Get-A.ps1', 'README.md'); TestFiles = @(); Untested = @() } }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ HasRuleSets = $true; Scoped = $true; Files = 1; RuleSets = @([PSCustomObject]@{ Name = 'HelpExamples'; Status = 'Clean'; Findings = 0 }) } } -ParameterFilter { $Script -like '*Invoke-MFProjectRules.ps1*' }
        $rules = @(Invoke-MFPreFlight -ModulePath (& $newProject 'rulesChanged') -Skip (& $skipAllBut 'ProjectRules') -TestScope Affected)[0]
        $rules.Status | Should -Be 'Passed'
        $rules.Summary | Should -Be 'HelpExamples Clean. Only the 1 file changed since v1.2.0'
        Should -Invoke Get-MFChangedTest -Times 1 -Exactly -ParameterFilter { $Since -eq 'v1.2.0' -and !$Affected }
        Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script.Contains("`$pathList = @('source/functions/Get-A.ps1','README.md')") }
    }

    It 'Should skip the Project Rules when no file they check changed' {
        Mock Get-MFChangedTest { [PSCustomObject]@{ ChangedFiles = @('README.md'); TestFiles = @(); Untested = @() } }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ HasRuleSets = $true; Scoped = $true; Files = 0; RuleSets = @([PSCustomObject]@{ Name = 'HelpExamples'; Status = 'Clean'; Findings = 0 }) } } -ParameterFilter { $Script -like '*Invoke-MFProjectRules.ps1*' }
        $rules = @(Invoke-MFPreFlight -ModulePath (& $newProject 'rulesNoneChanged') -Skip (& $skipAllBut 'ProjectRules') -TestScope Changed)[0]
        $rules.Status | Should -Be 'Skipped'
        $rules.Summary | Should -Be 'No files the rules check changed since v1.2.0'
    }

    It 'Should check every file with a copy of Invoke-MFProjectRules.ps1 from before -Path, and say why' {
        Mock Get-MFChangedTest { [PSCustomObject]@{ ChangedFiles = @('source/functions/Get-A.ps1'); TestFiles = @(); Untested = @() } }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ HasRuleSets = $true; Scoped = $false; Files = 9; RuleSets = @([PSCustomObject]@{ Name = 'HelpExamples'; Status = 'Clean'; Findings = 0 }) } } -ParameterFilter { $Script -like '*Invoke-MFProjectRules.ps1*' }
        $rules = @(Invoke-MFPreFlight -ModulePath (& $newProject 'rulesOldScript') -Skip (& $skipAllBut 'ProjectRules') -TestScope Affected)[0]
        $rules.Status | Should -Be 'Passed'
        $rules.Summary | Should -BeLike 'HelpExamples Clean. Every file, as scripts/Invoke-MFProjectRules.ps1 is from before -Path*'
    }

    It 'Should check every file against the Project Rules when there''s nothing to compare the changes with' {
        Mock Get-MFGitVersionTag {}
        Mock Get-MFChangedTest {}
        $rules = @(Invoke-MFPreFlight -ModulePath (& $newProject 'rulesNoRelease') -Skip (& $skipAllBut 'ProjectRules') -TestScope Changed)[0]
        $rules.Summary | Should -BeLike '*. Every file, as there was nothing to compare the changes with'
        Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script.Contains('$pathList = $null') }
    }
}

Describe 'Invoke-MFPreFlight Project Rules without -TestScope' {
    It 'Should check every file, without looking for changes' {
        Mock Invoke-MFChildPowerShell $passingRun
        Mock Get-MFChangedTest {}
        $rules = @(Invoke-MFPreFlight -ModulePath (& $newProject 'rulesAll') -Skip (& $skipAllBut 'ProjectRules'))[0]
        $rules.Summary | Should -Be 'HelpExamples Clean'
        Should -Invoke Get-MFChangedTest -Times 0 -Exactly
        Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script.Contains('$pathList = $null') }
    }
}

Describe 'Invoke-MFPreFlight skips what the project doesn''t have' {
    BeforeAll{
        Mock Invoke-MFChildPowerShell $passingRun
    }

    It 'Should skip the tests, Project Rules, the exceptions and the audit, pointing to Update-MFProjectTemplate, when their scripts are missing' {
        $results = @(Invoke-MFPreFlight -ModulePath (& $newProject 'noScripts' -NoScripts) -Skip (& $skipAllBut 'Tests','ProjectRules','Exceptions','Audit'))
        foreach($step in 'Tests','ProjectRules','Exceptions','Audit')
        {
            (& $statusOf $results $step).Status | Should -Be 'Skipped'
            (& $statusOf $results $step).Summary | Should -BeLike '*Update-MFProjectTemplate*'
        }
    }

    It 'Should report the exceptions as Findings, never Failed, comparing with where the work starts, and list each in the Detail' {
        Mock Get-MFGitVersionTag { [PSCustomObject]@{ Tag = 'v1.2.0-prev003'; Version = [semver]'1.2.0-prev003' } }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Exceptions = @(
            [PSCustomObject]@{ Kind = 'Suppression'; Where = 'source/functions/Get-Thing.ps1:3'; Name = 'PSAvoidUsingWriteHost in Get-Thing'; Detail = 'Justification: Writes to the console on purpose' }
            [PSCustomObject]@{ Kind = 'Skip'; Where = 'source/functions/Get-Thing.Tests.ps1:2'; Name = 'Get-Thing > Gets the thing'; Detail = 'It -Skip' }
            [PSCustomObject]@{ Kind = 'Skip'; Where = 'source/functions/Get-Thing.Tests.ps1:6'; Name = 'Get-Thing > Gets it later'; Detail = 'Set-ItResult -Pending, with no -Because' }
            [PSCustomObject]@{ Kind = 'Setting'; Where = 'moduleForgeConfig.xml'; Name = 'coverageTarget'; Detail = 'Lowered from 85% to 70%' }
        ) } } -ParameterFilter { $Script -like '*Get-MFRuleException.ps1*' }
        $exceptions = @(Invoke-MFPreFlight -ModulePath (& $newProject 'exceptionsFound') -Skip (& $skipAllBut 'Exceptions'))[0]
        $exceptions.Status | Should -Be 'Findings'
        $exceptions.Summary | Should -Be '1 suppression, 2 skipped tests, 1 check loosened or changed since v1.2.0-prev003, each a decision to check'
        $exceptions.Detail[0] | Should -Be 'source/functions/Get-Thing.ps1:3 Suppression: PSAvoidUsingWriteHost in Get-Thing: Justification: Writes to the console on purpose'
        $exceptions.Detail[3] | Should -Be 'moduleForgeConfig.xml Setting: coverageTarget: Lowered from 85% to 70%'
        Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script -like "*Get-MFRuleException.ps1*-Base 'v1.2.0-prev003'*" }
    }

    It 'Should say there are no exceptions when the work makes none' {
        Mock Get-MFGitVersionTag { [PSCustomObject]@{ Tag = 'v1.2.0-prev003'; Version = [semver]'1.2.0-prev003' } }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Exceptions = @() } } -ParameterFilter { $Script -like '*Get-MFRuleException.ps1*' }
        $exceptions = @(Invoke-MFPreFlight -ModulePath (& $newProject 'exceptionsNone') -Skip (& $skipAllBut 'Exceptions'))[0]
        $exceptions.Status | Should -Be 'Passed'
        $exceptions.Summary | Should -Be 'No new suppressions, skipped tests or loosened checks since v1.2.0-prev003'
    }

    It 'Should skip the exceptions when there''s nothing to compare with, without running the script' {
        Mock Get-MFGitVersionTag { }
        Mock Invoke-MFChildPowerShell { throw 'should not run' } -ParameterFilter { $Script -like '*Get-MFRuleException.ps1*' }
        $exceptions = @(Invoke-MFPreFlight -ModulePath (& $newProject 'exceptionsNoBase') -Skip (& $skipAllBut 'Exceptions'))[0]
        $exceptions.Status | Should -Be 'Skipped'
        $exceptions.Summary | Should -BeLike 'Nothing to compare with*'
    }

    It 'Should fail the exceptions step, saying why, when the script can''t run' {
        Mock Get-MFGitVersionTag { [PSCustomObject]@{ Tag = 'v1.2.0-prev003'; Version = [semver]'1.2.0-prev003' } }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = "Couldn't find where this branch left v1.2.0-prev003" } } -ParameterFilter { $Script -like '*Get-MFRuleException.ps1*' }
        $exceptions = @(Invoke-MFPreFlight -ModulePath (& $newProject 'exceptionsError') -Skip (& $skipAllBut 'Exceptions'))[0]
        $exceptions.Status | Should -Be 'Failed'
        $exceptions.Summary | Should -Be "Didn't run: Couldn't find where this branch left v1.2.0-prev003"
    }

    It 'Should skip Build Test when there''s no buildTest folder' {
        $results = @(Invoke-MFPreFlight -ModulePath (& $newProject 'noBuildTest' -NoBuildTest) -Skip (& $skipAllBut 'Build','BuildTest'))
        (& $statusOf $results 'BuildTest').Status | Should -Be 'Skipped'
    }

    It 'Should run Build Test with the project''s Invoke-MFBuildTest.ps1, as Build and Release does, and give its reason for failing' {
        $root = & $newProject 'buildTestScript'
        $null = New-Item -ItemType File -Path (Join-Path $root 'scripts/Invoke-MFBuildTest.ps1')
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Version = '0.0.0-zprev003' } } -ParameterFilter { $Script -like '*Invoke-MFBuildPreRelease*' }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 0; Failed = 0; Result = 'Failed'; FailedContainers = 0; FailedTests = @(); Note = 'TestModule''s RequiredModules lists Not.Listed, not in BuildDependencies.psd1' } } -ParameterFilter { $Script -like '*Invoke-MFBuildTest.ps1*-ModuleFolder*' }
        $buildTest = & $statusOf @(Invoke-MFPreFlight -ModulePath $root -Skip (& $skipAllBut 'Build','BuildTest')) 'BuildTest'
        $buildTest.Status | Should -Be 'Failed'
        $buildTest.Summary | Should -BeLike '*Not.Listed, not in BuildDependencies.psd1*'
    }

    It 'Should skip Build Test when the project''s Invoke-MFBuildTest.ps1 finds no tests, saying so' {
        $root = & $newProject 'buildTestScriptEmpty'
        $null = New-Item -ItemType File -Path (Join-Path $root 'scripts/Invoke-MFBuildTest.ps1')
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Version = '0.0.0-zprev003' } } -ParameterFilter { $Script -like '*Invoke-MFBuildPreRelease*' }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 0; Failed = 0; Result = 'Skipped'; FailedContainers = 0; FailedTests = @(); Note = 'No *.Tests.ps1 in buildTest/, so there is no build test' } } -ParameterFilter { $Script -like '*Invoke-MFBuildTest.ps1*' }
        $buildTest = & $statusOf @(Invoke-MFPreFlight -ModulePath $root -Skip (& $skipAllBut 'Build','BuildTest')) 'BuildTest'
        $buildTest.Status | Should -Be 'Skipped'
        $buildTest.Summary | Should -BeLike 'No `*.Tests.ps1 in buildTest/*'
    }

    It 'Should report the audit''s findings as Findings, never Failed, with each check''s first findings in the Detail' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Checks = @(
            [PSCustomObject]@{ Name = 'LeftOut'; Status = 'Findings'; Findings = 1; All = @([PSCustomObject]@{ Path = 'source/private/Get-Thing.txt'; Name = 'Get-Thing.txt'; Reason = 'Not a .ps1 file, so the build leaves it out' }) }
            [PSCustomObject]@{ Name = 'Untested'; Status = 'Findings'; Findings = 2; All = @('A', 'B' | ForEach-Object { [PSCustomObject]@{ Path = "source/functions/Get-$_.ps1"; Name = "Get-$_"; Reason = "No Get-$_.Tests.ps1 in source or tests" } }) }
            [PSCustomObject]@{ Name = 'Uncalled'; Status = 'Clean'; Findings = 0; All = @() }
        ) } } -ParameterFilter { $Script -like '*Invoke-MFModuleAudit.ps1*' }
        $audit = @(Invoke-MFPreFlight -ModulePath (& $newProject 'auditFindings') -Skip (& $skipAllBut 'Audit'))[0]
        $audit.Status | Should -Be 'Findings'
        $audit.Summary | Should -Be '1 file the build leaves out, 2 files with no test'
        $audit.Detail[1].Where | Should -Contain 'source/functions/Get-B.ps1: No Get-B.Tests.ps1 in source or tests'
        Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script -like '*Invoke-MFModuleAudit.ps1*-ProjectPath*' }
    }

    It 'Should say the audit found nothing when every check is clean' {
        $audit = @(Invoke-MFPreFlight -ModulePath (& $newProject 'auditClean') -Skip (& $skipAllBut 'Audit'))[0]
        $audit.Status | Should -Be 'Passed'
        $audit.Summary | Should -Be 'Nothing left out of the build, every file has a test, every private function is called, and every command called is provided'
    }

    It 'Should name one private function nothing calls in the singular' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Checks = @([PSCustomObject]@{ Name = 'Uncalled'; Status = 'Findings'; Findings = 1; Where = @('x') }) } } -ParameterFilter { $Script -like '*Invoke-MFModuleAudit.ps1*' }
        (@(Invoke-MFPreFlight -ModulePath (& $newProject 'auditOne') -Skip (& $skipAllBut 'Audit'))[0]).Summary | Should -Be '1 private function nothing calls'
    }

    It 'Should count the commands called that nothing provides' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Checks = @(
            [PSCustomObject]@{ Name = 'Untested'; Status = 'Findings'; Findings = 1; Where = @('x') }
            [PSCustomObject]@{ Name = 'Undefined'; Status = 'Findings'; Findings = 2; Where = @('source/functions/Get-Thing.ps1: Called at line 3, but nothing provides it', 'y') }
        ) } } -ParameterFilter { $Script -like '*Invoke-MFModuleAudit.ps1*' }
        $audit = @(Invoke-MFPreFlight -ModulePath (& $newProject 'auditUndefined') -Skip (& $skipAllBut 'Audit'))[0]
        $audit.Status | Should -Be 'Findings'
        $audit.Summary | Should -Be '1 file with no test, 2 commands called that nothing provides'
    }

    It 'Should skip Project Rules when the project has none' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ HasRuleSets = $false; RuleSets = @() } } -ParameterFilter { $Script -like '*Invoke-MFProjectRules.ps1*' }
        $rules = @(Invoke-MFPreFlight -ModulePath (& $newProject 'noRules') -Skip (& $skipAllBut 'ProjectRules'))[0]
        $rules.Status | Should -Be 'Skipped'
        $rules.Summary | Should -BeLike '*Add-MFProjectRules*'
    }

    It 'Should skip lint when PSScriptAnalyzer isn''t installed' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ NotAvailable = $true } } -ParameterFilter { $Script -like '*Invoke-ScriptAnalyzer*' }
        (@(Invoke-MFPreFlight -ModulePath (& $newProject 'noAnalyzer') -Skip (& $skipAllBut 'Lint'))[0]).Status | Should -Be 'Skipped'
    }

    It 'Should leave out the checks in -Skip, and not run them' {
        $results = @(Invoke-MFPreFlight -ModulePath (& $newProject 'skip') -Skip (& $skipAllBut 'ModuleForge'))
        $results.Step | Should -Be @('ModuleForge')
        Should -Invoke Invoke-MFChildPowerShell -Times 0 -Exactly
    }

    It 'Should skip the release notes when git can''t read the history' {
        Mock Get-MFGitVersionTag { throw 'Unable to read the git tags: fatal: not a git repository' }
        $notes = @(Invoke-MFPreFlight -ModulePath (& $newProject 'noGit') -Skip (& $skipAllBut 'ReleaseNotes'))[0]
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
        $notes = @(Invoke-MFPreFlight -ModulePath (& $newProject 'stable') -Skip (& $skipAllBut 'ReleaseNotes') -ReleaseNotes Stable)[0]
        $notes.Detail | Should -BeLike "# Complete Series Change Log`n_Everything since v1.1.0, the last stable release._*- a fix*"
        Should -Invoke Get-MFGitChangeLog -Times 1 -Exactly -ParameterFilter { $FromLastStable }
    }
}

Describe 'Invoke-MFPreFlight Templates' {
    BeforeAll{
        Mock Get-MFProjectFacts { [PSCustomObject]@{ ModuleName = 'TestModule' } }
        Mock Compare-MFProjectDefault {}
    }

    It 'Should warn, listing them, when templates are outdated or missing' {
        Mock Get-MFProjectTemplate { @(
            [PSCustomObject]@{ Path = '.github/workflows/pesterTest.yml'; Status = 'Outdated'; Version = '1.4.1' }
            [PSCustomObject]@{ Path = 'scripts/Invoke-MFPester.ps1'; Status = 'Missing'; Version = $null }
            [PSCustomObject]@{ Path = '.github/workflows/buildandrelease.yml'; Status = 'Customised'; Version = $null }
            [PSCustomObject]@{ Path = '.github/workflows/buildTest.yml'; Status = 'NotEnabled'; Version = $null }
        ) }
        $templates = @(Invoke-MFPreFlight -ModulePath (& $newProject 'outdatedTemplates') -Skip (& $skipAllBut 'Templates'))[0]
        $templates.Status | Should -Be 'Warning'
        $templates.Summary | Should -Be '1 outdated, 1 missing, 1 changed by you. Update-MFProjectTemplate updates them'
        $templates.Detail | Should -Contain '.github/workflows/pesterTest.yml: Outdated (1.4.1)'
        $templates.Detail | Should -Not -Contain '.github/workflows/buildTest.yml: NotEnabled'
    }

    It 'Should pass when only your own changes differ, as those are deliberate' {
        Mock Get-MFProjectTemplate { @(
            [PSCustomObject]@{ Path = '.github/workflows/pesterTest.yml'; Status = 'Current' }
            [PSCustomObject]@{ Path = '.github/workflows/buildandrelease.yml'; Status = 'Customised' }
        ) }
        $templates = @(Invoke-MFPreFlight -ModulePath (& $newProject 'customisedTemplates') -Skip (& $skipAllBut 'Templates'))[0]
        $templates.Status | Should -Be 'Passed'
        $templates.Summary | Should -Be '1 current, 1 changed by you'
    }

    It 'Should warn about a .example left from an earlier ModuleForge, saying what to do with it' {
        Mock Get-MFProjectTemplate { @(
            [PSCustomObject]@{ Path = '.github/workflows/pesterTest.yml'; Status = 'Current' }
            [PSCustomObject]@{ Path = '.github/workflows/buildTest.yml.example'; Status = 'Leftover'; Note = 'Add-MFProjectWorkflow -Name BuildTest turns it on, keeping any changes made to it. Or delete it' }
        ) }
        $templates = @(Invoke-MFPreFlight -ModulePath (& $newProject 'leftoverTemplates') -Skip (& $skipAllBut 'Templates'))[0]
        $templates.Status | Should -Be 'Warning'
        $templates.Summary | Should -Be '1 current, 0 changed by you, 1 left from an earlier ModuleForge. The Detail says what to do with each'
        $templates.Detail | Should -Be '.github/workflows/buildTest.yml.example: Leftover. Add-MFProjectWorkflow -Name BuildTest turns it on, keeping any changes made to it. Or delete it'
    }

    It 'Should name leftovers alongside outdated templates' {
        Mock Get-MFProjectTemplate { @(
            [PSCustomObject]@{ Path = '.github/workflows/pesterTest.yml'; Status = 'Outdated'; Version = '1.4.1' }
            [PSCustomObject]@{ Path = '.github/workflows/docsUpdate.yml.example'; Status = 'Leftover'; Note = 'Unused, as .github/workflows/docsUpdate.yml is there. Delete it' }
        ) }
        $templates = @(Invoke-MFPreFlight -ModulePath (& $newProject 'leftoverAndOutdated') -Skip (& $skipAllBut 'Templates'))[0]
        $templates.Summary | Should -Be '1 outdated, 0 missing, 0 changed by you, 1 left from an earlier ModuleForge. Update-MFProjectTemplate updates them'
        $templates.Detail.Count | Should -Be 2
    }
}

Describe 'Invoke-MFPreFlight Commits' {
    BeforeAll{
        Mock Get-MFGitVersionTag { [PSCustomObject]@{ Tag = 'v1.2.0'; Version = [semver]'1.2.0' } }
    }

    It 'Should warn about a subject with no prefix or an unknown prefix, and note a long one' {
        Mock Get-MFGitCommit { @(
            [PSCustomObject]@{ ShortHash = 'aaa1111'; Subject = 'feat(Get-Thing): adds -Force'; Body = '' }
            [PSCustomObject]@{ ShortHash = 'bbb2222'; Subject = 'fixed the thing'; Body = '' }
            [PSCustomObject]@{ ShortHash = 'ccc3333'; Subject = 'feature: a long form prefix'; Body = '' }
            [PSCustomObject]@{ ShortHash = 'ddd4444'; Subject = "fix: $('a' * 120)"; Body = '' }
            [PSCustomObject]@{ ShortHash = 'eee5555'; Subject = 'chore: tidy, which is known but left out'; Body = '' }
        ) }
        $commits = @(Invoke-MFPreFlight -ModulePath (& $newProject 'badCommits') -Skip (& $skipAllBut 'Commits'))[0]
        $commits.Status | Should -Be 'Warning'
        $commits.Summary | Should -Be '2 of 5 commits since v1.2.0 would be left out of the release notes, with no prefix this project knows, and 1 with a long subject'
        ($commits.Detail -join "`n") | Should -BeLike "*bbb2222*no prefix*"
        ($commits.Detail -join "`n") | Should -BeLike "*ccc3333*feature: isn't a prefix this project knows*"
        ($commits.Detail -join "`n") | Should -BeLike "*ddd4444*125 characters. 120 or fewer reads better*"
        ($commits.Detail -join "`n") | Should -Not -BeLike '*aaa1111*'
        ($commits.Detail -join "`n") | Should -Not -BeLike '*eee5555*'
    }

    It 'Should only note a long subject, as it isn''t left out, so the check still passes' {
        Mock Get-MFGitCommit { @(
            [PSCustomObject]@{ ShortHash = 'ggg7777'; Subject = "fix: $('b' * 300)"; Body = '' }
            [PSCustomObject]@{ ShortHash = 'hhh8888'; Subject = "fix: $('c' * 115)"; Body = '' }
        ) }
        $commits = @(Invoke-MFPreFlight -ModulePath (& $newProject 'longSubject') -Skip (& $skipAllBut 'Commits'))[0]
        $commits.Status | Should -Be 'Passed'
        $commits.Summary | Should -Be '2 commits since v1.2.0, each with a prefix this project knows, and 1 with a long subject'
        @($commits.Detail).Count | Should -Be 1
        $commits.Detail[0] | Should -BeLike 'ggg7777*305 characters*'
    }

    It 'Should know a prefix the project added with changeLogTypes' {
        Mock Get-MFGitCommit { [PSCustomObject]@{ ShortHash = 'fff6666'; Subject = 'security: closes the hole'; Body = '' } }
        $project = & $newProject 'customPrefix'
        @{ moduleName = 'TestModule'; changeLogTypes = @{ security = 'Security Fixes' } } | Export-Clixml (Join-Path $project 'moduleForgeConfig.xml')
        (@(Invoke-MFPreFlight -ModulePath $project -Skip (& $skipAllBut 'Commits'))[0]).Status | Should -Be 'Passed'
    }

    It 'Should pass, saying so, when there are no commits to check' {
        Mock Get-MFGitCommit { }
        $commits = @(Invoke-MFPreFlight -ModulePath (& $newProject 'noCommits') -Skip (& $skipAllBut 'Commits'))[0]
        $commits.Status | Should -Be 'Passed'
        $commits.Summary | Should -Be 'No commits since v1.2.0'
    }
}

Describe 'Invoke-MFPreFlight NextRelease' {
    BeforeAll{
        $choiceFor = {
            param([string[]]$Tags, [object[]]$Commits, [string]$Name)
            $tagObjects = @($Tags | ForEach-Object { [PSCustomObject]@{ Tag = "v$_"; Version = [semver]$_ } } | Sort-Object -Property Version -Descending)
            Mock Get-MFGitVersionTag { $tagObjects }.GetNewClosure()
            Mock Get-MFGitCommit { $Commits }.GetNewClosure()
            @(Invoke-MFPreFlight -ModulePath (& $newProject $Name) -Skip (& $skipAllBut 'NextRelease'))[0]
        }
        $feat = [PSCustomObject]@{ ShortHash = 'f000001'; Subject = 'feat(Get-Thing): adds -Force'; Body = '' }
        $fix = [PSCustomObject]@{ ShortHash = 'f000002'; Subject = 'fix: handles nothing'; Body = '' }
        $breakingBang = [PSCustomObject]@{ ShortHash = 'f000003'; Subject = 'feat(Get-Thing)!: returns objects'; Body = '' }
        $breakingBody = [PSCustomObject]@{ ShortHash = 'f000004'; Subject = 'refactor: renames -Path'; Body = "BREAKING CHANGE: -Path is now -LiteralPath" }
        $skippedFeat = [PSCustomObject]@{ ShortHash = 'f000005'; Subject = 'feat: groundwork'; Body = "skip-changelog: true" }
    }

    It 'Should choose <Expected> for <Case>' -ForEach @(
        @{ Case = 'a feature after a stable release'; Tags = @('1.2.0'); Commits = 'feat'; Expected = 'New Prerelease Series: minor' }
        @{ Case = 'only fixes after a stable release'; Tags = @('1.2.0'); Commits = 'fix'; Expected = 'Next Prerelease' }
        @{ Case = 'a ! breaking change after a stable release'; Tags = @('1.2.0'); Commits = 'breakingBang'; Expected = 'New Prerelease Series: major' }
        @{ Case = 'a BREAKING CHANGE body after a stable release'; Tags = @('1.2.0'); Commits = 'breakingBody'; Expected = 'New Prerelease Series: major' }
        @{ Case = 'a feature in a minor series already started'; Tags = @('1.2.0','1.3.0-prev002'); Commits = 'feat'; Expected = 'Next Prerelease, carrying on v1.3.0-prev002*' }
        @{ Case = 'a feature in a patch series'; Tags = @('1.2.0','1.2.1-prev001'); Commits = 'feat'; Expected = 'New Prerelease Series: minor' }
        @{ Case = 'a breaking change in a minor series'; Tags = @('1.2.0','1.3.0-prev002'); Commits = 'breakingBang'; Expected = 'New Prerelease Series: major' }
        @{ Case = 'a breaking change in a major series already started'; Tags = @('1.2.0','2.0.0-prev001'); Commits = 'breakingBang'; Expected = 'Next Prerelease, carrying on v2.0.0-prev001*' }
        @{ Case = 'only a feature marked skip-changelog, which the notes leave out'; Tags = @('1.2.0'); Commits = 'skippedFeat'; Expected = 'No release needed, as nothing since v1.2.0 goes in the release notes' }
        @{ Case = 'no releases yet'; Tags = @(); Commits = 'feat'; Expected = 'Next Prerelease, for the first release, v1.0.0-prev001' }
    ) {
        $commitObject = Get-Variable -Name $Commits -ValueOnly
        $result = & $choiceFor $Tags @($commitObject) "next-$([guid]::NewGuid().Guid)"
        $result.Detail.Choice | Should -BeLike $Expected
        $result.Status | Should -Be 'Passed'
    }

    It 'Should name the commits that decided it' {
        $result = & $choiceFor @('1.2.0') @($breakingBang, $feat) 'nameCommits'
        $result.Detail.Breaking | Should -Be @('f000003 feat(Get-Thing)!: returns objects')
        $result.Summary | Should -BeLike 'New Prerelease Series: major. 1 breaking change since v1.2.0'
    }
}

Describe 'Invoke-MFPreFlight -FailOnError' {
    BeforeAll{
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 9; Failed = 1; Result = 'Failed'; FailedContainers = 0; FailedTests = @('x') } } -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' }
        Mock Invoke-MFChildPowerShell $passingRun -ParameterFilter { $Script -like '*Invoke-ScriptAnalyzer*' }
    }

    It 'Should report every check, then stop with an error naming the ones that failed' {
        $collected = [Collections.Generic.List[object]]::new()
        { Invoke-MFPreFlight -ModulePath (& $newProject 'failOnError') -Skip (& $skipAllBut 'Tests','Lint') -FailOnError | ForEach-Object { $collected.Add($_) } } |
            Should -Throw '*1 check failed: Tests*'
        $collected.Step | Should -Be @('Tests','Lint')
    }

    It 'Should return every result as one JSON array with -AsJson, before stopping with -FailOnError' {
        $collected = [Collections.Generic.List[object]]::new()
        { Invoke-MFPreFlight -ModulePath (& $newProject 'asJson') -Skip (& $skipAllBut 'Tests','Lint') -AsJson -FailOnError | ForEach-Object { $collected.Add($_) } } |
            Should -Throw '*1 check failed: Tests*'
        $collected.Count | Should -Be 1
        $collected[0] | Should -BeOfType [string]
        $read = @($collected[0] | ConvertFrom-Json)
        $read.Step | Should -Be @('Tests','Lint')
        $read[0].Status | Should -Be 'Failed'
        $read[0].Detail | Should -Be @('x')
        $read[0].Duration | Should -Match '^\d\d:\d\d:\d\d$'
    }

    It 'Should not stop when nothing failed, even with findings' {
        Mock Invoke-MFChildPowerShell $passingRun -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' }
        { Invoke-MFPreFlight -ModulePath (& $newProject 'noFailure') -Skip (& $skipAllBut 'Tests','Lint') -FailOnError } | Should -Not -Throw
    }
}

Describe 'Invoke-MFPreFlight Commits follows the changelog''s own rules' {
    BeforeAll{
        Mock Get-MFGitVersionTag { [PSCustomObject]@{ Tag = 'v1.2.0'; Version = [semver]'1.2.0' } }
    }

    It 'Should not flag a breaking change with an unknown prefix, as it''s listed under Breaking Changes, or a skip-changelog commit' {
        Mock Get-MFGitCommit { @(
            [PSCustomObject]@{ ShortHash = 'iii9999'; Subject = 'build!: drops PowerShell 5.1'; Body = '' }
            [PSCustomObject]@{ ShortHash = 'jjj0000'; Subject = 'wip, groundwork'; Body = 'skip-changelog: true' }
            [PSCustomObject]@{ ShortHash = 'kkk1111'; Subject = 'packaging: a new layout'; Body = 'BREAKING CHANGE: the layout moved' }
        ) }
        $commits = @(Invoke-MFPreFlight -ModulePath (& $newProject 'changelogRules') -Skip (& $skipAllBut 'Commits'))[0]
        $commits.Status | Should -Be 'Passed'
        $commits.Detail | Should -BeNullOrEmpty
    }
}

Describe 'Invoke-MFPreFlight Templates failing' {
    It 'Should fail only that check, and carry on with the others' {
        Mock Get-MFProjectTemplate { throw 'the config could not be read' }
        Mock Get-MFGitVersionTag { [PSCustomObject]@{ Tag = 'v1.2.0'; Version = [semver]'1.2.0' } }
        Mock Get-MFGitCommit { }
        $results = @(Invoke-MFPreFlight -ModulePath (& $newProject 'templatesThrow') -Skip (& $skipAllBut 'Templates','Commits'))
        $results.Step | Should -Be @('Templates','Commits')
        $results[0].Status | Should -Be 'Failed'
        $results[0].Summary | Should -BeLike '*the config could not be read*'
    }
}

Describe 'Invoke-MFPreFlight, run again' {
    BeforeAll{
        . (Join-Path $projectRoot 'tests/fixtures/GitRepoFixture.ps1')
        $repo = New-MFTestGitRepo -History @(@{ Message = 'feat: start'; Files = @{ 'source/public/Get-Thing.ps1' = 'function Get-Thing{}'; 'source/public/Get-Thing.Tests.ps1' = '#a test' } })
        $null = New-Item -ItemType Directory -Path (Join-Path $repo 'scripts'), (Join-Path $repo 'buildTest')
        $null = New-Item -ItemType File -Path (Join-Path $repo 'scripts/Invoke-MFPester.ps1')
        @{ moduleName = 'TestModule' } | Export-Clixml (Join-Path $repo 'moduleForgeConfig.xml')
        Mock Invoke-MFChildPowerShell $passingRun
        $run = { param([hashtable]$More = @{}) @(Invoke-MFPreFlight -ModulePath $repo -Skip (& $skipAllBut 'Tests','Lint','Build','BuildTest') @More) }
    }
    AfterAll{
        Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction Ignore
    }

    It 'Should give the last pass''s results when nothing has changed, running nothing, and run it all with -Force' {
        $first = & $run
        $first.Status | Should -Be @('Passed', 'Passed', 'Passed', 'Passed')
        Should -Invoke Invoke-MFChildPowerShell -Times 4 -Exactly
        $again = & $run
        Should -Invoke Invoke-MFChildPowerShell -Times 4 -Exactly
        $again.Step | Should -Be $first.Step
        $again[0].Summary | Should -BeLike "$($first[0].Summary) (from the run at *, as nothing has changed since. -Force runs it again)"
        $null = & $run @{ Force = $true }
        Should -Invoke Invoke-MFChildPowerShell -Times 8 -Exactly
    }

    It 'Should run again once a file has changed, and not remember a run that failed' {
        $null = & $run
        Set-Content -LiteralPath (Join-Path $repo 'source/public/Get-Thing.ps1') -Value 'function Get-Thing{ 1 }'
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Files = 1; Errors = 1; Error = 'crashed' } } -ParameterFilter { $Script -like '*Invoke-ScriptAnalyzer*' }
        $failed = & $run
        (& $statusOf $failed 'Lint').Status | Should -Be 'Failed'
        (& $statusOf $failed 'Tests').Summary | Should -Not -BeLike '*from the run at*'
        (& $statusOf (& $run) 'Tests').Summary | Should -Not -BeLike '*from the run at*'
    }

    It 'Should test only what changed since the last pass with -Since LastPass' {
        Mock Get-MFChangedTest { [PSCustomObject]@{ ChangedFiles = @('source/public/Get-Thing.ps1'); AffectedFiles = @(); TestFiles = @('source/public/Get-Thing.Tests.ps1'); Untested = @() } }
        $null = & $run @{ Force = $true }
        $passed = (Get-MFPreFlightRecord -ModulePath $repo -ModuleForgeVersion '').Tree
        Set-Content -LiteralPath (Join-Path $repo 'source/public/Get-Thing.ps1') -Value 'function Get-Thing{ 2 }'
        $tests = & $statusOf (& $run @{ TestScope = 'Affected'; Since = 'LastPass' }) 'Tests'
        $tests.Summary | Should -BeLike '*changed since the last pass, at *'
        Should -Invoke Get-MFChangedTest -Times 1 -Exactly -ParameterFilter { $Since -eq $passed -and $To -and $To -ne $passed }
    }

    It 'Should refuse -Since without a narrower -TestScope' {
        { Invoke-MFPreFlight -ModulePath $repo -Since LastPass } | Should -Throw '*-Since needs -TestScope Affected or Changed*'
    }

    It 'Should leave nothing in the project' {
        $null = & $run @{ Force = $true }
        Test-Path -LiteralPath (Join-Path $repo 'build') | Should -BeFalse
        Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script -like '*Invoke-MFBuildPreRelease*-OutputFolder*' }
    }
}

Describe 'Invoke-MFPreFlight -Snapshot' {
    BeforeAll{
        $live = & $newProject 'snapshotLive'
        $copy = & $newProject 'snapshotCopy'
        #As New-MFPreFlightSnapshot returns one: the copy stands in for the worktree, so the checks can be seen to run there
        $snapshotOf = {
            param([string[]]$Refused = @())
            [PSCustomObject]@{
                Path = $copy; ProjectRoot = $live; WorktreePath = $copy; RepositoryRoot = $live
                Commit = 'abc1234def'; ShortCommit = 'abc1234'; Branch = 'feature'
                Copied = @('source/functions/Get-Thing.ps1', 'source/functions/Get-Thing.Tests.ps1'); Removed = @('source/functions/Get-Old.ps1'); Links = @('scripts'); Refused = $Refused
            }
        }
        Mock Get-MFGitVersionTag { [PSCustomObject]@{ Tag = 'v1.2.0-prev003'; Version = [semver]'1.2.0-prev003' } }
        Mock Get-MFGitCommit { }
        Mock Remove-MFPreFlightSnapshot { }
    }

    Context 'When the snapshot is made' {
        BeforeAll{
            Mock New-MFPreFlightSnapshot { & $snapshotOf }
            Mock Invoke-MFChildPowerShell $passingRun
            Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 9; Failed = 1; Result = 'Failed'; FailedContainers = 0; Coverage = 90; FailedTests = @("$copy/source/functions/Get-Thing.Tests.ps1:4 Get-Thing.Should work: Expected 1") } } -ParameterFilter { $Script -like '*Invoke-MFPester.ps1*' }
            $results = @(Invoke-MFPreFlight -ModulePath $live -Snapshot -Skip (& $skipAllBut 'Tests','Lint','Commits'))
        }
        It 'Should say first what it checked: the commit, the branch, and the uncommitted work' {
            $results.Step | Should -Be @('Snapshot','Commits','Tests','Lint')
            $results[0].Status | Should -Be 'Passed'
            $results[0].Summary | Should -Be 'Checking a snapshot of abc1234 on feature, with 2 uncommitted files copied and 1 removed. The project can be changed while the checks run'
            $results[0].Detail | Should -Be @('Copied: source/functions/Get-Thing.ps1', 'Copied: source/functions/Get-Thing.Tests.ps1', 'Removed: source/functions/Get-Old.ps1', 'Linked: scripts')
        }
        It 'Should run the checks in the snapshot, not the project' {
            Should -Invoke Invoke-MFChildPowerShell -Times 2 -Exactly -Scope Context -ParameterFilter { $WorkingDirectory -eq $copy }
            Should -Invoke Invoke-MFChildPowerShell -Times 0 -Exactly -Scope Context -ParameterFilter { $WorkingDirectory -eq $live }
        }
        It 'Should give paths in the results as the project''s, so they can be opened' {
            $tests = & $statusOf $results 'Tests'
            $tests.Detail | Should -Be @("$live/source/functions/Get-Thing.Tests.ps1:4 Get-Thing.Should work: Expected 1")
        }
        It 'Should remove the snapshot when the checks end' {
            Should -Invoke Remove-MFPreFlightSnapshot -Times 1 -Exactly -Scope Context -ParameterFilter { $Snapshot.WorktreePath -eq $copy }
        }
        It 'Should remove the snapshot even when -FailOnError stops it' {
            { Invoke-MFPreFlight -ModulePath $live -Snapshot -Skip (& $skipAllBut 'Tests') -FailOnError } | Should -Throw '*Tests*'
            Should -Invoke Remove-MFPreFlightSnapshot -Times 2 -Exactly -Scope Context
        }
    }

    It 'Should warn when a link points outside the repository, as checks that need it may skip' {
        Mock New-MFPreFlightSnapshot { & $snapshotOf -Refused @('scripts: points outside the repository, to C:\elsewhere, so it isn''t in the snapshot') }
        $snapshot = @(Invoke-MFPreFlight -ModulePath $live -Snapshot -Skip $allSteps)[0]
        $snapshot.Status | Should -Be 'Warning'
        $snapshot.Summary | Should -BeLike '*1 links point outside the repository*'
        $snapshot.Detail | Should -Contain 'Not linked: scripts: points outside the repository, to C:\elsewhere, so it isn''t in the snapshot'
    }

    Context 'When the snapshot can''t be made' {
        BeforeAll{
            Mock New-MFPreFlightSnapshot { throw "$ModulePath isn't in a git repository" }
            Mock Invoke-MFChildPowerShell $passingRun
        }
        It 'Should fail, say why, and check nothing, never the project itself instead' {
            $results = @(Invoke-MFPreFlight -ModulePath $live -Snapshot)
            $results.Step | Should -Be @('Snapshot')
            $results[0].Status | Should -Be 'Failed'
            $results[0].Summary | Should -BeLike "Snapshots aren't available for this project: *isn't in a git repository. Nothing was checked*"
            Should -Invoke Invoke-MFChildPowerShell -Times 0 -Exactly -Scope It
            Should -Invoke Remove-MFPreFlightSnapshot -Times 0 -Exactly -Scope It
        }
        It 'Should stop with -FailOnError' {
            { Invoke-MFPreFlight -ModulePath $live -Snapshot -FailOnError } | Should -Throw '*Snapshot*'
        }
    }

    It 'Should remove the snapshots of runs that ended with -RemoveSnapshots, and run no checks' {
        Mock Invoke-MFChildPowerShell $passingRun
        Mock Remove-MFPreFlightSnapshot { @(
            [PSCustomObject]@{ Path = 'C:\temp\ModuleForge\snapshots\a-1-x'; Process = 1; Status = 'Removed' }
            [PSCustomObject]@{ Path = 'C:\temp\ModuleForge\snapshots\a-2-y'; Process = 2; Status = 'Running' }
        ) } -ParameterFilter { $Stale }
        $results = @(Invoke-MFPreFlight -ModulePath $live -RemoveSnapshots)
        $results.Step | Should -Be @('Snapshot')
        $results[0].Status | Should -Be 'Passed'
        $results[0].Summary | Should -Be 'Removed 1 snapshot left by a run that ended, and left 1 whose run is still going'
        $results[0].Detail | Should -Be @('Removed: C:\temp\ModuleForge\snapshots\a-1-x', 'Running: C:\temp\ModuleForge\snapshots\a-2-y')
        Should -Invoke Invoke-MFChildPowerShell -Times 0 -Exactly -Scope It
    }
}

Describe 'Invoke-MFPreFlight -Snapshot with a real repository' {
    BeforeAll{
        . (join-path -path $projectRoot -childPath 'tests/fixtures/GitRepoFixture.ps1')
        #A branch with two commits since it left main, and a change not yet committed
        $repo = New-MFTestGitRepo -History @(
            @{ Message = 'feat: first'; Tag = 'v1.0.0' }
            @{ Message = 'feat: on the branch'; Branch = 'feature' }
            @{ Message = 'fix: also on the branch' }
        )
        @{ moduleName = 'TestModule' } | Export-Clixml (Join-Path $repo 'moduleForgeConfig.xml')
        $results = @(Invoke-MFPreFlight -ModulePath $repo -Snapshot -Skip (& $skipAllBut 'Commits'))
    }
    AfterAll{
        Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction Ignore
    }
    It 'Should compare with the branch the snapshot was made from, though the snapshot has none' {
        $results[0].Summary | Should -BeLike '* on feature, with 1 uncommitted files copied and 0 removed*'
        (& $statusOf $results 'Commits').Summary | Should -Be '2 commits since it left main, each with a prefix this project knows'
    }
    It 'Should leave no snapshot behind' {
        @(git -C $repo worktree list --porcelain | Where-Object { $_ -like 'worktree *' }).Count | Should -Be 1
    }
}
