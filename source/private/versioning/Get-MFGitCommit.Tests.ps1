[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Load This File (the function lives alongside this test in source/private)
    $functionName = 'Get-MFGitCommit'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A repository with a merged pull request, squashes from both platforms, and a commit made straight on main
    $repo = Join-Path $TestDrive 'repo'
    $null = New-Item -ItemType Directory -Path $repo
    Push-Location $repo
    git -c init.defaultBranch=main init --quiet
    git config user.email 'test@example.com'
    git config user.name 'Ada Lovelace'
    git config commit.gpgsign false
    git commit --quiet --allow-empty -m 'chore: first commit'
    git tag v1.0.0
    git switch --quiet -c feature/thing
    git commit --quiet --allow-empty -m 'feat(Get-Thing): from the branch' -m 'A body line'
    git -c user.name='Grace Hopper' commit --quiet --allow-empty -m 'fix: also from the branch'
    git switch --quiet main
    git merge --quiet --no-ff feature/thing -m 'Merge pull request #12 from someone/feature/thing'
    git commit --quiet --allow-empty -m 'feat: squashed on GitHub (#13)'
    git commit --quiet --allow-empty -m 'Merged PR 14: fix: squashed in Azure DevOps'
    git commit --quiet --allow-empty -m 'docs: straight on main'
    $commits = @(Get-MFGitCommit -Range 'v1.0.0..HEAD')
    $commitFor = { param($text) $commits | Where-Object { $_.Subject -like "*$text*" } }
}

AfterAll{
    Pop-Location
    #Git makes its object files read-only, which Pester can't clear from TestDrive, so remove the repository here
    Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (get-command $functionName).source | should -BeNullOrEmpty
    }
}

Describe 'Get-MFGitCommit' {
    It 'Should return every commit in the range, newest first, without the merge commit' {
        $commits.Subject | Should -Be @('docs: straight on main','fix: squashed in Azure DevOps','feat: squashed on GitHub','fix: also from the branch','feat(Get-Thing): from the branch')
    }

    It 'Should give the author, the body, and the full and short hash' {
        $commit = & $commitFor 'from the branch'
        $commit = $commit | Where-Object Subject -like 'feat*'
        $commit.Author | Should -Be 'Ada Lovelace'
        $commit.Body | Should -Be 'A body line'
        $commit.Hash | Should -Match '^[0-9a-f]{40}$'
        $commit.Hash | Should -BeLike "$($commit.ShortHash)*"
        (& $commitFor 'also from the branch').Author | Should -Be 'Grace Hopper'
    }

    It 'Should give every commit a merged pull request brought in its number' {
        foreach($commit in $commits | Where-Object Subject -like '*from the branch')
        {
            $commit.PullRequest | Should -Be 12
            $commit.PullRequestSource | Should -Be 'GitHub'
        }
    }

    It 'Should read a GitHub squash, and take the number off the subject' {
        $commit = & $commitFor 'squashed on GitHub'
        $commit.Subject | Should -Be 'feat: squashed on GitHub'
        $commit.PullRequest | Should -Be 13
        $commit.PullRequestSource | Should -Be 'GitHub'
    }

    It 'Should read an Azure DevOps squash, and take Merged PR off the subject' {
        $commit = & $commitFor 'squashed in Azure DevOps'
        $commit.Subject | Should -Be 'fix: squashed in Azure DevOps'
        $commit.PullRequest | Should -Be 14
        $commit.PullRequestSource | Should -Be 'AzureDevOps'
    }

    It 'Should give no pull request to a commit made straight on main' {
        (& $commitFor 'straight on main').PullRequest | Should -BeNullOrEmpty
    }

    It 'Should read everything from HEAD when no range is given' {
        (Get-MFGitCommit).Count | Should -Be ($commits.Count + 1)
    }

    It 'Should keep a name outside ASCII intact' {
        git -c user.name='Zoë Müller' commit --quiet --allow-empty -m 'fix: unicode author'
        (Get-MFGitCommit -Range 'HEAD~1..HEAD').Author | Should -Be 'Zoë Müller'
    }
}

Describe 'Get-MFGitCommit in a repository with no commits yet' {
    BeforeAll{
        $emptyRepo = Join-Path ([IO.Path]::GetTempPath()) "mfNoCommits-$([guid]::NewGuid().Guid.Substring(0,8))"
        $null = New-Item -ItemType Directory -Path $emptyRepo
        git -C $emptyRepo -c init.defaultBranch=main init --quiet
    }

    AfterAll{
        Remove-Item -LiteralPath $emptyRepo -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'Should return nothing, without git''s own error for a HEAD that isn''t there yet' {
        Push-Location $emptyRepo
        try{
            #Everything it writes, errors included, as git's would be among them
            $written = @(Get-MFGitCommit 2>&1)
        }finally{
            Pop-Location
        }
        $written | Should -BeNullOrEmpty
    }
}
