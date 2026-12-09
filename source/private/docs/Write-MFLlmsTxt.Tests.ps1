[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'

    #Load This File (the function lives alongside this test in source/private)
    $fileName = ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $functionName = 'Write-MFLlmsTxt'
    . $fileName
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFH1FromFile.ps1')

    #A docs folder as Write-MFModuleDocs leaves it: function pages with front matter, and a hand-written page
    $docs = Join-Path -Path $TestDrive -ChildPath 'docs'
    $null = New-Item -ItemType Directory -Path (Join-Path $docs 'functions') -Force
    $null = New-Item -ItemType Directory -Path (Join-Path $docs 'tutorials') -Force
    @(
        '---'
        'layout: default'
        'title: Get-Thing'
        '---'
        ''
        '# Get-Thing'
        ''
        '## SYNOPSIS'
        ''
        'Gets a thing.'
        ''
        '## ALIASES'
        ''
        'This cmdlet has the following aliases,'
        '  {{Insert list of aliases}}'
        ''
        '## EXAMPLES'
        ''
        '```powershell'
        '# a comment, not a heading'
        'Get-Thing'
        '```'
    ) -join "`n" | Set-Content -Path (Join-Path $docs 'functions/Get-Thing.md') -NoNewline
    "---`ntitle: Functions`n---`n# Functions" | Set-Content -Path (Join-Path $docs 'functions/index.md')
    "# Getting started`n`nSome words." | Set-Content -Path (Join-Path $docs 'tutorials/start.md')
    "# Home" | Set-Content -Path (Join-Path $docs 'index.md')

    Write-MFLlmsTxt -DocsPath $docs -ModuleName 'MyModule' -Version '1.2.0-prev001' -Description "Does things.`nOn two lines."
    $llms = Get-Content -Path (Join-Path $docs 'llms.txt') -Raw
    $full = Get-Content -Path (Join-Path $docs 'llms-full.txt') -Raw
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Write-MFLlmsTxt' {
    It 'Should start llms.txt with the module name and a one-line summary' {
        $llms | Should -Match '^# MyModule\n\n> Does things\. On two lines\.\n'
        $llms.Contains('Module version: 1.2.0-prev001') | Should -BeTrue
    }
    It 'Should list each function with its synopsis, but not the functions index' {
        $llms.Contains('- [Get-Thing](functions/Get-Thing.md): Gets a thing.') | Should -BeTrue
        $llms.Contains('functions/index.md') | Should -BeFalse
    }
    It 'Should list the other pages by their heading, without the home page' {
        $llms.Contains('## Docs') | Should -BeTrue
        $llms.Contains('- [Getting started](tutorials/start.md)') | Should -BeTrue
        $llms.Contains('](index.md)') | Should -BeFalse
    }
    It 'Should put each function page in llms-full.txt, a heading level down, without front matter or empty aliases' {
        $full | Should -Match '^# MyModule 1\.2\.0-prev001'
        $full.Contains('## Get-Thing') | Should -BeTrue
        $full.Contains('### SYNOPSIS') | Should -BeTrue
        $full | Should -Not -Match '(?m)^layout:'
        $full.Contains('ALIASES') | Should -BeFalse
    }
    It 'Should leave a # in a code block alone' {
        $full.Contains("`n# a comment, not a heading`n") | Should -BeTrue
    }
    It 'Should write nothing with -WhatIf' {
        $other = Join-Path -Path $TestDrive -ChildPath 'whatIfDocs'
        $null = New-Item -ItemType Directory -Path $other
        Write-MFLlmsTxt -DocsPath $other -ModuleName 'MyModule' -WhatIf
        Get-ChildItem -Path $other | Should -BeNullOrEmpty
    }
    It 'Should leave out the version and summary lines when there are none' {
        $bare = Join-Path -Path $TestDrive -ChildPath 'bareDocs'
        $null = New-Item -ItemType Directory -Path $bare
        "# Page" | Set-Content -Path (Join-Path $bare 'page.md')
        Write-MFLlmsTxt -DocsPath $bare -ModuleName 'MyModule'
        $text = Get-Content -Path (Join-Path $bare 'llms.txt') -Raw
        $text | Should -Not -Match '(?m)^>'
        $text.Contains('Module version') | Should -BeFalse
        $text.Contains('## Functions') | Should -BeFalse
        $text.Contains('- [Page](page.md)') | Should -BeTrue
    }
}
