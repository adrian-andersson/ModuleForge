[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFGitReadiness'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #Three folders outside any repository: one left as it is, one with git init, and one with a first commit
    $base = Join-Path ([IO.Path]::GetTempPath()) "mfReady-$([guid]::NewGuid().Guid.Substring(0,8))"
    $plain = Join-Path $base 'plain'
    $empty = Join-Path $base 'empty'
    $started = Join-Path $base 'started'
    $null = New-Item -ItemType Directory -Path $plain, $empty, $started
    foreach($repo in $empty, $started){ git -C $repo -c init.defaultBranch=main init --quiet }
    git -C $started -c user.email='test@example.invalid' -c user.name='Test' -c commit.gpgsign=false commit --quiet --allow-empty -m 'chore: start the project'
}

AfterAll{
    #Git makes its object files read-only, so they're removed here, with -Force
    Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFGitReadiness' {
    It 'Should be Ready, with nothing to do, in a repository with a commit' {
        $ready = Get-MFGitReadiness -ModulePath $started
        $ready.State | Should -Be 'Ready'
        $ready.Reason | Should -BeNullOrEmpty
        $ready.Fix | Should -BeNullOrEmpty
    }

    It 'Should say a folder isn''t in a repository yet, and to run git init and make a first commit' {
        $ready = Get-MFGitReadiness -ModulePath $plain
        $ready.State | Should -Be 'NotARepository'
        $ready.Reason | Should -Be "This project isn't in a git repository yet"
        $ready.Fix | Should -Be "Run git init, then make a first commit: git add -A, then git commit -m 'chore: start the project'"
    }

    It 'Should say a repository has no commits yet, and to make the first' {
        $ready = Get-MFGitReadiness -ModulePath $empty
        $ready.State | Should -Be 'NoCommits'
        $ready.Reason | Should -Be 'This repository has no commits yet'
        $ready.Fix | Should -Be "Make a first commit: git add -A, then git commit -m 'chore: start the project'"
    }

    It 'Should keep git''s own errors off the screen, as it explains them itself' {
        $errors = @(& { Get-MFGitReadiness -ModulePath $plain; Get-MFGitReadiness -ModulePath $empty } 2>&1 | Where-Object { $_ -is [Management.Automation.ErrorRecord] })
        $errors | Should -BeNullOrEmpty
    }

    It 'Should say git is missing when it isn''t on the path' {
        $path = $env:PATH
        try{
            $env:PATH = ''
            $ready = Get-MFGitReadiness -ModulePath $started
        }finally{
            $env:PATH = $path
        }
        $ready.State | Should -Be 'NoGit'
        $ready.Reason | Should -Be "git isn't installed, or isn't on the path"
        $ready.Fix | Should -Be 'Install git, then run git init and make a first commit'
    }
}
