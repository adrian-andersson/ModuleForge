[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Test-MFVersionInRange'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Test-MFVersionInRange' {
    It 'Should say <Version> in <Range> is <Expected>' -ForEach @(
        @{ Version = '1.5.0'; Range = '[1.3.1, 2.0.0)'; Expected = $true }
        @{ Version = '1.3.1'; Range = '[1.3.1, 2.0.0)'; Expected = $true }
        @{ Version = '2.0.0'; Range = '[1.3.1, 2.0.0)'; Expected = $false }
        @{ Version = '1.3.0'; Range = '[1.3.1, 2.0.0)'; Expected = $false }
        @{ Version = '1.5.0-prev010'; Range = '[1.3.1, 2.0.0)'; Expected = $true }
        @{ Version = '1.4.0-prev003'; Range = '[1.4.0, 2.0.0)'; Expected = $false }
        @{ Version = '9.0.0'; Range = '[1.2.3, ]'; Expected = $true }
        @{ Version = '1.2.3'; Range = '(1.2.3, ]'; Expected = $false }
        @{ Version = '2.0.0'; Range = '[1.0.0, 2.0.0]'; Expected = $true }
        @{ Version = '1.2.3'; Range = '1.2.3'; Expected = $true }
        @{ Version = '1.2.4'; Range = '1.2.3'; Expected = $false }
        @{ Version = '1.2.3'; Range = '[1.2.3]'; Expected = $true }
        @{ Version = '1.2.4'; Range = '[ 1.2.3 ]'; Expected = $false }
        @{ Version = '1.5.0-prev011'; Range = '1.5.0-prev011'; Expected = $true }
        @{ Version = '1.5.0-prev011'; Range = '[1.5.0-prev005, 2.0.0)'; Expected = $true }
        @{ Version = '1.5.0'; Range = '  [1.3.1,2.0.0)  '; Expected = $true }
    ) {
        Test-MFVersionInRange -Version $Version -Range $Range | Should -Be $Expected
    }

    It 'Should give nothing for a range it can''t read, <_>' -ForEach @('latest', '[1.0.0', '1.0.0, 2.0.0', '[one, two)') {
        Test-MFVersionInRange -Version '1.5.0' -Range $_ | Should -BeNullOrEmpty
    }
}
