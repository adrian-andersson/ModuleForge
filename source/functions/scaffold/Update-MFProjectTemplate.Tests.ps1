[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateHash.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFProjectPlatform.ps1'
        'Get-MFChangeLogPrefix.ps1'
        'Get-MFProjectFacts.ps1'
        'ConvertTo-MFConventionsBlock.ps1'
        'Get-MFProjectTemplate.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Update-MFProjectTemplate'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #Stand-in templates, with a known history, read through $mockPsScriptRoot
    . (Join-Path $projectRoot 'tests/fixtures/TemplateFixture.ps1')
    $mockPsScriptRoot = New-MFTemplateFixture -Root (Join-Path $TestDrive 'mf')

    $textOf = { param($Project, $Path) ([IO.File]::ReadAllText((Join-Path $Project $Path))).TrimEnd() }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Update-MFProjectTemplate' {
    BeforeAll{
        $project = New-MFTemplateProject -Root $TestDrive -Name 'update' -Files @{
            '.github/workflows/pesterTest.yml'      = 'name: pester v2'
            '.github/workflows/buildandrelease.yml' = 'name: release v1'
            '.github/PULL_REQUEST_TEMPLATE.md'      = 'my own template'
        }
        $results = @(Update-MFProjectTemplate -ModulePath $project -WarningVariable warnings)
    }

    It 'Should replace an Outdated file with this ModuleForge''s template' {
        & $textOf $project '.github/workflows/buildandrelease.yml' | Should -Be 'name: release v2'
        $results.Where({ $_.Path -eq '.github/workflows/buildandrelease.yml' }).Action | Should -Be 'Updated'
        $results.Where({ $_.Path -eq '.github/workflows/buildandrelease.yml' }).Was | Should -Be 'Outdated (1.4.1)'
    }

    It 'Should add a Missing file, making its folder' {
        & $textOf $project 'scripts/Invoke-MFPester.ps1' | Should -Be '#pester script v2'
        & $textOf $project 'buildTest/Module.Build.Tests.ps1' | Should -Be '#build test v2'
        $results.Where({ $_.Path -eq 'scripts/Invoke-MFPester.ps1' }).Action | Should -Be 'Added'
    }

    It 'Should leave a Customised file, and write the template beside it as .new, with a warning' {
        & $textOf $project '.github/PULL_REQUEST_TEMPLATE.md' | Should -Be 'my own template'
        & $textOf $project '.github/PULL_REQUEST_TEMPLATE.md.new' | Should -Be 'short template v2'
        $results.Where({ $_.Path -eq '.github/PULL_REQUEST_TEMPLATE.md' }).Action | Should -Be 'WroteNew'
        "$warnings" | Should -BeLike '*PULL_REQUEST_TEMPLATE.md has your changes*PULL_REQUEST_TEMPLATE.md.new*'
    }

    It 'Should leave a Current file alone, and not turn on optional workflows' {
        $results.Path | Should -Not -Contain '.github/workflows/pesterTest.yml'
        Test-Path (Join-Path $project '.github/workflows/buildTest.yml') | Should -BeFalse
    }

    It 'Should leave the project Current, apart from what has your changes' {
        $after = @(Get-MFProjectTemplate -ModulePath $project)
        $after.Where({ $_.Status -notin 'Current','NotEnabled' }).Path | Should -Be @('.github/PULL_REQUEST_TEMPLATE.md')
    }

    It 'Should do nothing more when run again' {
        @(Update-MFProjectTemplate -ModulePath $project).Where({ $_.Action -ne 'WroteNew' }) | Should -BeNullOrEmpty
    }
}

Describe 'Update-MFProjectTemplate keeps the detailed pull request template' {
    It 'Should update an earlier detailed template to the detailed one, not the short one' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'detailed' -Files @{ '.github/PULL_REQUEST_TEMPLATE.md' = 'detailed template v1' }
        $null = Update-MFProjectTemplate -ModulePath $project
        & $textOf $project '.github/PULL_REQUEST_TEMPLATE.md' | Should -Be 'detailed template v2'
    }
}

Describe 'Update-MFProjectTemplate -WhatIf' {
    It 'Should change nothing' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'whatIf' -Files @{
            '.github/workflows/buildandrelease.yml' = 'name: release v1'
            '.github/PULL_REQUEST_TEMPLATE.md'      = 'my own template'
        }
        $null = Update-MFProjectTemplate -ModulePath $project -WhatIf
        & $textOf $project '.github/workflows/buildandrelease.yml' | Should -Be 'name: release v1'
        Test-Path (Join-Path $project '.github/PULL_REQUEST_TEMPLATE.md.new') | Should -BeFalse
        Test-Path (Join-Path $project 'scripts') | Should -BeFalse
    }
}

Describe 'Update-MFProjectTemplate CONVENTIONS.md' {
    It 'Should bring only the block up to date, keeping the rest of the file and its line endings' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'conventions' -Files @{ '.github/workflows/pesterTest.yml' = 'name: pester v2' }
        [PSCustomObject]@{ moduleName = 'FactModule' } | Export-Clixml (Join-Path $project 'moduleForgeConfig.xml')
        $catalog = @(Get-MFTemplateCatalog -ResourceFolder (Join-Path $mockPsScriptRoot 'resource'))
        $block = ConvertTo-MFConventionsBlock -Facts (Get-MFProjectFacts -ModulePath $project -Catalog $catalog)
        $conventions = Join-Path $project 'CONVENTIONS.md'
        [IO.File]::WriteAllText($conventions, (("# Our rules`n`n" + ($block -replace 'FactModule', 'OldName') + "`n`nMore of ours.`n") -replace "`n", "`r`n"))
        $result = @(Update-MFProjectTemplate -ModulePath $project).Where({ $_.Path -eq 'CONVENTIONS.md' })
        $result.Action | Should -Be 'Updated'
        $text = [IO.File]::ReadAllText($conventions)
        $text.StartsWith("# Our rules`r`n") | Should -BeTrue
        $text.Contains("More of ours.`r`n") | Should -BeTrue
        $text.Contains('OldName') | Should -BeFalse
        $text.Contains(($block -replace "`n", "`r`n")) | Should -BeTrue
        @(Get-MFProjectTemplate -ModulePath $project).Where({ $_.Path -eq 'CONVENTIONS.md' }).Status | Should -Be 'Current'
    }
}

Describe 'Update-MFProjectTemplate leftover .example files' {
    It 'Should warn about each, saying what to do, and delete nothing' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'leftover' -Files @{
            '.github/workflows/pesterTest.yml'        = 'name: pester v2'
            '.github/PULL_REQUEST_TEMPLATE.md'        = 'short template v2'
            '.github/workflows/buildTest.yml.example' = 'name: buildtest v1'
        }
        $result = @(Update-MFProjectTemplate -ModulePath $project -WarningVariable warned 3>$null)
        Test-Path (Join-Path $project '.github/workflows/buildTest.yml.example') | Should -BeTrue
        $result.Path | Should -Not -Contain '.github/workflows/buildTest.yml.example'
        "$warned".Contains('.github/workflows/buildTest.yml.example is left from an earlier ModuleForge') | Should -BeTrue
        "$warned".Contains('Add-MFProjectWorkflow -Name BuildTest') | Should -BeTrue
    }
}
