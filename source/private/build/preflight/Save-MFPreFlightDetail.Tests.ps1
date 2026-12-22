[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Save-MFPreFlightDetail'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $folder = Join-Path $TestDrive 'preflight'
    $project = Join-Path $TestDrive 'MyModule'
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Save-MFPreFlightDetail' {
    It 'Should save every finding as JSON, in a folder named for the project, and return its path' {
        $findings = 1..25 | ForEach-Object { [PSCustomObject]@{ Path = "source/a$_.ps1"; Line = $_; Message = "multi`nline" } }
        $path = Save-MFPreFlightDetail -ProjectRoot $project -Step ProjectRules -Finding $findings -Folder $folder
        $path | Should -BeLike (Join-Path $folder 'MyModule-*')
        Split-Path -Path $path -Leaf | Should -Be 'ProjectRules.json'
        $saved = @(Get-Content -LiteralPath $path -Raw | ConvertFrom-Json)
        $saved.Count | Should -Be 25
        $saved[24].Path | Should -Be 'source/a25.ps1'
        $saved[0].Message | Should -Be "multi`nline"
    }

    It 'Should save one finding as a list' {
        $path = Save-MFPreFlightDetail -ProjectRoot $project -Step Lint -Finding @([PSCustomObject]@{ Path = 'a' }) -Folder $folder
        (Get-Content -LiteralPath $path -Raw).TrimStart() | Should -BeLike '`[*'
    }

    It 'Should give the same project the same file, and another folder of the same name its own' {
        $first = Save-MFPreFlightDetail -ProjectRoot $project -Step Audit -Finding @('x') -Folder $folder
        Save-MFPreFlightDetail -ProjectRoot "$project/" -Step Audit -Finding @('y') -Folder $folder | Should -Be $first
        Save-MFPreFlightDetail -ProjectRoot (Join-Path $TestDrive 'other/MyModule') -Step Audit -Finding @('z') -Folder $folder | Should -Not -Be $first
    }

    It 'Should remove the file an earlier run saved, and return nothing, when there are no findings' {
        $path = Save-MFPreFlightDetail -ProjectRoot $project -Step Gone -Finding @('x') -Folder $folder
        Save-MFPreFlightDetail -ProjectRoot $project -Step Gone -Finding @() -Folder $folder | Should -BeNullOrEmpty
        Test-Path -LiteralPath $path | Should -BeFalse
        Save-MFPreFlightDetail -ProjectRoot $project -Step Gone -Finding $null -Folder $folder | Should -BeNullOrEmpty
    }
}
