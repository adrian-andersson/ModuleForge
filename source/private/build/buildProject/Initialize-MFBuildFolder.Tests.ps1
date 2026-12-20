[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Initialize-MFBuildFolder'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Initialize-MFBuildFolder' {
    It 'Creates the build folder and the module folder inside it, and returns the module folder' {
        $project = Join-Path $TestDrive 'fresh'
        $null = New-Item -ItemType Directory -Path $project
        $result = Initialize-MFBuildFolder -ModulePath $project -ModuleName 'MyModule'
        $result | Should -Be (Join-Path $project 'build' -AdditionalChildPath 'MyModule')
        Test-Path -LiteralPath $result -PathType Container | Should -BeTrue
    }

    It 'Empties a module folder left by an earlier build' {
        $project = Join-Path $TestDrive 'rebuilt'
        $old = Join-Path $project 'build' -AdditionalChildPath 'MyModule','old.ps1'
        $null = New-Item -ItemType File -Path $old -Force
        $result = Initialize-MFBuildFolder -ModulePath $project -ModuleName 'MyModule'
        Test-Path -LiteralPath $old | Should -BeFalse
        @(Get-ChildItem -LiteralPath $result -Force).Count | Should -Be 0
    }

    It 'Leaves the rest of the build folder alone' {
        $project = Join-Path $TestDrive 'neighbours'
        $other = Join-Path $project 'build' -AdditionalChildPath 'OtherModule','keep.ps1'
        $null = New-Item -ItemType File -Path $other -Force
        $null = Initialize-MFBuildFolder -ModulePath $project -ModuleName 'MyModule'
        Test-Path -LiteralPath $other | Should -BeTrue
    }

    It 'Refuses a module name that points outside the build folder, deleting nothing' {
        $project = Join-Path $TestDrive 'escape'
        $outside = Join-Path $project 'precious.txt'
        $null = New-Item -ItemType File -Path $outside -Force
        { Initialize-MFBuildFolder -ModulePath $project -ModuleName '..' } | Should -Throw "*isn't directly inside the build folder*"
        Test-Path -LiteralPath $outside | Should -BeTrue
    }
}
