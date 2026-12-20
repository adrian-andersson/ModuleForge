[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightProjectRuleResult'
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
    Mock Get-MFCheckSetting { [PSCustomObject]@{ ProjectRulesMustPass = @() } }

    $withScript = Join-Path $TestDrive 'withScript'
    $null = New-Item -ItemType Directory -Path (Join-Path $withScript 'scripts') -Force
    Set-Content -LiteralPath (Join-Path $withScript 'scripts/Invoke-MFProjectRules.ps1') -Value '#a stand-in'
    $newContext = {
        param($Root = $withScript, $Scope = 'All')
        @{
            Root = $Root; ConfigFile = 'moduleForgeConfig.xml'; TestScope = $Scope; OnOutput = {}
            GetSince = { @{ Base = 'abc123'; From = 'since it left main' } }
            Quote = { param([string]$Text) "'$($Text -replace "'", "''")'" }
            NewResult = { param($Step, $Status, $Summary, $Detail) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail } }
        }
    }
    $sets = [PSCustomObject]@{ HasRuleSets = $true; Scoped = $false; Files = 0; RuleSets = @(
        [PSCustomObject]@{ Name = 'Pitfalls'; Status = 'Clean'; Findings = 0; Where = @() }
        [PSCustomObject]@{ Name = 'Verbosity'; Status = 'Findings'; Findings = 2; Where = @('source/a.ps1:1 Measure-MFVerbosityFunction: quiet') }
    ) }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFPreFlightProjectRuleResult' {
    It 'Should skip when the project has no scripts/Invoke-MFProjectRules.ps1' {
        (Get-MFPreFlightProjectRuleResult -Context (& $newContext $TestDrive)).Summary | Should -Be 'scripts/Invoke-MFProjectRules.ps1 is missing. Update-MFProjectTemplate adds it'
    }

    It 'Should report each rule set, with findings as advisory' {
        Mock Invoke-MFChildPowerShell { $sets }
        $result = Get-MFPreFlightProjectRuleResult -Context (& $newContext)
        $result.Status | Should -Be 'Findings'
        $result.Summary | Should -Be 'Pitfalls Clean, Verbosity 2'
    }

    It 'Should fail when projectRulesMustPass names a set with findings' {
        Mock Invoke-MFChildPowerShell { $sets }
        Mock Get-MFCheckSetting { [PSCustomObject]@{ ProjectRulesMustPass = @('Verbosity') } }
        $result = Get-MFPreFlightProjectRuleResult -Context (& $newContext)
        $result.Status | Should -Be 'Failed'
        $result.Summary | Should -Be 'Pitfalls Clean, Verbosity 2. Fails the check, as projectRulesMustPass names Verbosity'
    }

    It 'Should fail when projectRulesMustPass names a set that did not run' {
        Mock Invoke-MFChildPowerShell { $sets }
        Mock Get-MFCheckSetting { [PSCustomObject]@{ ProjectRulesMustPass = @('SecretsScan') } }
        (Get-MFPreFlightProjectRuleResult -Context (& $newContext)).Summary | Should -BeLike "*. Fails the check, as projectRulesMustPass names SecretsScan, which didn't run"
    }

    It 'Should skip when the project has no rule sets' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ HasRuleSets = $false } }
        (Get-MFPreFlightProjectRuleResult -Context (& $newContext)).Summary | Should -Be 'The project has no Project Rules. Add-MFProjectRules adds them'
    }

    It 'Should skip with -TestScope Changed when no file the rules check changed' {
        Mock Get-MFChangedTest { [PSCustomObject]@{ ChangedFiles = @() } }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ HasRuleSets = $true; Scoped = $true; Files = 0; RuleSets = @() } }
        $result = Get-MFPreFlightProjectRuleResult -Context (& $newContext -Scope 'Changed')
        $result.Status | Should -Be 'Skipped'
        $result.Summary | Should -Be 'No files the rules check changed since it left main'
    }
}
