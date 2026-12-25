[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File, and the one it calls, which the tests mock
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    . (Join-Path $PSScriptRoot 'Get-MFSharedChange.ps1')
    $newContext = {
        param([string]$Scope = 'Affected', [scriptblock]$GetSince = { @{ Base = 'abc123' } })
        @{ Root = "$TestDrive"; ConfigFile = 'moduleForgeConfig.xml'; TestScope = $Scope; GetTestSince = $GetSince }
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command 'Expand-MFPreFlightScope').Source | Should -BeNullOrEmpty
    }
}

Describe 'Expand-MFPreFlightScope' {
    BeforeEach{
        Mock Get-MFSharedChange { 'scripts/Invoke-MFPester.ps1', 'moduleForgeConfig.xml' }
        $start = "$(Get-Location)"
    }

    It 'Should run everything, and list the shared files, when some changed' {
        $context = & $newContext
        Expand-MFPreFlightScope -Context $context
        $context.TestScope | Should -Be 'All'
        $context.WidenedBy | Should -Be @('scripts/Invoke-MFPester.ps1', 'moduleForgeConfig.xml')
        "$(Get-Location)" | Should -Be $start
    }

    It 'Should leave Affected alone when no shared file changed' {
        Mock Get-MFSharedChange { }
        $context = & $newContext
        Expand-MFPreFlightScope -Context $context
        $context.TestScope | Should -Be 'Affected'
        $context.WidenedBy | Should -BeNullOrEmpty
    }

    It 'Should leave <_> alone, as it was asked for' -ForEach 'All', 'Changed' {
        $context = & $newContext $_
        Expand-MFPreFlightScope -Context $context
        $context.TestScope | Should -Be $_
        $context.WidenedBy | Should -BeNullOrEmpty
    }

    It 'Should leave Affected alone, back where it started, when there is nothing to compare with' {
        $context = & $newContext 'Affected' { throw 'no history' }
        Expand-MFPreFlightScope -Context $context
        $context.TestScope | Should -Be 'Affected'
        "$(Get-Location)" | Should -Be $start
    }
}