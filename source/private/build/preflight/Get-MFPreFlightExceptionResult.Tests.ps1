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
    )
    $dependencies.ForEach{ . $_ }

    $withScript = Join-Path $TestDrive 'withScript'
    $null = New-Item -ItemType Directory -Path (Join-Path $withScript 'scripts') -Force
    Set-Content -LiteralPath (Join-Path $withScript 'scripts/Get-MFRuleException.ps1') -Value '#a stand-in'
    $newContext = {
        param($Root = $withScript, [scriptblock]$GetSince = { @{ Base = 'abc123'; From = 'since it left main' } })
        @{
            Root = $Root; OnOutput = {}; GetSince = $GetSince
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

    It 'Should pass when nothing was added' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Exceptions = @() } }
        (Get-MFPreFlightExceptionResult -Context (& $newContext)).Summary | Should -Be 'No new suppressions, skipped tests or loosened checks since it left main'
    }

    It 'Should fail when the run itself fails' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'crashed' } }
        (Get-MFPreFlightExceptionResult -Context (& $newContext)).Status | Should -Be 'Failed'
    }
}
