[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightLintResult'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls, which the tests mock
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Invoke-MFChildPowerShell.ps1'
        'Get-MFCheckSetting.ps1'
        'Save-MFPreFlightDetail.ps1'
    )
    $dependencies.ForEach{ . $_ }
    Mock Get-MFCheckSetting { [PSCustomObject]@{ LintMustPass = $false } }
    Mock Save-MFPreFlightDetail { if($Finding){ 'C:/temp/ModuleForge/preflight/MyModule-1a2b3c4d/Lint.json' } }
    $context = @{
        Root = $TestDrive; ConfigFile = 'moduleForgeConfig.xml'; OnOutput = {}
        NewResult = { param($Step, $Status, $Summary, $Detail, $Suggestion) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail; Suggestion = $Suggestion } }
    }
    $lintFinding = { param($Path, $Line) [PSCustomObject]@{ Path = $Path; Line = $Line; RuleName = 'PSAvoidUsingWriteHost'; Severity = 'Warning'; Message = "Uses Write-Host`nand more" } }
    $findings = [PSCustomObject]@{ Files = 9; Errors = 0; Warnings = 2; Informations = 1; Top = @('PSAvoidUsingWriteHost: 2'); All = @((& $lintFinding 'source/a.ps1' 3)) }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFPreFlightLintResult' {
    It 'Should pass with no findings' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Files = 9; Errors = 0; Warnings = 0; Informations = 0; Top = @(); All = @() } }
        $result = Get-MFPreFlightLintResult -Context $context
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -Be '0 errors, 0 warnings, 0 information, in 9 files'
    }

    It 'Should report findings, as advisory, with where each is' {
        Mock Invoke-MFChildPowerShell { $findings }
        $result = Get-MFPreFlightLintResult -Context $context
        $result.Status | Should -Be 'Findings'
        $result.Detail | Should -Be @('PSAvoidUsingWriteHost: 2', 'source/a.ps1:3 PSAvoidUsingWriteHost (Warning): Uses Write-Host')
        Should -Invoke Save-MFPreFlightDetail -Times 1 -Exactly -ParameterFilter { !$Finding -and $Step -eq 'Lint' }
    }

    It 'Should list the first 50 findings, and save every finding to the file it names when there are more' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Files = 9; Errors = 0; Warnings = 52; Informations = 0; Top = @('PSAvoidUsingWriteHost: 52'); All = @(1..52 | ForEach-Object { & $lintFinding "source/f$_.ps1" $_ }) } }
        $result = Get-MFPreFlightLintResult -Context ($context + @{ ProjectRoot = 'C:/Projects/MyModule' })
        $result.Detail.Count | Should -Be 52
        $result.Detail[50] | Should -Be 'source/f50.ps1:50 PSAvoidUsingWriteHost (Warning): Uses Write-Host'
        $result.Detail[51] | Should -Be 'and 2 more, with every finding in C:/temp/ModuleForge/preflight/MyModule-1a2b3c4d/Lint.json'
        Should -Invoke Save-MFPreFlightDetail -Times 1 -Exactly -ParameterFilter { $ProjectRoot -eq 'C:/Projects/MyModule' -and @($Finding).Count -eq 52 }
    }

    It 'Should fail on findings when lintMustPass is on' {
        Mock Invoke-MFChildPowerShell { $findings }
        Mock Get-MFCheckSetting { [PSCustomObject]@{ LintMustPass = $true } }
        $result = Get-MFPreFlightLintResult -Context $context
        $result.Status | Should -Be 'Failed'
        $result.Summary | Should -BeLike '*. Fails the check, as lintMustPass is on'
    }

    It 'Should skip when PSScriptAnalyzer is not installed' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ NotAvailable = $true } }
        (Get-MFPreFlightLintResult -Context $context).Status | Should -Be 'Skipped'
    }

    It 'Should fail when the run itself fails' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'crashed' } }
        (Get-MFPreFlightLintResult -Context $context).Summary | Should -Be "Didn't run: crashed"
    }
}
