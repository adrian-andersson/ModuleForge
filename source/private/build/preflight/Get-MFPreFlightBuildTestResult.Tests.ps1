[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightBuildTestResult'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls, which the tests mock
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Invoke-MFChildPowerShell.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #A project with a buildTest folder, and one with the project's own scripts/Invoke-MFBuildTest.ps1 as well
    $withTests = Join-Path $TestDrive 'withTests'
    $null = New-Item -ItemType Directory -Path (Join-Path $withTests 'buildTest') -Force
    $withScript = Join-Path $TestDrive 'withScript'
    $null = New-Item -ItemType Directory -Path (Join-Path $withScript 'buildTest'), (Join-Path $withScript 'scripts') -Force
    Set-Content -LiteralPath (Join-Path $withScript 'scripts/Invoke-MFBuildTest.ps1') -Value '#a stand-in'
    $newContext = {
        param($Root = $withTests, $Built = '0.0.0-zprev001')
        @{
            Root = $Root; WorkFolder = (Join-Path $TestDrive 'work'); Built = $Built; OnOutput = {}; FailedTestLines = '$failedTestLines = {}'
            Quote = { param([string]$Text) "'$($Text -replace "'", "''")'" }
            NewResult = { param($Step, $Status, $Summary, $Detail, $Suggestion) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail; Suggestion = $Suggestion } }
        }
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFPreFlightBuildTestResult' {
    It 'Should skip when the project has no buildTest folder' {
        (Get-MFPreFlightBuildTestResult -Context (& $newContext $TestDrive)).Summary | Should -Be 'The project has no buildTest folder'
    }

    It 'Should skip when nothing was built to test' {
        (Get-MFPreFlightBuildTestResult -Context (& $newContext -Built $null)).Summary | Should -Be 'Needs the Build check, to test what it built'
    }

    It 'Should run the build tests itself when the project has no scripts/Invoke-MFBuildTest.ps1' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 5; Failed = 0; Result = 'Passed'; FailedContainers = 0; FailedTests = @() } }
        $result = Get-MFPreFlightBuildTestResult -Context (& $newContext)
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -Be '5 passed, 0 failed, against 0.0.0-zprev001'
    }

    It 'Should fail on a test file that failed outside a test' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 5; Failed = 0; Result = 'Passed'; FailedContainers = 1; FailedTests = @('Test file that didn''t run: a.Tests.ps1') } }
        (Get-MFPreFlightBuildTestResult -Context (& $newContext)).Status | Should -Be 'Failed'
    }

    It 'Should give the project''s own script''s note, when it has one' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 0; Failed = 0; Result = 'Skipped'; FailedContainers = 0; FailedTests = @(); Note = 'No build tests to run' } }
        $result = Get-MFPreFlightBuildTestResult -Context (& $newContext $withScript)
        $result.Status | Should -Be 'Skipped'
        $result.Summary | Should -Be 'No build tests to run'
    }

    It 'Should fail when the project''s own script reports a failure' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Passed = 4; Failed = 1; Result = 'Failed'; FailedContainers = 0; FailedTests = @('a.Tests.ps1:1 It imports'); Note = '' } }
        $result = Get-MFPreFlightBuildTestResult -Context (& $newContext $withScript)
        $result.Status | Should -Be 'Failed'
        $result.Summary | Should -Be '4 passed, 1 failed, against 0.0.0-zprev001'
    }

    It 'Should fail when the run itself fails' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'crashed' } }
        (Get-MFPreFlightBuildTestResult -Context (& $newContext)).Summary | Should -Be "Didn't run: crashed"
    }
}
