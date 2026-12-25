[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The templates are read from source/resource
    $mockPsScriptRoot = $sourcePath

    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Read-MFProjectConfig.ps1'
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFProjectPlatform.ps1'
        'Get-MFChangeLogPrefix.ps1'
        'Get-MFProjectFacts.ps1'
        'Get-MFCheckSetting.ps1'
        'ConvertTo-MFConventionsBlock.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Add-MFConventions'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $newProject = {
        param([string]$Name)
        $root = Join-Path $TestDrive $Name
        $null = New-Item -ItemType Directory -Path (Join-Path $root 'source/functions') -Force
        [PSCustomObject]@{ moduleName = 'ConventionModule'; description = 'Has conventions' } | Export-Clixml (Join-Path $root 'moduleForgeConfig.xml')
        $root
    }
    $textOf = { param($Root, $File) [IO.File]::ReadAllText((Join-Path $Root $File)) }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Add-MFConventions to a project without them' {
    BeforeAll{
        $root = & $newProject 'fresh'
        $results = @(Add-MFConventions -ModulePath $root)
        $conventions = & $textOf $root 'CONVENTIONS.md'
    }

    It 'Should add CONVENTIONS.md and AGENTS.md' {
        $results.Path | Should -Be @('CONVENTIONS.md','AGENTS.md')
        $results.Action | Should -Be @('Added','Added')
    }

    It 'Should name the module, and leave no placeholders' {
        $conventions.Contains('# Conventions for ConventionModule') | Should -BeTrue
        $conventions | Should -Not -Match '\{\{'
    }

    It 'Should include the Project facts block, with the project''s facts' {
        $conventions.Contains('<!-- moduleforge:start') | Should -BeTrue
        $conventions.Contains('<!-- moduleforge:end -->') | Should -BeTrue
        $conventions.Contains('| Module | `ConventionModule`: Has conventions |') | Should -BeTrue
    }

    It 'Should point AGENTS.md to CONVENTIONS.md' {
        (& $textOf $root 'AGENTS.md') | Should -Match 'CONVENTIONS\.md'
    }

    It 'Should do nothing more when run again' {
        Add-MFConventions -ModulePath $root | Should -BeNullOrEmpty
    }
}

Describe 'Add-MFConventions to a project with its own' {
    It 'Should keep the project''s text, and bring only its block up to date' {
        $root = & $newProject 'ownText'
        $null = Add-MFConventions -ModulePath $root
        $path = Join-Path $root 'CONVENTIONS.md'
        $stale = (& $textOf $root 'CONVENTIONS.md') -replace 'Has conventions', 'An old description'
        [IO.File]::WriteAllText($path, "# Our own rules`n`nWe do things our way.`n`n" + $stale.Substring($stale.IndexOf('<!-- moduleforge:start')))
        $result = Add-MFConventions -ModulePath $root
        $result.Action | Should -Be 'Updated'
        $text = & $textOf $root 'CONVENTIONS.md'
        $text.Contains('We do things our way.') | Should -BeTrue
        $text.Contains('`ConventionModule`: Has conventions') | Should -BeTrue
        $text.Contains('An old description') | Should -BeFalse
    }

    It 'Should add the block at the end, with a warning, to one without it' {
        $root = & $newProject 'noBlock'
        [IO.File]::WriteAllText((Join-Path $root 'CONVENTIONS.md'), "# Our own rules`r`n`r`nWe do things our way.`r`n")
        $result = Add-MFConventions -ModulePath $root -WarningVariable warned -WarningAction SilentlyContinue
        $result.Where({ $_.Path -eq 'CONVENTIONS.md' }).Action | Should -Be 'BlockAdded'
        "$warned" | Should -BeLike '*no ModuleForge block*'
        $text = & $textOf $root 'CONVENTIONS.md'
        $text | Should -BeLike "# Our own rules*We do things our way.*moduleforge:start*moduleforge:end*"
        $text | Should -Not -Match "(?<!`r)`n" -Because 'the file had CRLF line endings, and keeps them'
    }

    It 'Should replace the whole file with -Force' {
        $root = & $newProject 'force'
        [IO.File]::WriteAllText((Join-Path $root 'CONVENTIONS.md'), "# Our own rules`n")
        (Add-MFConventions -ModulePath $root -Force).Where({ $_.Path -eq 'CONVENTIONS.md' }).Action | Should -Be 'Replaced'
        (& $textOf $root 'CONVENTIONS.md').Contains('# Conventions for ConventionModule') | Should -BeTrue
    }

    It 'Should write ModuleForge''s text beside the project''s own with -WriteNew, changing nothing in it' {
        $root = & $newProject 'writeNew'
        $null = Add-MFConventions -ModulePath $root
        $path = Join-Path $root 'CONVENTIONS.md'
        $latest = & $textOf $root 'CONVENTIONS.md'
        [IO.File]::WriteAllText($path, "# Our own rules`r`n`r`n" + $latest.Substring($latest.IndexOf('<!-- moduleforge:start')))
        $before = & $textOf $root 'CONVENTIONS.md'
        $result = Add-MFConventions -ModulePath $root -WriteNew
        $result.Path | Should -Be 'CONVENTIONS.md.new'
        $result.Action | Should -Be 'WroteNewBeside'
        & $textOf $root 'CONVENTIONS.md' | Should -BeExactly $before
        & $textOf $root 'CONVENTIONS.md.new' | Should -BeExactly $latest
    }

    It 'Should write nothing beside it with -WriteNew when the text is already ModuleForge''s' {
        $root = & $newProject 'writeNewSame'
        $null = Add-MFConventions -ModulePath $root
        $path = Join-Path $root 'CONVENTIONS.md'
        [IO.File]::WriteAllText($path, ((& $textOf $root 'CONVENTIONS.md') -replace 'Has conventions', 'An old description' -replace "`n", "`r`n"))
        (Add-MFConventions -ModulePath $root -WriteNew).Action | Should -Be 'Updated' -Because 'only its block was out of date'
        Test-Path -LiteralPath "$path.new" | Should -BeFalse
    }

    It 'Should leave an AGENTS.md the project has, warning when it doesn''t mention CONVENTIONS.md' {
        $root = & $newProject 'ownAgents'
        [IO.File]::WriteAllText((Join-Path $root 'AGENTS.md'), "Be careful.`n")
        $results = @(Add-MFConventions -ModulePath $root -WarningVariable warned -WarningAction SilentlyContinue)
        $results.Path | Should -Not -Contain 'AGENTS.md'
        (& $textOf $root 'AGENTS.md') | Should -Be "Be careful.`n"
        "$warned" | Should -BeLike "*AGENTS.md*doesn't mention CONVENTIONS.md*"
    }

    It 'Should change nothing with -WhatIf' {
        $root = & $newProject 'whatIf'
        $null = Add-MFConventions -ModulePath $root -WhatIf
        Test-Path (Join-Path $root 'CONVENTIONS.md') | Should -BeFalse
        Test-Path (Join-Path $root 'AGENTS.md') | Should -BeFalse
    }

    It 'Should throw without a ModuleForge config' {
        $notProject = Join-Path $TestDrive 'notProject'
        $null = New-Item -ItemType Directory -Path $notProject
        { Add-MFConventions -ModulePath $notProject } | Should -Throw '*No ModuleForge config*'
    }
}

Describe 'Add-MFConventions keeps the file''s encoding' {
    It 'Should keep a UTF-8 byte order mark when it updates the block' {
        $root = & $newProject 'bom'
        $null = Add-MFConventions -ModulePath $root
        $path = Join-Path $root 'CONVENTIONS.md'
        $text = [IO.File]::ReadAllText($path) -replace 'Has conventions', 'An old description'
        [IO.File]::WriteAllText($path, $text, [Text.UTF8Encoding]::new($true))
        (Add-MFConventions -ModulePath $root).Action | Should -Be 'Updated'
        $bytes = [IO.File]::ReadAllBytes($path)
        $bytes[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
        [IO.File]::ReadAllText($path).Contains('Has conventions') | Should -BeTrue
    }
}
