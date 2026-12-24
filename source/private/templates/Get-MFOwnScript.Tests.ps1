BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command 'Get-MFOwnScript').Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFOwnScript' {
    It 'Should list the project''s own scripts with their text, and not ModuleForge''s, the module''s code or a build' {
        foreach($path in 'build.ps1','.github/scripts/deep/a.ps1','tools/b.psm1','scripts/Get-Theirs.ps1','scripts/mine.ps1','scripts/notes.md','source/functions/Get-Code.ps1','build/MyModule/MyModule.psm1')
        {
            $null = New-Item -ItemType File -Path (Join-Path $TestDrive "own/$path") -Value "#$path" -Force
        }
        $result = @(Get-MFOwnScript -ModulePath (Join-Path $TestDrive 'own') -Exclude 'scripts/Get-Theirs.ps1')
        $result.Path | Sort-Object | Should -Be @('.github/scripts/deep/a.ps1', 'build.ps1', 'scripts/mine.ps1', 'tools/b.psm1')
        $result.Where({ $_.Path -eq 'build.ps1' }).Text | Should -Be '#build.ps1'
    }

    It 'Should give nothing, with no error, for a project with none' {
        $null = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'none')
        Get-MFOwnScript -ModulePath (Join-Path $TestDrive 'none') -ErrorAction Stop | Should -BeNullOrEmpty
    }
}
