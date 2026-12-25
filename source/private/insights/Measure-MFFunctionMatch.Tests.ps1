[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFSearchWord.ps1')
    #A function as Get-MFFunctionTerm gives it, with these words and weights
    $new = { param([string]$Name, [hashtable]$Word) [PSCustomObject]@{ Name = $Name; Words = $Word } }
}

Describe 'Measure-MFFunctionMatch' {
    It 'Should put the function with the rarer word first, and leave out those with none' {
        $functions = @(
            & $new 'Get-Common' @{ folder = 3 }
            & $new 'Get-Rare' @{ slug = 3 }
            & $new 'Get-Other' @{ folder = 3 }
            & $new 'Get-None' @{ thing = 3 }
        )
        $search = Measure-MFFunctionMatch -Text 'folder slug' -Function $functions
        $search.Matches.Function.Name | Should -Be @('Get-Rare', 'Get-Common', 'Get-Other')
    }
    It 'Should not let long help win by being long' {
        $long = @{ slug = 1 }
        1..60 | ForEach-Object { $long["word$_"] = 1 }
        $search = Measure-MFFunctionMatch -Text 'slug' -Function @((& $new 'Get-Long' $long), (& $new 'Get-Short' @{ slug = 1; name = 1 }))
        $search.Matches.Function.Name | Should -Be @('Get-Short', 'Get-Long')
    }
    It 'Should give the words matched, and those no function has, as they were written' {
        $search = Measure-MFFunctionMatch -Text 'Masking the Passwords' -Function @(& $new 'Protect-Text' @{ password = 3 })
        $search.Matches[0].Matched | Should -Be 'Passwords'
        $search.Unmatched | Should -Be 'Masking'
        $search.Words | Should -Be 2
    }
    It 'Should give empty lists when nothing matches, there''s nothing to search for, or no functions' {
        $functions = @(& $new 'Get-A' @{ folder = 3 })
        $none = Measure-MFFunctionMatch -Text 'keyboard' -Function $functions
        $none.Matches.Count | Should -Be 0
        $none.Unmatched | Should -Be 'keyboard'
        (Measure-MFFunctionMatch -Text 'the of it' -Function $functions).Words | Should -Be 0
        (Measure-MFFunctionMatch -Text 'folder' -Function @()).Matches.Count | Should -Be 0
    }
}