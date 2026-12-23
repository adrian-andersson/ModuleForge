BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command 'ConvertTo-MFPrefixedName').Source | Should -BeNullOrEmpty
    }
}

Describe 'ConvertTo-MFPrefixedName' {
    It 'Should make <Name> with the prefix <Prefix> into <Expected>' -ForEach @(
        @{ Name = 'Get-Thing'; Prefix = 'ABC'; Expected = 'Get-ABCThing' }
        @{ Name = 'get-thing'; Prefix = 'ABC'; Expected = 'get-ABCthing' }
        @{ Name = 'Get-Thing'; Prefix = 'Jnl'; Expected = 'Get-JnlThing' }
        @{ Name = 'Get-Address'; Prefix = 'AD'; Expected = 'Get-ADAddress' }
        @{ Name = 'Get-Module'; Prefix = 'Mod'; Expected = 'Get-ModModule' }
        @{ Name = 'Get-A'; Prefix = 'ABC'; Expected = 'Get-ABCA' }
    ) {
        ConvertTo-MFPrefixedName -Name $Name -Prefix $Prefix | Should -BeExactly $Expected
    }

    It 'Should leave <Name> as it is with the prefix <Prefix>, as it has it' -ForEach @(
        @{ Name = 'Get-ABCThing'; Prefix = 'ABC' }
        @{ Name = 'Get-ABCthing'; Prefix = 'ABC' }
        @{ Name = 'Get-abcThing'; Prefix = 'ABC' }
        @{ Name = 'Get-ABC'; Prefix = 'ABC' }
        @{ Name = 'Get-JnlEntry'; Prefix = 'Jnl' }
        @{ Name = 'Get-ABC2Thing'; Prefix = 'ABC' }
    ) {
        ConvertTo-MFPrefixedName -Name $Name -Prefix $Prefix | Should -BeExactly $Name
    }

    It 'Should leave a name as it is when there is no prefix, or it is not Verb-Noun' {
        ConvertTo-MFPrefixedName -Name 'Get-Thing' -Prefix '' | Should -BeExactly 'Get-Thing'
        ConvertTo-MFPrefixedName -Name 'Widget' -Prefix 'ABC' | Should -BeExactly 'Widget'
    }
}