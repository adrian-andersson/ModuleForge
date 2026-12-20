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
            Root = $Root; ConfigFile = 'moduleForgeConfig.xml'; TestScope = $Scope; GetSince = $GetSince
            Quote = { param([string]$Text) "'$($Text -replace "'", "''")'" }
            Progress = @{}; OnTestOutput = {}; FailedTestLines = '$failedTestLines = {}'
            NewResult = { param($Step, $Status, $Summary, $Detail) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail } }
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
