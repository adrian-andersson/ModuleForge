[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightTestResult'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls, which the tests mock
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Invoke-MFChildPowerShell.ps1'
        'Get-MFCheckSetting.ps1'
        'Get-MFChangedTest.ps1'
    )
    $dependencies.ForEach{ . $_ }
    Mock Get-MFCheckSetting { [PSCustomObject]@{ PesterCoverageTestsMustPass = $true; CoverageTarget = 85; CoverageMustPass = $false; FileCoverageTarget = 75; FileCoverageMustPass = $false; NoFilesWithZeroCoverage = $false } }

    $withScript = Join-Path $TestDrive 'withScript'
    $null = New-Item -ItemType Directory -Path (Join-Path $withScript 'scripts') -Force
    Set-Content -LiteralPath (Join-Path $withScript 'scripts/Invoke-MFPester.ps1') -Value '#a stand-in'
    $newContext = {
        param($Root = $withScript, $Scope = 'All', [scriptblock]$GetSince = { @{ Base = 'abc123'; From = 'since it left main' } })
        @{
            Root = $Root; ConfigFile = 'moduleForgeConfig.xml'; TestScope = $Scope; WorkFolder = (Join-Path $TestDrive 'work'); GetTestSince = $GetSince
            Quote = { param([string]$Text) "'$($Text -replace "'", "''")'" }
            Progress = @{}; OnTestOutput = {}; FailedTestLines = '$failedTestLines = {}'
            NewResult = { param($Step, $Status, $Summary, $Detail, $Suggestion) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail; Suggestion = $Suggestion } }
        }
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFPreFlightTestResult' {
    It 'Should skip when the project has no scripts/Invoke-MFPester.ps1' {
        $result = Get-MFPreFlightTestResult -Context (& $newContext $TestDrive)
        $result.Status | Should -Be 'Skipped'
        $result.Summary | Should -Be 'scripts/Invoke-MFPester.ps1 is missing. Update-MFProjectTemplate adds it'
        $result.Suggestion | Should -Be 'Update-MFProjectTemplate'
    }

    Context 'The coverage report' {
        BeforeAll{
            $project = Join-Path $TestDrive 'coverage'
            $null = New-Item -ItemType Directory -Path (Join-Path $project 'scripts') -Force
            $pester = Join-Path $project 'scripts/Invoke-MFPester.ps1'
            $report = Join-Path $project 'coverage.xml'
            #An older script writes it in the project, whatever it's asked
            Mock Invoke-MFChildPowerShell { if($Script -notlike '*-CoveragePath*'){ Set-Content -LiteralPath $report -Value 'new' }; [PSCustomObject]@{ Passed = 3; Failed = 0; Result = 'Passed'; FailedContainers = 0; FailedTests = @() } }
        }
        BeforeEach{ Remove-Item -LiteralPath $report -ErrorAction Ignore }

        It 'Should go in the run''s own folder' {
            Set-Content -LiteralPath $pester -Value 'param([string]$CoveragePath)'
            $null = Get-MFPreFlightTestResult -Context (& $newContext $project)
            Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script.Contains("-CoveragePath '$(Join-Path $TestDrive 'work' 'coverage.xml')'") -and $Script -notlike '*CoverageFormat*' }
            Test-Path -LiteralPath $report | Should -BeFalse
        }

        It 'Should not be written with -SkipCodeCoverage, which runs every test and says coverage wasn''t measured' {
            Set-Content -LiteralPath $pester -Value 'param([string]$CoveragePath, [switch]$SkipCodeCoverage)'
            $context = & $newContext $project
            $context.SkipCodeCoverage = $true
            $result = Get-MFPreFlightTestResult -Context $context
            Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script -like '*-SkipCodeCoverage*' -and $Script -notlike '*-CoveragePath*' -and $Script -notlike '*-TestPath*' }
            $result.Status | Should -Be 'Passed'
            $result.Summary | Should -BeLike '*Coverage wasn''t measured, so run it without -SkipCodeCoverage before a pull request'
        }

        It 'Should never round coverage up to 100%: <Measured> is <Expected>' -ForEach @(
            @{ Measured = 99.7; Expected = 99 }
            @{ Measured = 100; Expected = 100 }
            @{ Measured = 84.6; Expected = 85 }
        ) {
            Set-Content -LiteralPath $pester -Value 'param([string]$CoveragePath)'
            $sent = @{}
            Mock Invoke-MFChildPowerShell { $sent.Script = $Script; [PSCustomObject]@{ Passed = 3; Failed = 0; Result = 'Passed'; FailedContainers = 0; FailedTests = @() } }
            $null = Get-MFPreFlightTestResult -Context (& $newContext $project)
            #The line the other process works it out with, on a run with this much coverage
            $line = [regex]::Match($sent.Script, '(?m)^\s+Coverage = (?<code>\$\(.*\))\s*$').Groups['code'].Value
            $r = [PSCustomObject]@{ CodeCoverage = [PSCustomObject]@{ CoveragePercent = $Measured } }
            & ([scriptblock]::Create($line)) | Should -Be $Expected
        }

        It 'Should be in the quickest format to write, where the script has a choice' {
            Set-Content -LiteralPath $pester -Value 'param([string]$CoveragePath, [string]$CoverageFormat)'
            $null = Get-MFPreFlightTestResult -Context (& $newContext $project)
            Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script.Contains("coverage.xml' -CoverageFormat Cobertura") }
        }

        It 'Should be removed after an older script has written it in the project, unless one was there before' {
            Set-Content -LiteralPath $pester -Value 'param([string]$Verbosity)'
            $null = Get-MFPreFlightTestResult -Context (& $newContext $project)
            Test-Path -LiteralPath $report | Should -BeFalse
            Set-Content -LiteralPath $report -Value 'theirs'
            $null = Get-MFPreFlightTestResult -Context (& $newContext $project)
            Test-Path -LiteralPath $report | Should -BeTrue
        }
    }

    Context 'A copy of the script from before it ran the tests for classes, enums and validators' {
        BeforeAll{
            $old = Join-Path $TestDrive 'oldScript'
            foreach($folder in 'scripts', 'source/classes', 'source/functions'){ $null = New-Item -ItemType Directory -Path (Join-Path $old $folder) -Force }
            #Its header names the folders too, as what coverage leaves out
            Set-Content -LiteralPath (Join-Path $old 'scripts/Invoke-MFPester.ps1') -Value '#Deliberately excluded: classes, enums, validationClasses'
            Set-Content -LiteralPath (Join-Path $old 'source/classes/Thing.Tests.ps1') -Value '#a test'
            $functionTest = Join-Path $old 'source/functions/Get-Thing.Tests.ps1'
            Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 3; Failed = 0; Result = 'Passed'; FailedContainers = 0; Coverage = 90; FailedTests = @() } }
            $said = 'scripts/Invoke-MFPester.ps1 is from an older ModuleForge, and doesn''t run the tests for classes, enums and validators, so 1 test file didn''t run. Update-MFProjectTemplate updates it'
        }

        BeforeEach{ Remove-Item -LiteralPath $functionTest -ErrorAction SilentlyContinue }

        It 'Should say so, rather than fail with nothing to show, when they''re the only tests' {
            $result = Get-MFPreFlightTestResult -Context (& $newContext $old)
            $result.Status | Should -Be 'Warning'
            $result.Summary | Should -Be $said
            $result.Detail | Should -Be 'Not run: source/classes/Thing.Tests.ps1'
            $result.Suggestion | Should -Be 'Update-MFProjectTemplate'
            Should -Invoke Invoke-MFChildPowerShell -Times 0 -Exactly
        }

        It 'Should not pass without saying so when there are others' {
            Set-Content -LiteralPath $functionTest -Value '#a test'
            $result = Get-MFPreFlightTestResult -Context (& $newContext $old)
            $result.Status | Should -Be 'Warning'
            $result.Summary | Should -Be "3 passed, 0 failed, coverage 90% against 85%. $said"
            $result.Detail | Should -Be 'Not run: source/classes/Thing.Tests.ps1'
        }

        It 'Should still fail when the others do' {
            Set-Content -LiteralPath $functionTest -Value '#a test'
            Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 2; Failed = 1; Result = 'Failed'; FailedContainers = 0; Coverage = $null; FailedTests = @('a.Tests.ps1:3 It works: Expected 1') } }
            (Get-MFPreFlightTestResult -Context (& $newContext $old)).Status | Should -Be 'Failed'
        }

        It 'Should say nothing with -TestScope Changed, as the script is then given the files by name' {
            Mock Get-MFChangedTest { [PSCustomObject]@{ ChangedFiles = @('source/classes/Thing.ps1'); TestFiles = @('source/classes/Thing.Tests.ps1'); AffectedFiles = @(); Untested = @() } }
            $result = Get-MFPreFlightTestResult -Context (& $newContext $old -Scope 'Changed')
            $result.Status | Should -Be 'Passed'
            $result.Suggestion | Should -BeNullOrEmpty
        }
    }

    It 'Should pass with the counts and coverage against its target' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 3; Failed = 0; Result = 'Passed'; FailedContainers = 0; Coverage = 90; FailedTests = @() } }
        $result = Get-MFPreFlightTestResult -Context (& $newContext)
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -Be '3 passed, 0 failed, coverage 90% against 85%'
    }

    It 'Should fail on a failed test, listing it, as pesterCoverageTestsMustPass is on' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 2; Failed = 1; Result = 'Failed'; FailedContainers = 0; Coverage = $null; FailedTests = @('a.Tests.ps1:3 It works: Expected 1') } }
        $result = Get-MFPreFlightTestResult -Context (& $newContext)
        $result.Status | Should -Be 'Failed'
        $result.Summary | Should -Be '2 passed, 1 failed. Fails the check: tests'
        $result.Detail | Should -Be 'a.Tests.ps1:3 It works: Expected 1'
    }

    It 'Should warn, not fail, on coverage below its target when that is advisory' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 3; Failed = 0; Result = 'Passed'; FailedContainers = 0; Coverage = 60; FailedTests = @() } }
        $result = Get-MFPreFlightTestResult -Context (& $newContext)
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -BeLike '*. Not failing the check: coverage below its target'
    }

    It 'Should fail when the run itself fails' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'Pester is not installed' } }
        $result = Get-MFPreFlightTestResult -Context (& $newContext)
        $result.Status | Should -Be 'Failed'
        $result.Summary | Should -Be "Didn't run: Pester is not installed"
    }

    It 'Should skip with -TestScope Changed when no test covers the files changed' {
        Mock Get-MFChangedTest { [PSCustomObject]@{ ChangedFiles = @('README.md'); TestFiles = @(); AffectedFiles = @(); Untested = @() } }
        $result = Get-MFPreFlightTestResult -Context (& $newContext -Scope 'Changed')
        $result.Status | Should -Be 'Skipped'
        $result.Summary | Should -Be 'No tests for the 1 files changed since it left main'
    }

    It 'Should run every test with -TestScope Changed when there is nothing to compare with' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 1; Failed = 0; Result = 'Passed'; FailedContainers = 0; Coverage = $null; FailedTests = @() } }
        $result = Get-MFPreFlightTestResult -Context (& $newContext -Scope 'Changed' -GetSince { throw 'no history' })
        $result.Summary | Should -Be '1 passed, 0 failed, every test, as there was nothing to compare the changes with'
    }
}

Describe 'Get-MFPreFlightTestResult in a new project' {
    BeforeAll{
        #A project as New-MFProject leaves it, with folders under source and nothing in them
        $newProject = {
            param([string]$Name)
            $root = Join-Path $TestDrive $Name
            $null = New-Item -ItemType Directory -Path (Join-Path $root 'scripts'), (Join-Path $root 'source/public') -Force
            Set-Content -LiteralPath (Join-Path $root 'scripts/Invoke-MFPester.ps1') -Value '#a stand-in'
            $root
        }
        #A function as New-MFFunction makes it, from its template
        $template = Get-Content -LiteralPath (Join-Path $sourcePath 'resource/newFunction/Function.ps1.txt') -Raw
        $asMade = { param([string]$Name) $template.Replace('{{Name}}', $Name).Replace('{{Author}}', 'Your Name') }
        $zeroRun = {
            param([string[]]$Zero)
            [PSCustomObject]@{ Passed = 2; Failed = 0; Result = 'Passed'; FailedContainers = 0; Coverage = 0; FailedTests = @()
                FileCoverage = @{ Average = 0; BelowTarget = $Zero.Count; ZeroCoverage = $Zero; NothingToMeasure = @(); LeastCovered = @(); Below = @($Zero | ForEach-Object { "$_ 0%" }) } }
        }
    }

    It 'Should skip, and run nothing, when the project has no tests yet' {
        Mock Invoke-MFChildPowerShell { throw 'should not run' }
        $result = Get-MFPreFlightTestResult -Context (& $newContext (& $newProject 'noTests'))
        $result.Status | Should -Be 'Skipped'
        $result.Summary | Should -Be 'No tests yet. New-MFFunction -Name Get-Thing adds a first function, with its test'
        Should -Invoke Invoke-MFChildPowerShell -Times 0 -Exactly -Scope It
    }

    It 'Should run the tests once there''s one, in source or in tests' -ForEach @('source/public', 'tests') {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 1; Failed = 0; Result = 'Passed'; FailedContainers = 0; Coverage = 90; FailedTests = @() } }
        $root = & $newProject "oneTest-$($_ -replace '/')"
        $null = New-Item -ItemType Directory -Path (Join-Path $root $_) -Force
        Set-Content -LiteralPath (Join-Path $root "$_/Get-Thing.Tests.ps1") -Value '#a test'
        (Get-MFPreFlightTestResult -Context (& $newContext $root)).Status | Should -Be 'Passed'
    }

    It 'Should name a file at 0% that''s still as New-MFFunction made it, and say what to do' {
        $root = & $newProject 'firstFunction'
        Set-Content -LiteralPath (Join-Path $root 'source/public/Get-Thing.ps1') -Value (& $asMade 'Get-Thing')
        Set-Content -LiteralPath (Join-Path $root 'source/public/Get-Thing.Tests.ps1') -Value '#a test'
        Mock Invoke-MFChildPowerShell { & $zeroRun 'source/public/Get-Thing.ps1' }
        $result = Get-MFPreFlightTestResult -Context (& $newContext $root)
        $result.Status | Should -Be 'Warning' -Because 'coverage is advisory in these settings, and the note changes no status'
        $result.Summary | Should -BeLike "2 passed, 0 failed, coverage 0% against 85%*. Still as New-MFFunction made: source/public/Get-Thing.ps1. The test for each loads the function and doesn't call it, so nothing in it runs. Write the function, then tests for what it returns"
        $result.Detail | Should -Contain 'Still as New-MFFunction made it, and not called by its test: source/public/Get-Thing.ps1'
    }

    It 'Should leave out a file at 0% that has been written, as its help is no longer the template''s' {
        $root = & $newProject 'written'
        Set-Content -LiteralPath (Join-Path $root 'source/public/Get-Thing.ps1') -Value ((& $asMade 'Get-Thing').Replace('One line on what Get-Thing does.', 'Gets a thing.'))
        Set-Content -LiteralPath (Join-Path $root 'source/public/Get-Other.ps1') -Value (& $asMade 'Get-Other')
        Set-Content -LiteralPath (Join-Path $root 'source/public/Get-Thing.Tests.ps1') -Value '#a test'
        Mock Invoke-MFChildPowerShell { & $zeroRun 'source/public/Get-Thing.ps1', 'source/public/Get-Other.ps1' }
        $result = Get-MFPreFlightTestResult -Context (& $newContext $root)
        $result.Summary | Should -BeLike '*. Still as New-MFFunction made: source/public/Get-Other.ps1. The test for each*'
        @($result.Detail | Where-Object { $_ -like 'Still as*' }) | Should -Be 'Still as New-MFFunction made it, and not called by its test: source/public/Get-Other.ps1'
    }
}
