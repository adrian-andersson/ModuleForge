[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFAssignedVariable.ps1')
    #What the statements with these places in the function need and give
    $read = {
        param([string]$Code, [int[]]$At)
        $tokens = $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseInput("function Get-A { param(`$Path) $Code }", [ref]$tokens, [ref]$errors).EndBlock.Statements[0]
        Get-MFBlockVariable -Statement $ast.Body.EndBlock.Statements[$At] -Function $ast
    }
}

Describe 'Get-MFBlockVariable' {
    It 'Should need what''s set outside the block, once each, and give what''s read after it' {
        $found = & $read '$limit = 5; $all = Get-Item $Path, $Path; $big = $all | Where-Object { $_.Length -gt $limit -and $true }; $big.Count' 1, 2
        $found.Needs | Should -Be @('limit', 'Path')
        $found.Gives | Should -Be 'big' -Because 'nothing outside reads $all'
    }
    It 'Should need a variable that''s read before it''s set, or added to' {
        (& $read '$a = $a + 1; $b += 2' 0, 1).Needs | Should -Be @('a', 'b')
        (& $read '$a = 1; $b = $a' 0, 1).Needs | Should -BeNullOrEmpty
    }
    It 'Should not need a loop''s or script block''s own variable' {
        $found = & $read 'foreach($item in $list){ $item.Name }; & { param($x) $x } 1; $item' 0, 1
        $found.Needs | Should -Be 'list'
        $found.Gives | Should -BeNullOrEmpty
    }
    It 'Should read variables in strings, and those with a type or set several at once' {
        $found = & $read '[int]$a, $b = 1, 2; "$a and $c"; $b' 0, 1
        $found.Needs | Should -Be 'c'
        $found.Gives | Should -Be 'b'
    }
    It 'Should need PSBoundParameters, which a new function has its own of, but not script variables' {
        (& $read 'if($PSBoundParameters.ContainsKey("A")){ $script:count }' 0).Needs | Should -Be 'PSBoundParameters'
    }
    It 'Should need an object it only changes a field of' {
        $found = & $read '$settings.Name = 1; $settings' 0
        $found.Needs | Should -Be 'settings'
        $found.Gives | Should -BeNullOrEmpty
    }
}