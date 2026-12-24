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
        'Save-MFPreFlightDetail.ps1'
    )
    $dependencies.ForEach{ . $_ }
    Mock Get-MFCheckSetting { [PSCustomObject]@{ ProjectRulesMustPass = @() } }
    Mock Save-MFPreFlightDetail { if($Finding){ 'C:/temp/ModuleForge/preflight/withScript-1a2b3c4d/ProjectRules.json' } }

    $withScript = Join-Path $TestDrive 'withScript'
    $null = New-Item -ItemType Directory -Path (Join-Path $withScript 'scripts') -Force
    Set-Content -LiteralPath (Join-Path $withScript 'scripts/Invoke-MFProjectRules.ps1') -Value '#a stand-in'
    $newContext = {
        param($Root = $withScript, $Scope = 'All')
        @{
            Root = $Root; ConfigFile = 'moduleForgeConfig.xml'; TestScope = $Scope; OnOutput = {}
            GetTestSince = { @{ Base = 'abc123'; From = 'since it left main' } }
            Quote = { param([string]$Text) "'$($Text -replace "'", "''")'" }
            NewResult = { param($Step, $Status, $Summary, $Detail, $Suggestion) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail; Suggestion = $Suggestion } }
        }
    }
    $sets = [PSCustomObject]@{ HasRuleSets = $true; Scoped = $false; Files = 0; RuleSets = @(
        [PSCustomObject]@{ Name = 'Pitfalls'; Status = 'Clean'; Findings = 0; All = @() }
        [PSCustomObject]@{ Name = 'Verbosity'; Status = 'Findings'; Findings = 2; All = @(
            [PSCustomObject]@{ Path = 'source/a.ps1'; Line = 1; RuleName = 'Measure-MFVerbosityFunction'; Severity = 'Information'; Message = "quiet`nand more" }
            [PSCustomObject]@{ Path = 'source/b.ps1'; Line = $null; RuleName = 'Measure-MFVerbosityFunction'; Severity = 'Information'; Message = 'quiet' }
        ) }
    ) }
    #A rule set with 25 findings, more than the Detail lists
    $manyFindings = [PSCustomObject]@{ HasRuleSets = $true; Scoped = $false; Files = 0; RuleSets = @(
        [PSCustomObject]@{ Name = 'Verbosity'; Status = 'Findings'; Findings = 25; All = @(1..25 | ForEach-Object { [PSCustomObject]@{ Path = "source/f$_.ps1"; Line = $_; RuleName = 'Measure-MFVerbosityFunction'; Severity = 'Information'; Message = 'quiet' } }) }
        [PSCustomObject]@{ Name = 'Pitfalls'; Status = 'Findings'; Findings = 1; All = @([PSCustomObject]@{ Path = 'source/p.ps1'; Line = 2; RuleName = 'Measure-MFPitfall'; Severity = 'Warning'; Message = 'trap' }) }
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

    It 'Should list where each finding is, by its first line, and save nothing when every finding is listed' {
        Mock Invoke-MFChildPowerShell { $sets }
        $result = Get-MFPreFlightProjectRuleResult -Context (& $newContext)
        $result.Detail.Where({ $_.Name -eq 'Verbosity' })[0].Where | Should -Be @('source/a.ps1:1 Measure-MFVerbosityFunction: quiet', 'source/b.ps1 Measure-MFVerbosityFunction: quiet')
        $result.Detail[0].PSObject.Properties.Name | Should -Not -Contain 'All'
        Should -Invoke Save-MFPreFlightDetail -Times 1 -Exactly -ParameterFilter { !$Finding -and $Step -eq 'ProjectRules' }
    }

    It 'Should list a rule set''s first 20 findings, and save every set''s findings to the file it names when there are more' {
        Mock Invoke-MFChildPowerShell { $manyFindings }
        $context = (& $newContext) + @{ ProjectRoot = 'C:/Projects/MyModule' }
        $result = Get-MFPreFlightProjectRuleResult -Context $context
        $where = $result.Detail.Where({ $_.Name -eq 'Verbosity' })[0].Where
        $where.Count | Should -Be 21
        $where[20] | Should -Be 'and 5 more, with every finding in C:/temp/ModuleForge/preflight/withScript-1a2b3c4d/ProjectRules.json'
        $result.Detail.Where({ $_.Name -eq 'Pitfalls' })[0].Where | Should -Be 'source/p.ps1:2 Measure-MFPitfall: trap'
        Should -Invoke Save-MFPreFlightDetail -Times 1 -Exactly -ParameterFilter { $ProjectRoot -eq 'C:/Projects/MyModule' -and @($Finding).Count -eq 26 -and $Finding[25].RuleSet -eq 'Pitfalls' -and $Finding[25].Message -eq 'trap' }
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

    It 'Should say what SecretsScan covers whenever it ran, even when it''s clean' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ HasRuleSets = $true; Scoped = $false; Files = 0; RuleSets = @(
            [PSCustomObject]@{ Name = 'Pitfalls'; Status = 'Clean'; Findings = 0; All = @() }
            [PSCustomObject]@{ Name = 'SecretsScan'; Status = 'Clean'; Findings = 0; All = @() }
        ) } }
        $result = Get-MFPreFlightProjectRuleResult -Context (& $newContext)
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -Be "Pitfalls Clean, SecretsScan Clean. SecretsScan only covers the module's PowerShell code: use a second secret scanner for the whole repository"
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
