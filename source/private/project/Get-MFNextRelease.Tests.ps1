[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Read-MFProjectConfig.ps1'
        'ConvertTo-MFStartVersion.ps1'
        'ConvertTo-MFSemver.ps1'
        'Get-MFGitVersionTag.ps1'
        'Get-MFGitCommit.ps1'
        'ConvertFrom-MFCommitMessage.ps1'
        'Get-MFChangeLogPrefix.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Get-MFNextRelease'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $startLocation = Get-Location
    #A real repository, as it reads tags and commits with git. Each commit a minute after the last, so none tie
    $repo = Join-Path ([IO.Path]::GetTempPath()) "mfNextRelease-$([guid]::NewGuid().Guid.Substring(0,8))"
    $null = New-Item -ItemType Directory -Path $repo
    Set-Location $repo
    git -c init.defaultBranch=main init --quiet
    git config user.email 'test@example.com'
    git config user.name 'Ada Lovelace'
    git config commit.gpgsign false
    $clock = @{ Time = [datetimeoffset]'2026-01-01T00:00:00+00:00' }
    $commit = {
        param([string]$Subject, [string]$Body)
        $clock.Time = $clock.Time.AddMinutes(1)
        $env:GIT_AUTHOR_DATE = $clock.Time.ToString('o'); $env:GIT_COMMITTER_DATE = $env:GIT_AUTHOR_DATE
        if($Body){ git commit --quiet --allow-empty -m $Subject -m $Body }else{ git commit --quiet --allow-empty -m $Subject }
    }
    Set-Location $startLocation
}

AfterAll{
    Set-Location $startLocation
    Remove-Item env:GIT_AUTHOR_DATE, env:GIT_COMMITTER_DATE -ErrorAction Ignore
    Remove-Item -Path $repo -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFNextRelease, from a real history' {
    It 'Should suggest the first release with no tags yet' {
        Push-Location $repo
        & $commit 'feat: the first thing'
        Pop-Location
        (Get-MFNextRelease -ModulePath $repo).Choice | Should -Be 'Next Prerelease, for the first release, v1.0.0-prev001'
    }

    It 'Should name the first release from the project''s start version, <StartVersion>' -ForEach @(
        @{ StartVersion = 0; Expected = 'v0.0.0-prev001' }
        @{ StartVersion = 4; Expected = 'v4.0.0-prev001' }
        @{ StartVersion = '2.3.0'; Expected = 'v2.3.0-prev001' }
    ) {
        [PSCustomObject]@{ moduleName = 'TestModule'; startVersion = $StartVersion } | Export-Clixml -Path (Join-Path $repo 'moduleForgeConfig.xml')
        try{
            (Get-MFNextRelease -ModulePath $repo).Choice | Should -Be "Next Prerelease, for the first release, $Expected"
        }finally{
            Remove-Item -LiteralPath (Join-Path $repo 'moduleForgeConfig.xml')
        }
    }

    It 'Should suggest a minor series for a feature after a stable release, naming it' {
        Push-Location $repo
        git tag v1.0.0
        & $commit 'fix: a fix'
        & $commit 'feat(Get-Thing): adds -Force'
        & $commit 'feat: groundwork' 'skip-changelog: true'
        Pop-Location
        $next = Get-MFNextRelease -ModulePath $repo
        $next.Choice | Should -Be 'New Prerelease Series: minor'
        $next.Summary | Should -Be 'New Prerelease Series: minor. 1 new feature since v1.0.0'
        $next.Features | Should -HaveCount 1
        $next.Features[0] | Should -BeLike '* feat(Get-Thing): adds -Force'
        $next.LastStable | Should -Be 'v1.0.0'
    }

    It 'Should suggest Promote to Stable for a series with nothing since its latest prerelease' {
        Push-Location $repo
        git tag v1.1.0-prev001
        Pop-Location
        (Get-MFNextRelease -ModulePath $repo).Choice | Should -Be 'Promote to Stable once v1.1.0-prev001 is tested and nothing else is coming for the series, as nothing has landed since it'
    }

    It 'Should carry on a minor series already started, then promote, once something has landed since the prerelease' {
        Push-Location $repo
        & $commit 'fix: a fix in the series'
        Pop-Location
        (Get-MFNextRelease -ModulePath $repo).Choice | Should -Be 'Next Prerelease, carrying on v1.1.0-prev001, then Promote to Stable once it''s tested and nothing else is coming for the series'
    }

    It 'Should suggest a major series for a breaking change in a minor series' {
        Push-Location $repo
        & $commit 'refactor: renames -Path' 'BREAKING CHANGE: -Path is now -LiteralPath'
        Pop-Location
        $next = Get-MFNextRelease -ModulePath $repo
        $next.Choice | Should -Be 'New Prerelease Series: major'
        $next.Breaking[0] | Should -BeLike '* refactor: renames -Path'
    }

    It 'Should throw when git can''t read the history' {
        $notRepo = Join-Path ([IO.Path]::GetTempPath()) "mfNotRepo-$([guid]::NewGuid().Guid.Substring(0,8))"
        $null = New-Item -ItemType Directory -Path $notRepo
        $env:GIT_CEILING_DIRECTORIES = Split-Path $notRepo -Parent
        try{
            { Get-MFNextRelease -ModulePath $notRepo } | Should -Throw '*Unable to read the git tags*'
        }finally{
            Remove-Item env:GIT_CEILING_DIRECTORIES -ErrorAction Ignore
            Remove-Item $notRepo -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Get-MFNextRelease, when nothing goes in the release notes' {
    BeforeAll{
        #The project's changeLogTypes, written to its config for one test, then removed
        $withTypes = {
            param([hashtable]$Types, [scriptblock]$Test)
            [PSCustomObject]@{ moduleName = 'TestModule'; changeLogTypes = $Types } | Export-Clixml -Path (Join-Path $repo 'moduleForgeConfig.xml')
            try{ & $Test }finally{ Remove-Item -LiteralPath (Join-Path $repo 'moduleForgeConfig.xml') }
        }
    }

    It 'Should say no release is needed straight after a stable release' {
        Push-Location $repo
        git tag v2.0.0
        Pop-Location
        $next = Get-MFNextRelease -ModulePath $repo
        $next.Choice | Should -Be 'No release needed, as nothing since v2.0.0 goes in the release notes'
        $next.ReleaseNeeded | Should -BeFalse
    }

    It 'Should say no release is needed for commits the notes leave out: chore, test, skip-changelog, no prefix or an unknown one' {
        Push-Location $repo
        & $commit 'chore: tidy the .gitignore'
        & $commit 'test: more cases'
        & $commit 'fix: groundwork' 'skip-changelog: true'
        & $commit 'update the readme'
        & $commit 'wip: half done'
        Pop-Location
        $next = Get-MFNextRelease -ModulePath $repo
        $next.Choice | Should -Be 'No release needed, as nothing since v2.0.0 goes in the release notes'
        $next.Summary | Should -Be 'No release needed, as nothing since v2.0.0 goes in the release notes. No new features or breaking changes since v2.0.0'
        $next.ReleaseNeeded | Should -BeFalse
    }

    It 'Should follow the project''s changeLogTypes, so a prefix it leaves out doesn''t need a release' {
        Push-Location $repo
        & $commit 'docs: a page on prefixes'
        Pop-Location
        & $withTypes @{ docs = $false } { (Get-MFNextRelease -ModulePath $repo).ReleaseNeeded | Should -BeFalse }
    }

    It 'Should suggest a Next Prerelease once something goes in the notes' {
        $next = Get-MFNextRelease -ModulePath $repo
        $next.Choice | Should -Be 'Next Prerelease'
        $next.ReleaseNeeded | Should -BeTrue
    }

    It 'Should say a series needs no new prerelease for commits the notes leave out, and that promoting needs one first' {
        Push-Location $repo
        git tag v2.0.1-prev001
        & $commit 'chore: bump a pin'
        & $commit 'ci: run on ubuntu-24.04'
        Pop-Location
        $next = Get-MFNextRelease -ModulePath $repo
        $next.Choice | Should -Be 'No new prerelease needed for the release notes, as nothing since v2.0.1-prev001 goes in them. To promote, run a Next Prerelease first, test and inspect, and then promote to stable release so the stable release is built from code that was in a prerelease'
        $next.ReleaseNeeded | Should -BeFalse
    }

    It 'Should count a prefix the project adds to the notes, such as ci' {
        & $withTypes @{ ci = $true } {
            $next = Get-MFNextRelease -ModulePath $repo
            $next.Choice | Should -Be 'Next Prerelease, carrying on v2.0.1-prev001, then Promote to Stable once it''s tested and nothing else is coming for the series'
            $next.ReleaseNeeded | Should -BeTrue
        }
    }

    It 'Should report a release as needed for every other choice' {
        (Get-MFNextRelease -ModulePath $repo).ReleaseNeeded | Should -BeFalse
        Push-Location $repo
        & $commit 'fix: a fix in the series'
        Pop-Location
        (Get-MFNextRelease -ModulePath $repo).ReleaseNeeded | Should -BeTrue
    }
}
