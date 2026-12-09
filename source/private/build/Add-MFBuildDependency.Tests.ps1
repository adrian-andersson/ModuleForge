[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $functionName = 'Add-MFBuildDependency'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A project with a BuildDependencies.psd1 of the given text, written as given, line endings included
    $newProject = {
        #Text is untyped, as [string] would turn $null into an empty file
        param([string]$Name, $Text)
        $path = Join-Path $TestDrive $Name
        $null = New-Item -ItemType Directory -Path $path -Force
        if($null -ne $Text){ [IO.File]::WriteAllText((Join-Path $path 'BuildDependencies.psd1'), $Text) }
        $path
    }
    $pins = @(
        '# Comments stay'
        '@{'
        '    ''Pester'' = @{'
        '        version = ''[6.0.0, 7.0.0)'''
        '        repository = ''PSGallery'''
        '    }'
        '}'
        ''
    )
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Add-MFBuildDependency' {
    It 'Should add the pin, keeping the rest of the file' {
        $project = & $newProject 'add' ($pins -join "`n")
        Add-MFBuildDependency -ModulePath $project -Name 'Microsoft.PowerShell.PlatyPS' -Version '[1.0.3, 2.0.0)' | Should -BeTrue
        $path = Join-Path $project 'BuildDependencies.psd1'
        $data = Import-PowerShellDataFile -LiteralPath $path
        $data['Microsoft.PowerShell.PlatyPS'].version | Should -Be '[1.0.3, 2.0.0)'
        $data['Microsoft.PowerShell.PlatyPS'].repository | Should -Be 'PSGallery'
        $data['Pester'].version | Should -Be '[6.0.0, 7.0.0)'
        $text = [IO.File]::ReadAllText($path)
        $text.StartsWith('# Comments stay') | Should -BeTrue
        $text.Contains("`r") | Should -BeFalse
    }

    It 'Should keep CRLF line endings' {
        $project = & $newProject 'crlf' ($pins -join "`r`n")
        $null = Add-MFBuildDependency -ModulePath $project -Name 'Other' -Version '1.0.0'
        $text = [IO.File]::ReadAllText((Join-Path $project 'BuildDependencies.psd1'))
        ($text -split "`r`n").Count | Should -Be (($text -split "`n").Count)
    }

    It 'Should leave a module already listed as it is' {
        $project = & $newProject 'listed' ($pins -join "`n")
        Add-MFBuildDependency -ModulePath $project -Name 'Pester' -Version '9.9.9' | Should -BeFalse
        (Import-PowerShellDataFile -LiteralPath (Join-Path $project 'BuildDependencies.psd1'))['Pester'].version | Should -Be '[6.0.0, 7.0.0)'
    }

    It 'Should add to an empty file' {
        $project = & $newProject 'empty' "@{`n}`n"
        Add-MFBuildDependency -ModulePath $project -Name 'Other' -Version '1.0.0' | Should -BeTrue
        (Import-PowerShellDataFile -LiteralPath (Join-Path $project 'BuildDependencies.psd1'))['Other'].version | Should -Be '1.0.0'
    }

    It 'Should do nothing without the file' {
        $project = & $newProject 'none' $null
        Add-MFBuildDependency -ModulePath $project -Name 'Other' -Version '1.0.0' | Should -BeFalse
        Test-Path (Join-Path $project 'BuildDependencies.psd1') | Should -BeFalse
    }

    It 'Should warn, and change nothing, when the file can''t be read' {
        $project = & $newProject 'broken' "@{ 'Pester' = @{ version = '1.0.0' "
        Add-MFBuildDependency -ModulePath $project -Name 'Other' -Version '1.0.0' -WarningVariable warned 3>$null | Should -BeFalse
        "$warned" | Should -Match "can't be read"
        [IO.File]::ReadAllText((Join-Path $project 'BuildDependencies.psd1')) | Should -Be "@{ 'Pester' = @{ version = '1.0.0' "
    }

    It 'Should change nothing with -WhatIf' {
        $project = & $newProject 'whatIf' ($pins -join "`n")
        Add-MFBuildDependency -ModulePath $project -Name 'Other' -Version '1.0.0' -WhatIf | Should -BeFalse
        (Import-PowerShellDataFile -LiteralPath (Join-Path $project 'BuildDependencies.psd1')).ContainsKey('Other') | Should -BeFalse
    }
}
