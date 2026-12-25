[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    foreach($name in 'Get-MFCodeNumber', 'Get-MFStatementList'){ . (Join-Path -Path $PSScriptRoot -ChildPath "$name.ps1") }
    #The blocks of the first function in this code that are repeated, each as the functions it's in and its text
    $find = {
        param([string]$Code)
        $tokens = $errors = $null
        $ids = @{}
        $ast = [Management.Automation.Language.Parser]::ParseInput($Code, [ref]$tokens, [ref]$errors)
        $lists = @($ast.EndBlock.Statements | ForEach-Object { Get-MFStatementList -Function ([PSCustomObject]@{ Name = $_.Name; Ast = $_ }) -Id $ids })
        Measure-MFRepeatedBlock -Name $ast.EndBlock.Statements[0].Name -List $lists | ForEach-Object {
            [PSCustomObject]@{ In = @($_.Places.Function.Name); Text = $_.Places[0].Nodes.Extent.Text -join '; ' }
        }
    }
    #Two statements, each big enough and named enough to count, with the variables' names given
    $read = { param($A) "`$$A = Get-ChildItem -LiteralPath `$Path -Filter '*.log' -File -Recurse | Where-Object { `$_.Length -gt 10 -and `$_.Name -notlike 'a*' } | Sort-Object -Property Length" }
    $write = { param($A) "`$$A | ForEach-Object { `$_.FullName.Trim() } | Set-Content -LiteralPath (Join-Path -Path `$Path -ChildPath 'out.txt') -Encoding utf8 -NoNewline -Force" }
}

Describe 'Measure-MFRepeatedBlock' {
    It 'Should give statements repeated in a row as one block, whatever they''re called and wherever they are' {
        $found = @(& $find "function Get-A { Get-One; $(& $read 'x'); $(& $write 'x') } function Get-B { if(`$b){ $(& $read 'y'); $(& $write 'y'); Get-Two } }")
        $found.Count | Should -Be 1 -Because 'each statement is only ever inside the block of both'
        $found[0].In | Should -Be @('Get-A', 'Get-B')
        $found[0].Text | Should -BeLike '$x = Get-ChildItem*; $x | ForEach-Object*'
    }
    It 'Should give part of a longer block as well when it''s in more places' {
        $found = @(& $find "function Get-A { $(& $read 'x'); $(& $write 'x') } function Get-B { $(& $read 'y'); $(& $write 'y') } function Get-C { $(& $read 'z') } function Get-D { $(& $read 'z') }")
        $found.Count | Should -Be 2
        ($found | Where-Object { $_.In.Count -eq 4 }).Text | Should -Not -BeLike '*Set-Content*'
    }
    It 'Should find a block repeated inside the one function, once for each place' {
        $one = & $read 'x'
        $found = @(& $find "function Get-A { $one; $one; $one }")
        $found.Count | Should -Be 1
        $found[0].In | Should -Be @('Get-A', 'Get-A', 'Get-A')
    }
    It 'Should leave out small blocks, rows of a table, and runs of the same call' {
        & $find 'function Get-A { $a = Get-Date; $b = $a.Year } function Get-B { $a = Get-Date; $b = $a.Year }' | Should -BeNullOrEmpty
        $rows = (1..4 | ForEach-Object { "& `$entry 'a$_' @{ One = 'x'; Two = 'y'; Three = 'z'; Four = 'w'; Five = 'v'; Six = 'u' }" }) -join '; '
        & $find "function Get-A { $rows } function Get-B { $rows }" | Should -BeNullOrEmpty
        $lines = (1..12 | ForEach-Object { "`$lines.Add('line $_')" }) -join '; '
        & $find "function Get-A { $lines } function Get-B { $lines }" | Should -BeNullOrEmpty
    }
    It 'Should not give what''s only repeated in other functions' {
        & $find "function Get-A { Get-Date } function Get-B { $(& $read 'x') } function Get-C { $(& $read 'x') }" | Should -BeNullOrEmpty
    }
}