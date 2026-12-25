[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightRecord'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    . (Join-Path $projectRoot 'tests/fixtures/GitRepoFixture.ps1')
    $repo = New-MFTestGitRepo -History @(@{ Message = 'feat: start'; Files = @{ 'modules/one/a.txt' = 'a' } })
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

AfterAll{
    #git makes its object files read-only, so -Force
    Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue
}
Describe 'Get-MFPreFlightRecord' {
    BeforeAll{
        $path = Get-MFPreFlightRecord -ModulePath $repo -PathOnly
        $null = New-Item -ItemType Directory -Path (Split-Path $path) -Force
        $write = { param([hashtable]$Change = @{}) $record = @{ Format = 1; ModuleForge = '1.7.0'; PowerShell = "$($PSVersionTable.PSVersion)"; Tree = 'aaa' }; foreach($key in $Change.Keys){ $record[$key] = $Change[$key] }; $record | ConvertTo-Json | Set-Content -LiteralPath $path }
    }

    It 'Should read the last pass from the repository''s .git folder' {
        & $write
        (Get-MFPreFlightRecord -ModulePath $repo -ModuleForgeVersion '1.7.0').Tree | Should -Be 'aaa'
        $path.Replace('\', '/') | Should -BeLike '*/.git/moduleforge/preflight.json'
    }

    It 'Should not use one from <Case>' -ForEach @(
        @{ Case = 'another ModuleForge'; Change = @{ ModuleForge = '1.6.0' } }
        @{ Case = 'another PowerShell'; Change = @{ PowerShell = '7.0.0' } }
        @{ Case = 'another format'; Change = @{ Format = 2 } }
    ) {
        & $write $Change
        Get-MFPreFlightRecord -ModulePath $repo -ModuleForgeVersion '1.7.0' | Should -BeNullOrEmpty
    }

    It 'Should give nothing for a file that isn''t JSON' {
        Set-Content -LiteralPath $path -Value '{ cut off'
        Get-MFPreFlightRecord -ModulePath $repo -ModuleForgeVersion '1.7.0' | Should -BeNullOrEmpty
    }

    It 'Should keep one for each project in a repository' {
        (Get-MFPreFlightRecord -ModulePath (Join-Path $repo 'modules/one') -PathOnly).Replace('\', '/') | Should -BeLike '*/.git/moduleforge/preflight-modules-one.json'
    }

    It 'Should give nothing outside a repository' {
        Get-MFPreFlightRecord -ModulePath $TestDrive -PathOnly | Should -BeNullOrEmpty
    }
}
