[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Move-MFProjectScript'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $source = Join-Path $TestDrive 'template.ps1'
    [IO.File]::WriteAllText($source, '#new')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Move-MFProjectScript' {
    BeforeEach{
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $old = Join-Path $root 'scripts/Get-Moved.ps1'
        $new = Join-Path $root 'scripts/release-checks/Get-Moved.ps1'
        $null = New-Item -ItemType Directory -Path (Split-Path $old -Parent) -Force
        [IO.File]::WriteAllText($old, '#old')
    }

    It 'Should move <Which>, making its folder' -ForEach @(
        @{ Which = 'an unchanged script, bringing it up to date'; Removable = $true; Expected = '#new' }
        @{ Which = 'a changed one as it is'; Removable = $false; Expected = '#old' }
    ) {
        $template = [PSCustomObject]@{ Path = 'scripts/Get-Moved.ps1'; FullPath = $old; MovedTo = 'scripts/release-checks/Get-Moved.ps1'; Source = $source; Removable = $Removable }
        Move-MFProjectScript -Template $template | Should -Be 'Moved to scripts/release-checks/Get-Moved.ps1'
        $old | Should -Not -Exist
        [IO.File]::ReadAllText($new) | Should -Be $Expected
    }

    It 'Should never overwrite a script that is already there' {
        $null = New-Item -ItemType Directory -Path (Split-Path $new -Parent)
        [IO.File]::WriteAllText($new, '#mine')
        $template = [PSCustomObject]@{ Path = 'scripts/Get-Moved.ps1'; FullPath = $old; MovedTo = 'scripts/release-checks/Get-Moved.ps1'; Source = $source; Removable = $true }
        { Move-MFProjectScript -Template $template } | Should -Throw '*already exists*'
        $old | Should -Exist
        [IO.File]::ReadAllText($new) | Should -Be '#mine'
    }
}
