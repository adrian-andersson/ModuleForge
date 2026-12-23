[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFSharedChange'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }

    #A real repository, whose tests each change some files, then put them back
    . (Join-Path $projectRoot 'tests/fixtures/GitRepoFixture.ps1')
    $repo = New-MFTestGitRepo -History @(@{ Message = 'chore: start' })
    $base = git -C $repo rev-parse HEAD
    $files = 'scripts/Invoke-MFPester.ps1', 'PSScriptAnalyzer/ruleset.psd1', 'moduleForgeConfig.xml', 'tests/fixtures/Shared.ps1', 'tests/Thing.Tests.ps1', 'source/functions/Get-Thing.ps1', 'README.md'
    foreach($file in $files){ $null = New-Item -ItemType File -Path (Join-Path $repo $file) -Value 'as it was' -Force }
    git -C $repo add -A 2>$null
    git -C $repo -c user.name=Test -c user.email=test@example.invalid commit -q -m 'chore: files'
    $base = git -C $repo rev-parse HEAD
}

AfterAll{
    #git makes its object files read-only, so -Force
    Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFSharedChange' {
    AfterEach{
        git -C $repo reset -q --hard $base
        git -C $repo clean -fdq
    }

    It 'Should find <File>, changed and not committed' -ForEach @(
        @{ File = 'scripts/Invoke-MFPester.ps1' }
        @{ File = 'PSScriptAnalyzer/ruleset.psd1' }
        @{ File = 'moduleForgeConfig.xml' }
        @{ File = 'tests/fixtures/Shared.ps1' }
    ) {
        Set-Content -Path (Join-Path $repo $File) -Value 'changed'
        Get-MFSharedChange -ModulePath $repo -Since $base | Should -Be $File
    }

    It 'Should find one that was changed in a commit, removed or renamed' {
        Set-Content -Path (Join-Path $repo 'moduleForgeConfig.xml') -Value 'changed'
        git -C $repo -c user.name=Test -c user.email=test@example.invalid commit -q -a -m 'chore: change it'
        Remove-Item -Path (Join-Path $repo 'scripts/Invoke-MFPester.ps1')
        git -C $repo mv tests/fixtures/Shared.ps1 tests/fixtures/Renamed.ps1
        Get-MFSharedChange -ModulePath $repo -Since $base | Sort-Object | Should -Be 'moduleForgeConfig.xml', 'scripts/Invoke-MFPester.ps1', 'tests/fixtures/Shared.ps1'
    }

    It 'Should leave out source, test files and documents, whose own tests are enough' {
        foreach($file in 'source/functions/Get-Thing.ps1', 'tests/Thing.Tests.ps1', 'README.md'){ Set-Content -Path (Join-Path $repo $file) -Value 'changed' }
        Get-MFSharedChange -ModulePath $repo -Since $base | Should -BeNullOrEmpty
    }

    It 'Should leave out a new one, as nothing that was there uses it' {
        foreach($file in 'scripts/New.ps1', 'tests/fixtures/New.ps1'){ Set-Content -Path (Join-Path $repo $file) -Value 'new' }
        git -C $repo add -A 2>$null
        Get-MFSharedChange -ModulePath $repo -Since $base | Should -BeNullOrEmpty
    }

    It 'Should follow the name given for the config file' {
        Set-Content -Path (Join-Path $repo 'README.md') -Value 'changed'
        Get-MFSharedChange -ModulePath $repo -Since $base -ConfigFile 'README.md' | Should -Be 'README.md'
    }
}
