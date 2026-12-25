BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    #What a piece of code sets
    $read = {
        param([string]$Code)
        $tokens = $errors = $null
        [Management.Automation.Language.Parser]::ParseInput($Code, [ref]$tokens, [ref]$errors) | Get-MFAssignedVariable
    }
}

Describe 'Get-MFAssignedVariable' {
    It 'Should find one variable, one with a type, and several set at once' {
        $found = & $read '$a = 1; [int]$b = 2; [int]$c, $d = 3, 4'
        $found.Name | Should -Be @('a', 'b', 'c', 'd')
        $found.Inner | Should -Not -Contain $true
        $found[0].From | Should -Be 6 -Because 'it has its value once the assignment ends'
    }
    It 'Should mark a loop''s variable and a parameter as inner' {
        $found = & $read 'foreach($item in $list){ $item }; & { param($x) $x } 1'
        $found.Name | Should -Be @('item', 'x')
        $found.Inner | Should -Be @($true, $true)
    }
    It 'Should say a variable added to is read first' {
        $found = & $read '$total += 1'
        $found.Name | Should -Be 'total'
        $found.From | Should -Be ([int]::MaxValue)
        $found.Node | Should -BeNullOrEmpty
    }
    It 'Should leave out changes to what a variable holds' {
        & $read '$a.b = 1; $a[''c''] = 2; $a.Add(3)' | Should -BeNullOrEmpty
    }
}