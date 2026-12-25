BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Select-MFSourceFunction' {
    It 'Should find a function whatever its case' {
        (Select-MFSourceFunction -Name get-b -Function @([PSCustomObject]@{ Name = 'Get-A' }, [PSCustomObject]@{ Name = 'Get-B' })).Name | Should -Be 'Get-B'
    }
    It 'Should write an error that says why it might not be there, and stop only when asked' {
        $found = Select-MFSourceFunction -Name Get-Gone -Function @() -ErrorAction SilentlyContinue -ErrorVariable problem
        $found | Should -BeNullOrEmpty
        "$($problem[0])" | Should -BeLike 'There''s no function named Get-Gone*.skip.ps1*'
        { Select-MFSourceFunction -Name Get-Gone -Function @() -ErrorAction Stop } | Should -Throw -ExpectedMessage 'There''s no function named Get-Gone*'
    }
}