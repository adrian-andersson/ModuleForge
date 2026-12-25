[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFWorkingTree'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    . (Join-Path $projectRoot 'tests/fixtures/GitRepoFixture.ps1')
    $repo = New-MFTestGitRepo -History @(@{ Message = 'feat: start'; Files = @{ 'one/a.txt' = 'a'; 'two/b.txt' = 'b'; '.gitignore' = "build/`n" } })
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
Describe 'Get-MFWorkingTree' {
    BeforeEach{
        git -C $repo reset -q --hard
        git -C $repo clean -fdxq
    }

    It 'Should be the commit''s own tree when nothing has changed' {
        (Get-MFWorkingTree -ModulePath $repo).Tree | Should -Be (git -C $repo rev-parse 'HEAD^{tree}')
    }

    It 'Should change with <Case>, leaving the project''s own staging as it was' -ForEach @(
        @{ Case = 'an edit'; Path = 'one/a.txt' }
        @{ Case = 'a new file'; Path = 'one/new.txt' }
    ) {
        $before = Get-MFWorkingTree -ModulePath $repo
        Set-Content -LiteralPath (Join-Path $repo $Path) -Value 'changed'
        (Get-MFWorkingTree -ModulePath $repo).Tree | Should -Not -Be $before.Tree
        git -C $repo diff --cached --name-only | Should -BeNullOrEmpty
        $env:GIT_INDEX_FILE | Should -BeNullOrEmpty
    }

    It 'Should be the same once the same files are committed' {
        Set-Content -LiteralPath (Join-Path $repo 'one/new.txt') -Value 'new'
        $before = Get-MFWorkingTree -ModulePath $repo
        git -C $repo add -A 2>$null
        git -C $repo -c user.name=Test -c user.email=test@example.invalid commit -q -m 'feat: new'
        (Get-MFWorkingTree -ModulePath $repo).Tree | Should -Be $before.Tree
    }

    It 'Should leave out ignored files' {
        $before = Get-MFWorkingTree -ModulePath $repo
        $null = New-Item -ItemType File -Path (Join-Path $repo 'build/out.txt') -Force
        (Get-MFWorkingTree -ModulePath $repo).Tree | Should -Be $before.Tree
    }

    It 'Should give a project in a folder of the repository its own part, which another''s change leaves alone' {
        $before = Get-MFWorkingTree -ModulePath (Join-Path $repo 'one')
        Set-Content -LiteralPath (Join-Path $repo 'two/b.txt') -Value 'changed'
        $now = Get-MFWorkingTree -ModulePath (Join-Path $repo 'one')
        $now.Project | Should -Be $before.Project
        $now.Tree | Should -Not -Be $before.Tree
    }

    It 'Should give nothing outside a repository' {
        Get-MFWorkingTree -ModulePath $TestDrive | Should -BeNullOrEmpty
    }
}
