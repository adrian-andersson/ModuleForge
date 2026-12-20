[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Write-MFDocsHomePage'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ConvertTo-MFNavTitle.ps1'
        'Get-MFDocsSectionSummary.ps1'
    )
    $dependencies.ForEach{ . $_ }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Write-MFDocsHomePage' {
    Context 'The first run' {
        BeforeAll{
            $docs = Join-Path $TestDrive 'first'
            $null = New-Item -ItemType Directory -Path (Join-Path $docs 'functions'), (Join-Path $docs 'user-guides') -Force
            Set-Content -LiteralPath (Join-Path $docs 'user-guides/index.md') -Value @('# User Guides', '', 'How to use it.')
            Write-MFDocsHomePage -DocsPath $docs -ModuleName 'MyModule' -Version '1.2.0-prev003' -Description 'Does things' -IncludeChangeLog
            $homePage = Get-Content -LiteralPath (Join-Path $docs 'index.md') -Raw
        }

        It 'Writes the homepage with the module, its version and description' {
            $homePage | Should -BeLike "---`nlayout: default`ntitle: Home`nnav_order: 1`n---`n`n# MyModule`n`n> Module version: 1.2.0-prev003`n`nDoes things`n*"
        }

        It 'Links to the change log' {
            $homePage | Should -BeLike '*`[Change Log`](./changeLog.md)*'
        }

        It 'Lists each section, with the first line of its index page' {
            $homePage | Should -BeLike '*| `[User Guides`](./user-guides/) | How to use it. |*'
            $homePage | Should -BeLike '*(./functions/) |  |*'
        }
    }

    Context 'A homepage already there' {
        It 'Changes only the version line, keeping what was edited by hand' {
            $docs = Join-Path $TestDrive 'again'
            $null = New-Item -ItemType Directory -Path $docs
            $existing = "# MyModule`n`n> Module version: 1.0.0`n`nWritten by hand."
            Set-Content -LiteralPath (Join-Path $docs 'index.md') -Value $existing -NoNewline
            Write-MFDocsHomePage -DocsPath $docs -ModuleName 'MyModule' -Version '1.1.0'
            Get-Content -LiteralPath (Join-Path $docs 'index.md') -Raw | Should -Be "# MyModule`n`n> Module version: 1.1.0`n`nWritten by hand."
        }
    }

    Context 'Without a description, change log or sections' {
        It 'Leaves them out' {
            $docs = Join-Path $TestDrive 'bare'
            $null = New-Item -ItemType Directory -Path $docs
            Write-MFDocsHomePage -DocsPath $docs -ModuleName 'MyModule' -Version '1.0.0'
            (Get-Content -LiteralPath (Join-Path $docs 'index.md') -Raw).TrimEnd() | Should -Be "---`nlayout: default`ntitle: Home`nnav_order: 1`n---`n`n# MyModule`n`n> Module version: 1.0.0"
        }
    }
}
