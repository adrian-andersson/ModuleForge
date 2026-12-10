# NOTE: This lives in the dedicated /tests folder as the script under test is a resource template,
# and neither source/resource nor its tests are discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    $workflows = @(
        @{ Name = 'GitHub template'; Path = 'source/resource/github/workflows/scriptAnalyzerLintReport.yml' }
        @{ Name = 'Azure DevOps template'; Path = 'source/resource/azureDevOps/pipelines/scriptAnalyzerLintReport.yml' }
        @{ Name = 'ModuleForge''s own'; Path = '.github/workflows/scriptAnalyzerLintReport.yml' }
    )
}

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/Get-MFCommitSummary.ps1'
    . (join-path -path $projectRoot -childPath 'source/private/versioning/Get-MFChangeLogPrefix.ps1')

    #A real repository, outside TestDrive, as git makes its object files read-only
    $repos = [Collections.Generic.List[string]]::new()
    function New-SummaryRepo
    {
        PARAM([hashtable]$ChangeLogTypes, [string[]]$Commit = @())
        $root = join-path -path ([IO.Path]::GetTempPath()) -childPath "mfsummary-$([guid]::NewGuid().Guid.Substring(0,8))"
        $null = New-Item -ItemType Directory -Path $root
        $repos.Add($root)
        $config = @{ moduleName = 'Summary' }
        if($ChangeLogTypes){ $config.changeLogTypes = $ChangeLogTypes }
        $config | Export-Clixml -LiteralPath (join-path $root 'moduleForgeConfig.xml')
        Push-Location -LiteralPath $root
        try{
            git init --quiet --initial-branch=main 2>$null
            git config user.email 'test@example.invalid'
            git config user.name 'Test'
            git add -A
            git commit --quiet -m 'chore: start'
            git switch --quiet -c feature
            $n = 0
            foreach($message in $Commit)
            {
                $n++
                Set-Content -LiteralPath (join-path $root "file$n.txt") -Value $n
                git add -A
                git commit --quiet -m $message
            }
        }finally{
            Pop-Location
        }
        $root
    }
    function Get-Summary
    {
        PARAM([string]$Root, [int]$Top = 20)
        & $scriptPath -ProjectPath $Root -Base main -Top $Top
    }
}

AfterAll{
    foreach($repo in $repos){ Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue }
}

Describe 'Get-MFCommitSummary.ps1' {

    It 'agrees with Get-MFChangeLogPrefix on every default prefix, its heading, and whether it is listed' {
        $defaults = @(Get-MFChangeLogPrefix)
        $root = New-SummaryRepo -Commit @($defaults | ForEach-Object { "$($_.Prefix): a change" })
        $report = (Get-Summary $root).Report
        foreach($row in $defaults)
        {
            $expected = if($row.Included){ "| ``$($row.Prefix)`` | 1 | Yes, under $($row.Heading) |" }else{ "| ``$($row.Prefix)`` | 1 | No, on purpose |" }
            $report.Contains($expected) | Should -BeTrue -Because "$($row.Prefix) should read $expected"
        }
    }

    It 'only counts the commits since the branch left the base' {
        $root = New-SummaryRepo -Commit 'feat: one', 'fix: two'
        $result = Get-Summary $root
        $result.Commits | Should -Be 2
        $result.Counts.Listed | Should -Be 2
        $result.Release | Should -Be 'minor'
    }

    It 'names each commit with no prefix the project knows, to check, and warns' {
        $root = New-SummaryRepo -Commit 'feat: one', 'tidied things', 'wip: halfway'
        $result = Get-Summary $root
        $result.Counts.NoPrefix | Should -Be 1
        $result.Counts.UnknownPrefix | Should -Be 1
        $result.LeftOut.Count | Should -Be 2
        $result.Report.Contains('⚠️ **2 commits of 3 would be left out of the release notes, with no prefix this project knows**') | Should -BeTrue
        $result.Report.Contains('| ⚠️ No prefix | 1 | No, check it |') | Should -BeTrue
        $result.Report.Contains("| ⚠️ A prefix this project doesn't know | 1 | No, check it |") | Should -BeTrue
        $result.Report.Contains('| tidied things |') | Should -BeTrue
        $result.Report.Contains('| wip: halfway |') | Should -BeTrue
    }

    It 'lists a breaking change at the top of the notes, whatever its prefix, and calls for a major' {
        $root = New-SummaryRepo -Commit 'feat: new thing', 'chore!: drop the old thing', "fix: other`n`nBREAKING CHANGE: it's different"
        $result = Get-Summary $root
        $result.Counts.Breaking | Should -Be 2
        $result.Release | Should -Be 'major'
        $result.Report.Contains('| ⚠️ Breaking changes | 2 | Yes, at the top |') | Should -BeTrue
        $result.Report.IndexOf('#### Breaking Changes') | Should -BeLessThan $result.Report.IndexOf('#### New Features')
        $result.Report.Contains('- drop the old thing') | Should -BeTrue
    }

    It 'leaves out a skip-changelog commit on purpose' {
        $root = New-SummaryRepo -Commit 'fix: one', "fix: two`n`nskip-changelog: true"
        $result = Get-Summary $root
        $result.Counts.Skipped | Should -Be 1
        $result.Counts.Listed | Should -Be 1
        $result.Release | Should -Be 'patch'
        $result.Report.Contains('| `skip-changelog: true` | 1 | No, on purpose |') | Should -BeTrue
        $result.Report.Contains('- two') | Should -BeFalse
    }

    It 'reads past a squash marker, as the changelog does' {
        $root = New-SummaryRepo -Commit 'feat: squashed on GitHub (#12)', 'Merged PR 34: fix: squashed on Azure DevOps'
        $result = Get-Summary $root
        $result.Counts.Listed | Should -Be 2
        $result.Report.Contains('- squashed on GitHub') | Should -BeTrue
        $result.Report.Contains('(#12)') | Should -BeFalse
        $result.Report.Contains('- squashed on Azure DevOps') | Should -BeTrue
    }

    It 'groups commits with a scope under it, after those without' {
        $root = New-SummaryRepo -Commit 'feat(Get-Thing): adds -Force', 'feat: a plain one'
        $report = (Get-Summary $root).Report
        $report.Contains("- a plain one`n- Get-Thing`n  - adds -Force") | Should -BeTrue
    }

    It 'follows the project''s changeLogTypes' {
        $root = New-SummaryRepo -ChangeLogTypes @{ ci = $true; docs = $false; security = 'Security Fixes' } -Commit 'ci: one', 'docs: two', 'security: three'
        $result = Get-Summary $root
        $result.Counts.UnknownPrefix | Should -Be 0
        $result.Report.Contains('| `ci` | 1 | Yes, under CI and Pipeline Changes |') | Should -BeTrue
        $result.Report.Contains('| `docs` | 1 | No, on purpose |') | Should -BeTrue
        $result.Report.Contains('| `security` | 1 | Yes, under Security Fixes |') | Should -BeTrue
        $result.Report.Contains('#### Security Fixes') | Should -BeTrue
    }

    It 'keeps commit text from adding HTML, breaking a table or mentioning anyone' {
        $root = New-SummaryRepo -Commit 'no prefix <img src=x> | @someone', 'feat: <b>bold</b> for @someone'
        $report = (Get-Summary $root).Report
        $report.Contains('<img') | Should -BeFalse
        $report.Contains('<b>') | Should -BeFalse
        $report.Contains('\|') | Should -BeTrue
        $report.Contains('@someone') | Should -BeFalse
    }

    It 'names at most -Top commits to check, and says how many more' {
        $root = New-SummaryRepo -Commit 'one', 'two', 'three'
        $report = (Get-Summary $root -Top 2).Report
        $report.Contains('_And 1 more._') | Should -BeTrue
    }

    It 'says when nothing from the branch reaches the release notes' {
        $root = New-SummaryRepo -Commit 'chore: tidy'
        $result = Get-Summary $root
        $result.Report.Contains('_Nothing from this branch will be in the release notes._') | Should -BeTrue
        $result.Report.Contains('Release notes preview') | Should -BeFalse
        $result.Release | Should -Be 'none'
        $result.Report.Contains('✅ **1 commit**, left out of the release notes on purpose') | Should -BeTrue
        $result.Report.Contains('it needs no release of its own') | Should -BeTrue
    }

    It 'says how the commits are split, and reads right for one commit' {
        $one = (Get-Summary (New-SummaryRepo -Commit 'fix: one')).Report
        $one.Contains('✅ **1 commit**, in the release notes') | Should -BeTrue
        $two = (Get-Summary (New-SummaryRepo -Commit 'fix: one', 'fix: two')).Report
        $two.Contains('✅ **2 commits**, each in the release notes') | Should -BeTrue
        $mixed = (Get-Summary (New-SummaryRepo -Commit 'fix: one', 'chore: two', "fix: three`n`nskip-changelog: true")).Report
        $mixed.Contains('✅ **3 commits**, 1 in the release notes, 2 left out on purpose') | Should -BeTrue
    }

    It 'still calls for a release when a commit has no prefix the project knows, as it may be a change' {
        $result = Get-Summary (New-SummaryRepo -Commit 'tidied things')
        $result.Release | Should -Be 'patch'
        $result.Report.Contains('**Release:** none of the commits has a prefix this project knows, so it can''t recommend one. Not counted: 1 commit with no prefix this project knows, so check it before choosing the release') | Should -BeTrue
    }

    It 'recommends a patch only from the commits it can read, and says how many it couldn''t' {
        $clean = (Get-Summary (New-SummaryRepo -Commit 'fix: one')).Report
        $clean.Contains('**Release:** no new features or breaking changes, so a patch is recommended') | Should -BeTrue
        $clean.Contains('Not counted') | Should -BeFalse
        $mixed = (Get-Summary (New-SummaryRepo -Commit 'fix: one', 'tidied things', 'feature: other')).Report
        $mixed.Contains('**Release:** no new features or breaking changes in the 1 commit with a prefix this project knows, so a patch is recommended. Not counted: 2 commits with no prefix this project knows, so check them before choosing the release') | Should -BeTrue
    }

    It 'says what it couldn''t count under a feature, too' {
        $result = Get-Summary (New-SummaryRepo -Commit 'feat: one', 'tidied things')
        $result.Release | Should -Be 'minor'
        $result.Report.Contains('**Release:** 1 new feature, so the next release is at least a new minor version. Not counted: 1 commit with no prefix this project knows, so check it before choosing the release') | Should -BeTrue
    }

    It 'says there are no commits when the branch has none' {
        $root = New-SummaryRepo
        $result = Get-Summary $root
        $result.Commits | Should -Be 0
        $result.Release | Should -Be 'none'
        $result.Report.Contains('**No commits**') | Should -BeTrue
    }

    It 'fails clearly when it can''t find where the branch left the base' {
        $root = New-SummaryRepo -Commit 'feat: one'
        { & $scriptPath -ProjectPath $root -Base 'origin/nothing' } | Should -Throw '*fetch-depth: 0*'
    }

    It 'saves the report to -ReportPath' {
        $root = New-SummaryRepo -Commit 'feat: one'
        $path = Join-Path $TestDrive 'summary.md'
        $null = & $scriptPath -ProjectPath $root -Base main -ReportPath $path
        (Get-Content -LiteralPath $path -Raw).Contains('### 📝 Commit Summary') | Should -BeTrue
    }
}

Describe 'The <Name> lint workflow' -ForEach $workflows {
    BeforeAll{
        $text = Get-Content -LiteralPath (Join-Path $projectRoot $Path) -Raw
    }

    It 'runs the commit summary on the full history' {
        $text | Should -Match 'Get-MFCommitSummary\.ps1'
        $text | Should -Match '(fetch-depth: 0|fetchDepth: 0)'
    }

    It 'posts it as its own comment' {
        $text | Should -Match 'commitSummary'
    }
}
