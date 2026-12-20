[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Add-MFDocsSectionFrontMatter'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ConvertTo-MFNavTitle.ps1'
        'Get-MFH1FromFile.ps1'
        'Test-MFHasJtdFrontMatter.ps1'
        'Add-MFJtdFrontMatter.ps1'
        'Get-MFChildLinkList.ps1'
        'Write-MFSectionIndex.ps1'
    )
    $dependencies.ForEach{ . $_ }

    $stamped = "---`nlayout: default`ntitle: Kept`n---`n`n# Kept"
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Add-MFDocsSectionFrontMatter' {
    Context 'A section' {
        BeforeAll{
            $section = Join-Path $TestDrive 'guides'
            $null = New-Item -ItemType Directory -Path (Join-Path $section 'setup') -Force
            Set-Content -LiteralPath (Join-Path $section 'install.md') -Value "# Installing`n`nSteps."
            Set-Content -LiteralPath (Join-Path $section 'no-heading.md') -Value 'Just text.'
            Set-Content -LiteralPath (Join-Path $section 'kept.md') -Value $stamped -NoNewline
            Add-MFDocsSectionFrontMatter -SectionPath $section -Title 'Guides' -SubDirs @(Get-Item (Join-Path $section 'setup'))
        }

        It 'Stamps a page under the section, titled by its H1' {
            Get-Content -LiteralPath (Join-Path $section 'install.md') -Raw | Should -BeLike "---`nlayout: default`ntitle: Installing`nparent: Guides`n---*"
        }

        It 'Titles a page with no H1 by its file name' {
            Get-Content -LiteralPath (Join-Path $section 'no-heading.md') -Raw | Should -BeLike '*title: no-heading*'
        }

        It 'Leaves a page that already has front matter as it is' {
            Get-Content -LiteralPath (Join-Path $section 'kept.md') -Raw | Should -Be $stamped
        }

        It 'Writes an index page linking to the pages and sub-sections' {
            $index = Get-Content -LiteralPath (Join-Path $section 'index.md') -Raw
            $index | Should -BeLike '*title: Guides*'
            $index | Should -BeLike '*`[Installing`](./install.md)*'
            $index | Should -BeLike '*(./setup/)*'
            $index | Should -Not -BeLike '*parent:*'
        }
    }

    Context 'A sub-section' {
        BeforeAll{
            $sub = Join-Path $TestDrive 'parent/setup'
            $null = New-Item -ItemType Directory -Path $sub -Force
            Set-Content -LiteralPath (Join-Path $sub 'first.md') -Value '# First steps'
            Add-MFDocsSectionFrontMatter -SectionPath $sub -Title 'Setup' -Parent 'Guides'
        }

        It 'Stamps its pages under it, and it under its parent' {
            Get-Content -LiteralPath (Join-Path $sub 'first.md') -Raw | Should -BeLike "*parent: Setup`ngrand_parent: Guides*"
        }

        It 'Writes its index page under its parent' {
            Get-Content -LiteralPath (Join-Path $sub 'index.md') -Raw | Should -BeLike '*parent: Guides*'
        }
    }

    Context 'An index page that already has front matter' {
        It 'Leaves it as it is' {
            $section = Join-Path $TestDrive 'own'
            $null = New-Item -ItemType Directory -Path $section
            Set-Content -LiteralPath (Join-Path $section 'index.md') -Value $stamped -NoNewline
            Set-Content -LiteralPath (Join-Path $section 'page.md') -Value '# Page'
            Add-MFDocsSectionFrontMatter -SectionPath $section -Title 'Own'
            Get-Content -LiteralPath (Join-Path $section 'index.md') -Raw | Should -Be $stamped
        }
    }
}
