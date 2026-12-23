[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFEditDistance'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFEditDistance' {
    It 'Should count <Expected> from <First> to <Second>' -ForEach @(
        @{ First = 'Get'; Second = 'Get'; Expected = 0 }
        @{ First = 'Gett'; Second = 'Get'; Expected = 1 }
        @{ First = 'Ge'; Second = 'Get'; Expected = 1 }
        @{ First = 'Got'; Second = 'Get'; Expected = 1 }
        @{ First = 'Fetch'; Second = 'Get'; Expected = 3 }
        @{ First = 'kitten'; Second = 'sitting'; Expected = 3 }
    ) {
        Get-MFEditDistance -First $First -Second $Second | Should -Be $Expected
    }
    It 'Should count the same in either direction' {
        Get-MFEditDistance -First 'Remove' -Second 'Delete' | Should -Be (Get-MFEditDistance -First 'Delete' -Second 'Remove')
    }
    It 'Should not count a difference in case' {
        Get-MFEditDistance -First 'GET' -Second 'get' | Should -Be 0
    }
    It 'Should count every letter of a word against an empty one' {
        Get-MFEditDistance -First '' -Second 'Get' | Should -Be 3
        Get-MFEditDistance -First 'Get' -Second '' | Should -Be 3
    }
}
