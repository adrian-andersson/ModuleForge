[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'ConvertTo-MFFunctionDocPage'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A page as PlatyPS writes it
    $platyPage = @(
        '---'
        'document type: cmdlet'
        'Locale: en-AU'
        'ms.date: 12/21/2026'
        'title: Get-Thing'
        'external help file: MyModule-Help.xml'
        '---'
        ''
        '# Get-Thing'
        ''
        '## SYNTAX'
        ''
        '### __AllParameterSets'
        ''
        '### -Name'
        'The name'
        ''
        '### -ProgressAction'
        'PowerShell adds this'
        ''
        '### CommonParameters'
        'The usual'
    ) -join "`r`n"
    $result = ConvertTo-MFFunctionDocPage -Content $platyPage -Parent 'Functions' -FallbackTitle 'Get-Thing.file'
    $frontMatter = [regex]::Match($result, '(?s)^---\n(.*?)\n---\n').Groups[1].Value
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'ConvertTo-MFFunctionDocPage' {
    It 'Puts the Just The Docs fields first, titled by the H1 heading' {
        $frontMatter | Should -BeLike "layout: default`ntitle: Get-Thing`nparent: Functions`n*"
    }

    It "Keeps PlatyPS's own fields, less those that change with the day or the machine" {
        $frontMatter | Should -BeLike '*document type: cmdlet*'
        $frontMatter | Should -BeLike '*external help file: MyModule-Help.xml*'
        $frontMatter | Should -Not -BeLike '*Locale*'
        $frontMatter | Should -Not -BeLike '*ms.date*'
        @($frontMatter -split "`n" | Where-Object { $_ -like 'title:*' }).Count | Should -Be 1
    }

    It 'Removes the -ProgressAction section, keeping the one after it' {
        $result | Should -Not -BeLike '*ProgressAction*'
        $result | Should -BeLike "*### CommonParameters`nThe usual"
    }

    It 'Gives the default parameter set a readable heading' {
        $result | Should -BeLike '*### All parameter sets*'
        $result | Should -Not -BeLike '*__AllParameterSets*'
    }

    It 'Uses the fallback title, and only its own front matter, for a page with neither heading nor front matter' {
        $plain = ConvertTo-MFFunctionDocPage -Content 'Some text' -Parent 'Functions' -FallbackTitle 'Get-Other'
        $plain | Should -Be "---`nlayout: default`ntitle: Get-Other`nparent: Functions`n---`nSome text"
    }
}
