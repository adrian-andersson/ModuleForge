[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    #A function as Get-MFFunctionTerm gives it, with these terms, once each, and calls
    $new = {
        param([string]$Name, [string[]]$Term, [string[]]$Call)
        $terms = @{}
        foreach($item in $Term){ $terms[$item] = 1 }
        [PSCustomObject]@{ Name = $Name; Terms = $terms; Calls = [Collections.Generic.HashSet[string]]::new([string[]]@($Call), [StringComparer]::OrdinalIgnoreCase) }
    }
}

Describe 'Measure-MFFunctionSimilarity' {
    It 'Should score the same terms 100 and none in common 0, the most alike first' {
        $functions = @(
            & $new 'Get-A' 'command:one', 'text:two'
            & $new 'Get-None' 'command:three'
            & $new 'Get-Half' 'command:one', 'text:four'
            & $new 'Get-Same' 'command:one', 'text:two'
        )
        $scores = @(Measure-MFFunctionSimilarity -Name 'Get-A' -Function $functions)
        $scores.Function.Name | Should -Be @('Get-Same', 'Get-Half', 'Get-None')
        $scores[0].Similarity | Should -Be 100
        $scores[1].Similarity | Should -BeGreaterThan 0
        $scores[1].Similarity | Should -BeLessThan 100
        $scores[2].Similarity | Should -Be 0
        $scores[2].Shares.Count | Should -Be 0
    }
    It 'Should count a term few functions have for more than one most have, and name it first in Shares' {
        $functions = @(
            & $new 'Get-A' 'command:common', 'command:rare'
            & $new 'Get-Rare' 'command:rare', 'text:x'
            & $new 'Get-Common' 'command:common', 'text:y'
            & $new 'Get-Both' 'command:common', 'command:rare', 'text:z'
            1..30 | ForEach-Object { & $new "Get-Other$_" 'command:common', "text:o$_" }
        )
        $scores = @(Measure-MFFunctionSimilarity -Name 'Get-A' -Function $functions)
        $scores.Where({ $_.Function.Name -eq 'Get-Rare' })[0].Similarity | Should -BeGreaterThan $scores.Where({ $_.Function.Name -eq 'Get-Common' })[0].Similarity
        $scores[0].Function.Name | Should -Be 'Get-Both'
        $scores[0].Shares | Should -Be @('rare', 'common')
    }
    It 'Should leave out a function that calls the other, or is called by it' {
        $functions = @(
            & $new 'Get-A' 'command:one' -Call 'Get-Called'
            & $new 'Get-Called' 'command:one'
            & $new 'Get-Caller' 'command:one' -Call 'get-a'
            & $new 'Get-Other' 'command:one'
        )
        (Measure-MFFunctionSimilarity -Name 'Get-A' -Function $functions).Function.Name | Should -Be 'Get-Other'
    }
    It 'Should still score a copy highly when the module has only two functions' {
        $functions = @((& $new 'Get-A' 'command:one', 'text:two'), (& $new 'Get-B' 'command:one', 'text:two'))
        (Measure-MFFunctionSimilarity -Name 'Get-A' -Function $functions).Similarity | Should -Be 100
    }
    It 'Should give 0, not an error, for a function with no terms' {
        $functions = @((& $new 'Get-A'), (& $new 'Get-B' 'command:one'))
        (Measure-MFFunctionSimilarity -Name 'Get-A' -Function $functions).Similarity | Should -Be 0
    }
    It 'Should throw when the function isn''t one of them' {
        { Measure-MFFunctionSimilarity -Name 'Get-Gone' -Function @(& $new 'Get-A' 'command:one') } | Should -Throw '*no function named Get-Gone*'
    }
}