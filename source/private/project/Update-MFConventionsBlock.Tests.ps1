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
        'Add-MFConventions.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Update-MFConventionsBlock'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A project with CONVENTIONS.md, its block made stale by a change to the settings it shows
    $newProject = {
        param([string]$Name, [switch]$Stale)
        $root = Join-Path $TestDrive $Name
        $null = New-Item -ItemType Directory -Path (Join-Path $root 'source/functions') -Force
        [PSCustomObject]@{ moduleName = 'BlockModule'; description = 'Before' } | Export-Clixml (Join-Path $root 'moduleForgeConfig.xml')
        $null = Add-MFConventions -ModulePath $root
        if($Stale){ [PSCustomObject]@{ moduleName = 'BlockModule'; description = 'After' } | Export-Clixml (Join-Path $root 'moduleForgeConfig.xml') }
        $root
    }
    $textOf = { param($Root) [IO.File]::ReadAllText((Join-Path $Root 'CONVENTIONS.md')) }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Update-MFConventionsBlock' {
    It 'Should bring a stale block up to date, keeping the rest of the file' {
        $root = & $newProject 'stale' -Stale
        $path = Join-Path $root 'CONVENTIONS.md'
        [IO.File]::WriteAllText($path, "# Our own rules`n`n" + (& $textOf $root))
        $result = Update-MFConventionsBlock -ModulePath $root
        $result.Path | Should -Be 'CONVENTIONS.md'
        $result.Action | Should -Be 'Updated'
        $text = & $textOf $root
        $text.Contains('`BlockModule`: After') | Should -BeTrue
        $text.Contains('`BlockModule`: Before') | Should -BeFalse
        $text | Should -BeLike '# Our own rules*'
    }

    It 'Should keep CRLF line endings and a byte order mark' {
        $root = & $newProject 'crlf' -Stale
        $path = Join-Path $root 'CONVENTIONS.md'
        [IO.File]::WriteAllText($path, ((& $textOf $root) -replace "`r?`n", "`r`n"), [Text.UTF8Encoding]::new($true))
        $null = Update-MFConventionsBlock -ModulePath $root
        $bytes = [IO.File]::ReadAllBytes($path)
        $bytes[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
        (& $textOf $root) | Should -Not -Match "(?<!`r)`n"
    }

    It 'Should do nothing to a block that''s up to date' {
        $root = & $newProject 'current'
        $before = & $textOf $root
        Update-MFConventionsBlock -ModulePath $root | Should -BeNullOrEmpty
        & $textOf $root | Should -BeExactly $before
    }

    It 'Should change nothing with -WhatIf' {
        $root = & $newProject 'whatIf' -Stale
        $before = & $textOf $root
        Update-MFConventionsBlock -ModulePath $root -WhatIf | Should -BeNullOrEmpty
        & $textOf $root | Should -BeExactly $before
    }

    It 'Should leave a CONVENTIONS.md with no ModuleForge block, as it''s all the project''s own' {
        $root = & $newProject 'noBlock'
        [IO.File]::WriteAllText((Join-Path $root 'CONVENTIONS.md'), "# Our own rules`n")
        Update-MFConventionsBlock -ModulePath $root | Should -BeNullOrEmpty
        & $textOf $root | Should -BeExactly "# Our own rules`n"
    }

    It 'Should do nothing without a CONVENTIONS.md' {
        $root = & $newProject 'none'
        Remove-Item -LiteralPath (Join-Path $root 'CONVENTIONS.md')
        Update-MFConventionsBlock -ModulePath $root | Should -BeNullOrEmpty
        Test-Path -LiteralPath (Join-Path $root 'CONVENTIONS.md') | Should -BeFalse
    }
}
