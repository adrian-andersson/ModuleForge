[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    #A function as Get-MFFunctionTerm gives it, with these pieces and calls
    $new = {
        param([string]$Name, [int[]]$Piece, [string[]]$Call)
        [PSCustomObject]@{ Name = $Name; Pieces = [Collections.Generic.HashSet[int]]::new($Piece); Calls = [Collections.Generic.HashSet[string]]::new([string[]]@($Call), [StringComparer]::OrdinalIgnoreCase) }
    }
}

Describe 'Measure-MFFunctionOverlap' {
    It 'Should score a copy 100 for both, and a small function inside a bigger one only for Covered' {
        $functions = @((& $new 'Get-Big' (1..40)), (& $new 'Get-Small' (1..10)), (& $new 'Get-Copy' (1..10)))
        $pairs = @(Measure-MFFunctionOverlap -Function $functions -MinimumPieces 10)
        $pairs.Count | Should -Be 3 -Because 'each pair is there once'
        $pairs[0].Alike | Should -Be 100
        $pairs[0].Covered | Should -Be 100
        $pairs[1].Smaller.Name | Should -Be 'Get-Copy'
        $pairs[1].Larger.Name | Should -Be 'Get-Big' -Because 'the larger is second, whichever was read first'
        $pairs[1].Alike | Should -Be 25
        $pairs[1].Covered | Should -Be 100
    }
    It 'Should leave out functions too small to compare, and pairs that share nothing' {
        $functions = @((& $new 'Get-A' (1..10)), (& $new 'Get-Tiny' (1..9)), (& $new 'Get-Other' (50..70)))
        Measure-MFFunctionOverlap -Function $functions -MinimumPieces 10 | Should -BeNullOrEmpty
    }
    It 'Should leave out pairs where one calls the other' {
        $functions = @((& $new 'Get-A' (1..10) 'get-b'), (& $new 'Get-B' (1..10)), (& $new 'Get-C' (1..10) 'Get-B'))
        $pairs = @(Measure-MFFunctionOverlap -Function $functions -MinimumPieces 10)
        $pairs.Count | Should -Be 1
        @($pairs[0].Smaller.Name, $pairs[0].Larger.Name) | Sort-Object | Should -Be @('Get-A', 'Get-C')
    }
    It 'Should give one function''s pairs with -With, those that share nothing as 0' {
        $functions = @((& $new 'Get-A' (1..10)), (& $new 'Get-B' (1..5 + 20..29)), (& $new 'Get-C' (50..70)), (& $new 'Get-D' (50..70)))
        $pairs = @(Measure-MFFunctionOverlap -Function $functions -With $functions[0] -MinimumPieces 10)
        $pairs.Larger.Name | Should -Be @('Get-B', 'Get-C', 'Get-D')
        $pairs.Covered | Should -Be @(50, 0, 0)
        $pairs[0].Alike | Should -Be 25
    }
}