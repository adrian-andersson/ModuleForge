[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFDocsSectionSummary'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $newPage = {
        param($Name, [string[]]$Lines)
        $path = Join-Path $TestDrive "$Name.md"
        Set-Content -LiteralPath $path -Value $Lines
        $path
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFDocsSectionSummary' {
    It 'Returns the first line of text after the H1, past front matter, blank lines, headings, lists and tables' {
        $path = & $newPage 'full' @('---', 'title: Guides', '---', 'Before the heading', '# Guides', '', '## Contents', '- a link', '| a | table |', '  How to use the module.  ', 'Later text')
        Get-MFDocsSectionSummary -IndexPath $path | Should -Be 'How to use the module.'
    }

    It 'Returns an empty string for a page with no text after its H1' {
        $path = & $newPage 'empty' @('---', 'title: Guides', '---', '# Guides', '', '- [Setup](./setup.md)')
        Get-MFDocsSectionSummary -IndexPath $path | Should -BeExactly ''
    }

    It 'Returns an empty string when there is no page' {
        Get-MFDocsSectionSummary -IndexPath (Join-Path $TestDrive 'missing.md') | Should -BeExactly ''
    }
}
