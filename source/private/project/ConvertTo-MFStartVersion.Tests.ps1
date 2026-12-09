[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'ConvertTo-MFStartVersion'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function from its file, not from an installed module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'ConvertTo-MFStartVersion' {
    It 'Should read a major version as that major, kept as a number' {
        $result = ConvertTo-MFStartVersion -StartVersion 2
        $result.Version | Should -Be '2.0.0'
        $result.Stored | Should -Be 2
        $result.Stored | Should -BeOfType [int]
    }
    It 'Should read 0 as 0.0.0' {
        (ConvertTo-MFStartVersion -StartVersion 0).Version | Should -Be '0.0.0'
    }
    It 'Should read a full version, kept as text' {
        $result = ConvertTo-MFStartVersion -StartVersion '2.3.0'
        $result.Version | Should -Be '2.3.0'
        $result.Stored | Should -Be '2.3.0'
        $result.Stored | Should -BeOfType [string]
    }
    It 'Should keep a full version of a major, such as 2.0.0, as a number, for the earlier workflows' {
        $result = ConvertTo-MFStartVersion -StartVersion '2.0.0'
        $result.Version | Should -Be '2.0.0'
        $result.Stored | Should -Be 2
        $result.Stored | Should -BeOfType [int]
    }
    It 'Should read a major version given as text, as a config could hold' {
        (ConvertTo-MFStartVersion -StartVersion '3').Version | Should -Be '3.0.0'
    }
    It 'Should read nothing as 1, for a config from before the setting' {
        (ConvertTo-MFStartVersion -StartVersion $null).Version | Should -Be '1.0.0'
        (ConvertTo-MFStartVersion).Version | Should -Be '1.0.0'
    }
    It 'Should refuse <Value>, which is not a major or a full version' -ForEach @(
        @{ Value = '-1' }
        @{ Value = '1.5' }
        @{ Value = '1.2.3.4' }
        @{ Value = '01.2.0' }
        @{ Value = '2.3.0-prev001' }
        @{ Value = 'v2.3.0' }
    ) {
        { ConvertTo-MFStartVersion -StartVersion $Value } | Should -Throw '*major version*full version*'
    }
}
