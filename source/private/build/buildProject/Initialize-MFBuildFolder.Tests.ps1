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

    It 'Uses the folder given with -BuildFolder, replacing an earlier build there and leaving the project''s build folder alone' {
        $project = Join-Path $TestDrive 'elsewhere'
        $output = Join-Path $TestDrive 'elsewhereOutput'
        $old = Join-Path $output 'MyModule' -AdditionalChildPath 'MyModule.psm1'
        $null = New-Item -ItemType File -Path $old -Force
        $result = Initialize-MFBuildFolder -ModulePath $project -ModuleName 'MyModule' -BuildFolder $output
        $result | Should -Be (Join-Path $output 'MyModule')
        Test-Path -LiteralPath $old | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $project 'build') | Should -BeFalse
    }

    It 'Refuses to replace a folder in -BuildFolder that isn''t an earlier build: <Case>' -ForEach @(
        @{ Case = 'some other folder'; Files = @('notes.txt') }
        @{ Case = 'the project itself'; Files = @('MyModule.psm1', 'moduleForgeConfig.xml') }
        @{ Case = 'a repository'; Files = @('MyModule.psm1', '.git/HEAD') }
    ) {
        $output = Join-Path $TestDrive ([guid]::NewGuid().Guid)
        foreach($file in $Files){ $null = New-Item -ItemType File -Path (Join-Path $output 'MyModule' -AdditionalChildPath $file) -Force }
        { Initialize-MFBuildFolder -ModulePath $TestDrive -ModuleName 'MyModule' -BuildFolder $output } | Should -Throw "*isn't an earlier build of MyModule*"
        foreach($file in $Files){ Test-Path -LiteralPath (Join-Path $output 'MyModule' -AdditionalChildPath $file) | Should -BeTrue }
    }

    It 'Refuses a module name that points outside the build folder, deleting nothing' {
        $project = Join-Path $TestDrive 'escape'
        $outside = Join-Path $project 'precious.txt'
        $null = New-Item -ItemType File -Path $outside -Force
        { Initialize-MFBuildFolder -ModulePath $project -ModuleName '..' } | Should -Throw "*isn't directly inside the build folder*"
        Test-Path -LiteralPath $outside | Should -BeTrue
    }
}
