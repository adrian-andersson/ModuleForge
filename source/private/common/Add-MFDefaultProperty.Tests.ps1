BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Add-MFDefaultProperty' {
    It 'Should show only the fields asked for, as a table, and keep the rest' {
        $result = [PSCustomObject]@{ One = 1; Two = 2; Three = 3; Four = 4; Five = 5; Six = 6 } | Add-MFDefaultProperty -Property 'One', 'Three', 'Four', 'Six'
        $result | Out-String -Width 120 | Should -Match 'One\s+Three\s+Four\s+Six\s+-'
        $result.Two | Should -Be 2
        $result | ConvertTo-Json -Compress | Should -Be '{"One":1,"Two":2,"Three":3,"Four":4,"Five":5,"Six":6}'
    }
}