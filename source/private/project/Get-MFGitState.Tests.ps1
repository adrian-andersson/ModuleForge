[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    . (join-path -path $projectRoot -childPath 'tests/fixtures/GitRepoFixture.ps1')

    #Load This File
    $functionName = 'Get-MFGitState'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    . (Join-Path $PSScriptRoot 'Get-MFDefaultBranch.ps1')

    #A remote with three commits on main, and a clone of it, so the clone has origin/HEAD and an upstream
    $remote = New-MFTestGitRepo -History @(
        @{ Message = 'feat: one'; Files = @{ 'a.txt' = "a`n"; 'b.txt' = "b`n"; 'c.txt' = "c`n" } }
        @{ Message = 'feat: two' }
        @{ Message = 'feat: three' }
    )
    $clone = Join-Path ([IO.Path]::GetTempPath()) "mfClone-$([guid]::NewGuid().Guid.Substring(0,8))"
    $null = git clone --quiet $remote $clone 2>&1
    Push-Location $clone
    git config user.email 'test@example.invalid'
    git config user.name 'Test'
    git config commit.gpgsign false
    #One commit ahead, and one behind: the remote moves on, and the clone fetches it
    Set-Content -LiteralPath 'ahead.txt' -Value 'ahead'
    git add ahead.txt
    git commit --quiet -m 'feat: ahead'
    Pop-Location
    Push-Location $remote
    git commit --quiet --allow-empty -m 'feat: behind'
    Pop-Location
    git -C $clone fetch --quiet 2>&1 | Out-Null
    #Not committed: one staged, one changed, one staged then changed again, and two new
    Push-Location $clone
    Set-Content -LiteralPath 'a.txt' -Value 'staged'
    git add a.txt
    Set-Content -LiteralPath 'b.txt' -Value 'changed'
    Set-Content -LiteralPath 'c.txt' -Value 'staged'
    git add c.txt
    Set-Content -LiteralPath 'c.txt' -Value 'changed again'
    Set-Content -LiteralPath 'new one.txt' -Value 'new'
    Set-Content -LiteralPath 'new two.txt' -Value 'new'
    Pop-Location

    $state = Get-MFGitState -ModulePath $clone
}

AfterAll{
    Remove-Item -LiteralPath $remote, $clone -Recurse -Force -ErrorAction Ignore
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFGitState' {
    Context 'A clone on its default branch, with work not committed' {
        It 'Should give the branch, the default branch from origin, and that it''s on it' {
            $state.Branch | Should -Be 'main'
            $state.DefaultBranch | Should -Be 'main'
            $state.OnDefaultBranch | Should -BeTrue
        }
        It 'Should give the upstream, and how far ahead of and behind it the branch is' {
            $state.Upstream | Should -Be 'origin/main'
            $state.Ahead | Should -Be 1
            $state.Behind | Should -Be 1
        }
        It 'Should count staged, unstaged and new files, a file staged then changed in both' {
            $state.Staged | Should -Be 2
            $state.Unstaged | Should -Be 2
            $state.Untracked | Should -Be 2
        }
    }

    Context 'Another branch, with no upstream' {
        BeforeAll{
            git -C $clone switch --quiet -c feature 2>&1 | Out-Null
            $feature = Get-MFGitState -ModulePath $clone
        }
        AfterAll{
            git -C $clone switch --quiet main 2>&1 | Out-Null
        }
        It 'Should say it isn''t on the default branch' {
            $feature.Branch | Should -Be 'feature'
            $feature.OnDefaultBranch | Should -BeFalse
        }
        It 'Should give no upstream, and no ahead or behind, rather than 0' {
            $feature.Upstream | Should -BeNullOrEmpty
            $feature.Ahead | Should -BeNullOrEmpty
            $feature.Behind | Should -BeNullOrEmpty
        }
    }

    It 'Should give no branch when HEAD is detached' {
        $detached = New-MFTestGitRepo -History @(@{ Message = 'feat: one' }, @{ Message = 'feat: two' })
        try{
            git -C $detached switch --quiet --detach HEAD~1 2>&1 | Out-Null
            $at = Get-MFGitState -ModulePath $detached
            $at.Branch | Should -BeNullOrEmpty
            $at.OnDefaultBranch | Should -BeFalse
            $at.DefaultBranch | Should -Be 'main'
        }finally{
            Remove-Item -LiteralPath $detached -Recurse -Force -ErrorAction Ignore
        }
    }

    It 'Should take master as the default branch when there''s no origin and no main' {
        $old = New-MFTestGitRepo -History @(@{ Message = 'feat: one'; Branch = 'master' }) -Checkout 'master'
        try{
            git -C $old branch --quiet -D main 2>&1 | Out-Null
            $at = Get-MFGitState -ModulePath $old
            $at.DefaultBranch | Should -Be 'master'
            $at.OnDefaultBranch | Should -BeTrue
            $at.Staged + $at.Unstaged + $at.Untracked | Should -Be 0
        }finally{
            Remove-Item -LiteralPath $old -Recurse -Force -ErrorAction Ignore
        }
    }

    It 'Should throw for a folder that isn''t in a git repository' {
        { Get-MFGitState -ModulePath $TestDrive } | Should -Throw '*isn''t in a git repository*'
    }
}
