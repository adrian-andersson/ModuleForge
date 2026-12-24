[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFTemplateHash.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Get-MFMovedScript'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #This ModuleForge has Get-Moved.ps1 in release/. An earlier one had it, and Get-Retired.ps1, at the top
    $source = Join-Path $TestDrive 'template.ps1'
    [IO.File]::WriteAllText($source, '#moved v2')
    $catalog = @([PSCustomObject]@{ Kind = 'Script'; ProjectPath = 'scripts/release-checks/Get-Moved.ps1'; Source = $source })
    $hashOf = { param([string]$Text) $file = Join-Path $TestDrive 'hash.txt'; [IO.File]::WriteAllText($file, $Text); Get-MFTemplateHash -Path $file }
    $history = @{
        'scripts/Get-Moved.ps1'            = @{ (& $hashOf '#moved v1') = '1.6.0', '1.6.1' }
        'scripts/Get-Retired.ps1'          = @{ (& $hashOf '#retired v1') = '1.6.0', '1.6.1' }
        '.github/workflows/pesterTest.yml' = @{ abc = '1.6.0', '1.6.1' }
    }
    $newProject = {
        param([hashtable]$File)
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        foreach($path in $File.Keys)
        {
            $full = Join-Path $root $path
            $null = New-Item -ItemType Directory -Path (Split-Path $full -Parent) -Force
            [IO.File]::WriteAllText($full, $File[$path])
        }
        $root
    }
    $calls = { param([string[]]$Path) foreach($one in $Path){ [PSCustomObject]@{ Path = $one; UsedBy = '.github/workflows/mine.yml' } } }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFMovedScript' {
    It 'Should move an unchanged script a workflow calls at its new path' {
        $root = & $newProject @{ 'scripts/Get-Moved.ps1' = '#moved v1' }
        $result = @(Get-MFMovedScript -ModulePath $root -Catalog $catalog -History $history -Called (& $calls 'scripts/release-checks/Get-Moved.ps1'))
        $result.Count | Should -Be 1
        $result[0].Status | Should -Be 'Moved'
        $result[0].MovedTo | Should -Be 'scripts/release-checks/Get-Moved.ps1'
        $result[0].Source | Should -Be $source
        $result[0].Version | Should -Be '1.6.1'
        $result[0].Removable | Should -BeTrue
    }

    It 'Should move one with changes too, saying they are kept' {
        $root = & $newProject @{ 'scripts/Get-Moved.ps1' = '#mine' }
        $result = Get-MFMovedScript -ModulePath $root -Catalog $catalog -History $history -Called (& $calls 'scripts/release-checks/Get-Moved.ps1')
        $result.Status | Should -Be 'Moved'
        $result.Removable | Should -BeFalse
        $result.Note | Should -BeLike '*keeping your changes'
    }

    It 'Should leave one a workflow still calls at the old path, naming the workflow' {
        $root = & $newProject @{ 'scripts/Get-Moved.ps1' = '#moved v1' }
        $result = Get-MFMovedScript -ModulePath $root -Catalog $catalog -History $history -Called (& $calls 'scripts/Get-Moved.ps1', 'scripts/release-checks/Get-Moved.ps1')
        $result.Status | Should -Be 'Leftover'
        $result.Removable | Should -BeFalse
        $result.Note | Should -BeLike '.github/workflows/mine.yml still calls it here*scripts/release-checks/Get-Moved.ps1*'
    }

    It 'Should offer to delete an unchanged one <Why>' -ForEach @(
        @{ Why = 'nothing calls'; File = @{ 'scripts/Get-Moved.ps1' = '#moved v1' }; Called = @() }
        @{ Why = 'that is already at its new path'; File = @{ 'scripts/Get-Moved.ps1' = '#moved v2'; 'scripts/release-checks/Get-Moved.ps1' = '#moved v2' }; Called = @('scripts/release-checks/Get-Moved.ps1') }
        @{ Why = 'this ModuleForge no longer has'; File = @{ 'scripts/Get-Retired.ps1' = '#retired v1' }; Called = @() }
    ) {
        $result = @(Get-MFMovedScript -ModulePath (& $newProject $File) -Catalog $catalog -History $history -Called @(if($Called){ & $calls $Called }))
        $result.Count | Should -Be 1
        $result[0].Status | Should -Be 'Leftover'
        $result[0].Removable | Should -BeTrue
    }

    It 'Should never offer to delete one with changes' {
        $result = Get-MFMovedScript -ModulePath (& $newProject @{ 'scripts/Get-Retired.ps1' = '#mine' }) -Catalog $catalog -History $history
        $result.Status | Should -Be 'Leftover'
        $result.Removable | Should -BeFalse
        $result.Note | Should -BeLike '*has your changes*'
    }

    It 'Should list nothing for the project''s own scripts, or a script where it should be' {
        $root = & $newProject @{ 'scripts/My-Own.ps1' = '#mine'; 'scripts/mine/Get-Moved.ps1' = '#mine'; 'scripts/release-checks/Get-Moved.ps1' = '#moved v2' }
        Get-MFMovedScript -ModulePath $root -Catalog $catalog -History $history | Should -BeNullOrEmpty
    }
}
