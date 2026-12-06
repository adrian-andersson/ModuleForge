[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Invoke-MFChildPowerShell'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $folder = Join-Path $TestDrive "with 'quote' and space"
    $null = New-Item -ItemType Directory -Path $folder
    $null = New-Item -ItemType File -Path (Join-Path $folder 'marker.txt')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Invoke-MFChildPowerShell' {
    It 'Should return what the script sets $result to, run from the folder given' {
        $result = Invoke-MFChildPowerShell -WorkingDirectory $folder -Script '$result = @{ Name = (Get-ChildItem).Name; Count = 2; List = @(1, 2) }'
        $result.Name | Should -Be 'marker.txt'
        $result.Count | Should -Be 2
        $result.List | Should -Be @(1, 2)
    }

    It 'Should run in a new process' {
        (Invoke-MFChildPowerShell -WorkingDirectory $folder -Script '$result = @{ Id = $PID }').Id | Should -Not -Be $PID
    }

    It 'Should leave the calling session as it was' {
        $null = Invoke-MFChildPowerShell -WorkingDirectory $folder -Script 'function Get-ChildLeak { 1 }; $global:childLeak = 1; $result = 1'
        Get-Command Get-ChildLeak -ErrorAction Ignore | Should -BeNullOrEmpty
        Get-Variable childLeak -Scope Global -ErrorAction Ignore | Should -BeNullOrEmpty
    }

    It 'Should give an Error for a script that throws' {
        (Invoke-MFChildPowerShell -WorkingDirectory $folder -Script 'throw "it broke"').Error | Should -Be 'it broke'
    }

    It 'Should give an Error for a process that ends without a result' {
        (Invoke-MFChildPowerShell -WorkingDirectory $folder -Script 'Write-Output "partial"; exit 3').Error | Should -BeLike '*without a result*partial*'
    }

    It 'Should leave no files behind in the temporary folder' {
        $before = @(Get-ChildItem ([IO.Path]::GetTempPath()) -Filter 'mfChild-*').Count
        $null = Invoke-MFChildPowerShell -WorkingDirectory $folder -Script '$result = 1'
        @(Get-ChildItem ([IO.Path]::GetTempPath()) -Filter 'mfChild-*').Count | Should -Be $before
    }
}
