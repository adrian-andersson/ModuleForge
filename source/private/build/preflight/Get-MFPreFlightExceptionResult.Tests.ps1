[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightExceptionResult'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls, which the tests mock
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Invoke-MFChildPowerShell.ps1'
        'Get-MFIgnoredOutput.ps1'
        'Get-MFProjectTemplate.ps1'
    )
    $dependencies.ForEach{ . $_ }

    $withScript = Join-Path $TestDrive 'withScript'
    $null = New-Item -ItemType Directory -Path (Join-Path $withScript 'scripts') -Force
    Set-Content -LiteralPath (Join-Path $withScript 'scripts/Get-MFRuleException.ps1') -Value '#a stand-in'
    $newContext = {
        param($Root = $withScript, [scriptblock]$GetSince = { @{ Base = 'abc123'; From = 'since it left main' } })
        @{
            Root = $Root; ConfigFile = 'moduleForgeConfig.xml'; OnOutput = {}; GetSince = $GetSince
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

Describe 'Get-MFPreFlightExceptionResult' {
    It 'Should skip when the project has no scripts/Get-MFRuleException.ps1' {
        (Get-MFPreFlightExceptionResult -Context (& $newContext $TestDrive)).Summary | Should -Be 'scripts/Get-MFRuleException.ps1 is missing. Update-MFProjectTemplate adds it'
    }

    It 'Should skip when there is nothing to compare with' {
        $result = Get-MFPreFlightExceptionResult -Context (& $newContext -GetSince { @{ Base = $null } })
        $result.Status | Should -Be 'Skipped'
        $result.Summary | Should -BeLike 'Nothing to compare with*'
    }

    It 'Should list each exception as a decision to check, never a failure' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Exceptions = @(
            [PSCustomObject]@{ Kind = 'Suppression'; Where = 'source/a.ps1:4'; Name = 'PSAvoidUsingWriteHost'; Detail = 'Justification: a console tool' }
            [PSCustomObject]@{ Kind = 'Skip'; Where = 'source/a.Tests.ps1:9'; Name = 'It works'; Detail = '-Skip' }
            [PSCustomObject]@{ Kind = 'Skip'; Where = 'source/b.Tests.ps1:2'; Name = 'It also works'; Detail = '-Skip' }
        ) } }
        $result = Get-MFPreFlightExceptionResult -Context (& $newContext)
        $result.Status | Should -Be 'Findings'
        $result.Summary | Should -Be '1 suppression, 2 skipped tests since it left main, each a decision to check'
        $result.Detail[0] | Should -Be 'source/a.ps1:4 Suppression: PSAvoidUsingWriteHost: Justification: a console tool'
    }

    It 'Should list a workflow someone edited, but not one an update brought to a ModuleForge version' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Exceptions = @(
            [PSCustomObject]@{ Kind = 'Template'; Where = '.github/workflows/pesterTest.yml'; Name = 'pesterTest.yml'; Detail = 'Changed, 1 line added and 1 removed' }
            [PSCustomObject]@{ Kind = 'Template'; Where = 'scripts/Invoke-MFPester.ps1'; Name = 'Invoke-MFPester.ps1'; Detail = 'Changed' }
            [PSCustomObject]@{ Kind = 'Template'; Where = 'scripts/Invoke-MFBuildTest.ps1'; Name = 'Invoke-MFBuildTest.ps1'; Detail = 'Removed' }
        ) } }
        Mock Get-MFProjectTemplate {
            [PSCustomObject]@{ Path = '.github/workflows/pesterTest.yml'; Status = 'Customised' }
            [PSCustomObject]@{ Path = 'scripts/Invoke-MFPester.ps1'; Status = 'Current' }
            [PSCustomObject]@{ Path = 'scripts/Invoke-MFBuildTest.ps1'; Status = 'Missing' }
        }
        $result = Get-MFPreFlightExceptionResult -Context (& $newContext)
        $result.Summary | Should -Be '2 ModuleForge workflows or scripts edited since it left main, each a decision to check'
        $result.Detail | Should -Not -Match 'Invoke-MFPester'
    }

    It 'Should pass when an update is all that changed the workflows' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Exceptions = @([PSCustomObject]@{ Kind = 'Template'; Where = 'scripts/Invoke-MFPester.ps1'; Name = 'Invoke-MFPester.ps1'; Detail = 'Changed' }) } }
        Mock Get-MFProjectTemplate { [PSCustomObject]@{ Path = 'scripts/Invoke-MFPester.ps1'; Status = 'Current' } }
        (Get-MFPreFlightExceptionResult -Context (& $newContext)).Status | Should -Be 'Passed'
    }

    It 'Should list a feed given a token apart from the checks loosened' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Exceptions = @([PSCustomObject]@{ Kind = 'Feed'; Where = 'BuildRepositories.psd1'; Name = 'Team'; Detail = 'Sends MF_FEED_TOKEN_1 to https://a.example.org' }) } }
        (Get-MFPreFlightExceptionResult -Context (& $newContext)).Summary | Should -Be '1 feed given a token or a new address since it left main, each a decision to check'
    }

    It 'Should pass when nothing was added' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Exceptions = @() } }
        (Get-MFPreFlightExceptionResult -Context (& $newContext)).Summary | Should -Be 'No new suppressions, skipped tests or loosened checks since it left main'
    }

    It 'Should fail when the run itself fails' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'crashed' } }
        (Get-MFPreFlightExceptionResult -Context (& $newContext)).Status | Should -Be 'Failed'
    }
}
