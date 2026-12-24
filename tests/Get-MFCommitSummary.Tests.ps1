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
    $scriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/pull-request/Get-MFCommitSummary.ps1'
    . (join-path -path $projectRoot -childPath 'source/private/versioning/Get-MFChangeLogPrefix.ps1')

    #A real repository, outside TestDrive, as git makes its object files read-only
    . (join-path -path $projectRoot -childPath 'tests/fixtures/GitRepoFixture.ps1')
    $repos = [Collections.Generic.List[string]]::new()
    #The project's config, committed on main, as Export-Clixml would write it
    function Get-ConfigFile
    {
        PARAM([hashtable]$Config)
        @{ 'moduleForgeConfig.xml' = [Management.Automation.PSSerializer]::Serialize($Config, 2) }
    }
    function New-SummaryRepo
    {
        PARAM([hashtable]$ChangeLogTypes, [string[]]$Commit = @())
        $config = @{ moduleName = 'Summary' }
        if($ChangeLogTypes){ $config.changeLogTypes = $ChangeLogTypes }
        $history = @(@{ Message = 'chore: start'; Files = Get-ConfigFile $config }) + @($Commit | ForEach-Object { @{ Message = $_; Branch = 'feature' } })
        $root = New-MFTestGitRepo -History $history -Checkout feature
        $repos.Add($root)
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

    It 'leaves a code span in the release notes preview as it was written' {
        $root = New-SummaryRepo -Commit 'feat: takes `Get-Thing <name>`, and returns <int>'
        (Get-Summary $root).Report.Contains('- takes `Get-Thing <name>`, and returns &lt;int&gt;') | Should -BeTrue
    }

    It 'previews each line as the release notes will write it, as ConvertTo-MFChangeLogMarkdown does' {
        . (join-path -path $projectRoot -childPath 'source/private/versioning/ConvertFrom-MFCommitMessage.ps1')
        . (join-path -path $projectRoot -childPath 'source/private/versioning/ConvertTo-MFChangeLogMarkdown.ps1')
        $subjects = @(
            'feat: returns List<string> to @someone'
            'feat: keeps `Get-Thing <name> @splat` as typed, and <b>bold</b> as text'
            'feat: a ```<b>``` run'
            'feat: an escaped \`<i>\` tick'
            'feat: a lone ` before <u>'
            'feat(Get-Thing<T>): scoped, for @here'
            'fix: `one` span <and> `another`'
            'fix: quotes `<!-- buildtest:start -->` and `<!-- buildtest:end -->` in a subject'
        )
        $root = New-SummaryRepo -Commit $subjects
        $report = (Get-Summary $root).Report
        #A marker a commit quotes isn't a second copy of a real one, in the preview or in the table of commits
        $report.Contains('<!-- buildtest') | Should -BeFalse
        $preview = @($report -split "`r?`n" | Where-Object { $_ -match '^\s*- ' })
        #git gives the newest first, which is the order the summary lists them in
        $commits = @($subjects | ForEach-Object { [PSCustomObject]@{ Subject = $_; Body = '' } })
        [array]::Reverse($commits)
        $notes = @(ConvertTo-MFChangeLogMarkdown -Commit $commits -ChangeLogTypes @{ feat = 'New Features'; fix = 'Bug Fixes' } | Where-Object { $_ -match '^\s*- ' })
        $notes.Count | Should -Be 9
        $preview | Should -Be $notes
    }

    It 'names at most -Top commits to check, and says how many more' {
        $root = New-SummaryRepo -Commit 'one', 'two', 'three'
        $report = (Get-Summary $root -Top 2).Report
        $report.Contains('_And 1 more._') | Should -BeTrue
    }

    It 'says when nothing from the branch reaches the release notes' {
        $root = New-SummaryRepo -Commit 'chore: tidy'
        $result = Get-Summary $root
        $result.Report.Contains('Release notes preview') | Should -BeFalse
        $result.Release | Should -Be 'none'
        $result.Report.Contains('✅ **1 commit**, left out of the release notes on purpose') | Should -BeTrue
        $result.Report.Contains("**Situation:** Nothing in this branch reaches the release notes. There's no version tag yet, so this is the first release") | Should -BeTrue -Because $result.Report
        $result.Report.Contains('**Recommend:** nothing for this branch. The next release needs **Next Prerelease**  ') | Should -BeTrue -Because $result.Report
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
        $result.Report.Contains("**Situation:** none of the commits has a prefix this project knows. Not counted: 1 commit with no prefix this project knows, so check it before choosing the release  `n**Recommend:** nothing yet: check the commits listed below first") | Should -BeTrue
    }

    It 'recommends from the commits it can read, and says how many it couldn''t' {
        $clean = (Get-Summary (New-SummaryRepo -Commit 'fix: one')).Report
        $clean.Contains("**Situation:** No new features or breaking changes in this branch. There's no version tag yet, so this is the first release. _If the project has released before, its tags weren't fetched_  `n**Recommend:** **Next Prerelease**  `n**Impact if followed:** no release yet → v1.0.0-prev001") | Should -BeTrue
        $clean.Contains('Not counted') | Should -BeFalse
        $mixed = (Get-Summary (New-SummaryRepo -Commit 'fix: one', 'tidied things', 'feature: other')).Report
        $mixed.Contains("**Situation:** No new features or breaking changes in this branch. There's no version tag yet, so this is the first release. _If the project has released before, its tags weren't fetched_. Not counted: 2 commits with no prefix this project knows, so check them before choosing the release  `n**Recommend:** **Next Prerelease**") | Should -BeTrue
    }

    It 'says what it couldn''t count under a feature, too' {
        $result = Get-Summary (New-SummaryRepo -Commit 'feat: one', 'tidied things')
        $result.Release | Should -Be 'minor'
        $result.Report.Contains("**Situation:** 1 new feature in this branch. There's no version tag yet, so this is the first release. _If the project has released before, its tags weren't fetched_. Not counted: 1 commit with no prefix this project knows, so check it before choosing the release  `n**Recommend:** **Next Prerelease**  `n**Impact if followed:** no release yet → v1.0.0-prev001") | Should -BeTrue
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

    It 'fetches the version tags, which name the Release choice' {
        if($text -match 'fetchDepth: 0'){ $text | Should -Match 'fetchTags: true' }else{ $text | Should -Match 'fetch-depth: 0' }
    }

    It 'posts it as its own comment' {
        $text | Should -Match 'commitSummary'
    }
}

Describe 'Get-MFCommitSummary.ps1 names the Release choice a release now would need' {
    BeforeDiscovery{
        #Main is the base's history, each 'message|tag' tagged. Branch is this branch. After is merged into the base once the branch left it
        $series = @(
            @{ Name = 'a fix after a stable'; Main = @('feat: a|v1.5.1'); Branch = @('fix: b'); Choice = 'Next Prerelease'; Version = '1.5.2-prev001'; Why = 'No new features or breaking changes in this branch. The latest release, v1.5.1, is stable, so this starts a patch series'; Recommend = '**Next Prerelease**'; Impact = 'v1.5.1 → v1.5.2-prev001' }
            @{ Name = 'a feature after a stable'; Main = @('feat: a|v1.5.1'); Branch = @('feat: b'); Choice = 'New Prerelease Series: minor'; Version = '1.6.0-prev001'; Why = '1 new feature in this branch'; Recommend = '**New Prerelease Series: minor**'; Impact = 'v1.5.1 → v1.6.0-prev001' }
            @{ Name = 'a feature in a minor series under way'; Main = @('feat: a|v1.5.1', 'feat: c|v1.6.0-prev002'); Branch = @('feat: b'); Choice = 'Next Prerelease'; Version = '1.6.0-prev003'; Why = '1 new feature in this branch, and 1 new feature already merged since v1.5.1. The v1.6.0 series is already a minor series, which covers that'; Recommend = '**Next Prerelease**, then **Promote to Stable** once it''s tested and nothing else is coming for the series'; Impact = 'v1.6.0-prev002 → v1.6.0-prev003, then → v1.6.0 when promoted' }
            @{ Name = 'a fix in a minor series under way'; Main = @('feat: a|v1.5.1', 'feat: c|v1.6.0-prev002'); Branch = @('fix: b'); Choice = 'Next Prerelease'; Version = '1.6.0-prev003'; Why = 'No new features or breaking changes in this branch, and 1 new feature already merged since v1.5.1. The v1.6.0 series is already a minor series, which covers that'; Recommend = '**Next Prerelease**, then **Promote to Stable** once it''s tested and nothing else is coming for the series'; Impact = 'v1.6.0-prev002 → v1.6.0-prev003, then → v1.6.0 when promoted' }
            @{ Name = 'a fix in a patch series under way'; Main = @('feat: a|v1.5.1', 'fix: c|v1.5.2-prev001'); Branch = @('fix: b'); Choice = 'Next Prerelease'; Version = '1.5.2-prev002'; Why = 'No new features or breaking changes in this branch. The v1.5.2 series is under way'; Recommend = '**Next Prerelease**, then **Promote to Stable** once it''s tested and nothing else is coming for the series'; Impact = 'v1.5.2-prev001 → v1.5.2-prev002, then → v1.5.2 when promoted' }
            @{ Name = 'a feature in a patch series under way'; Main = @('feat: a|v1.5.1', 'fix: c|v1.5.2-prev001'); Branch = @('feat: b'); Choice = 'New Prerelease Series: minor'; Version = '1.6.0-prev001'; Why = '1 new feature in this branch. The v1.5.2 series is a patch series, so it shouldn''t take a new feature'; Recommend = '**New Prerelease Series: minor**'; Impact = 'v1.5.2-prev001 → v1.6.0-prev001' }
            @{ Name = 'a fix in a patch series a feature already reached'; Main = @('feat: a|v2.0.0', 'feat: c|v2.0.1-prev015'); Branch = @('fix: b'); Choice = 'New Prerelease Series: minor'; Version = '2.1.0-prev001'; Why = 'No new features or breaking changes in this branch, and 1 new feature already merged since v2.0.0. The v2.0.1 series is a patch series, so it shouldn''t take a new feature'; Recommend = '**New Prerelease Series: minor**'; Impact = 'v2.0.1-prev015 → v2.1.0-prev001' }
            @{ Name = 'a chore in a patch series a feature already reached'; Main = @('feat: a|v2.0.0', 'feat: c|v2.0.1-prev015'); Branch = @('chore: b'); Choice = 'New Prerelease Series: minor'; Version = '2.1.0-prev001'; Why = 'Nothing in this branch reaches the release notes, and 1 new feature already merged since v2.0.0. The v2.0.1 series is a patch series, so it shouldn''t take a new feature'; Recommend = 'nothing for this branch. The next release needs **New Prerelease Series: minor**'; Impact = 'v2.0.1-prev015 → v2.1.0-prev001' }
            @{ Name = 'a chore in a series under way'; Main = @('feat: a|v1.5.1', 'fix: c|v1.5.2-prev001'); Branch = @('chore: b'); Choice = 'Next Prerelease'; Version = '1.5.2-prev002'; Why = 'Nothing in this branch reaches the release notes. The v1.5.2 series is under way'; Recommend = 'nothing for this branch. The next release needs **Next Prerelease**, then **Promote to Stable** once it''s tested and nothing else is coming for the series'; Impact = 'v1.5.2-prev001 → v1.5.2-prev002, then → v1.5.2 when promoted' }
            @{ Name = 'a breaking change in a minor series under way'; Main = @('feat: a|v1.5.1', 'feat: c|v1.6.0-prev002'); Branch = @('feat!: b'); Choice = 'New Prerelease Series: major'; Version = '2.0.0-prev001'; Why = '1 breaking change in this branch, and 1 new feature already merged since v1.5.1. The v1.6.0 series is a minor series, so it shouldn''t take a breaking change'; Recommend = '**New Prerelease Series: major**'; Impact = 'v1.6.0-prev002 → v2.0.0-prev001' }
            @{ Name = 'a fix before any stable release'; Main = @('feat!: a|v1.0.1-prev044'); Branch = @('fix: b'); Choice = 'Next Prerelease'; Version = '1.0.1-prev045'; Why = 'No new features or breaking changes in this branch, and 1 breaking change already merged so far. The v1.0.1 series is the first, as there''s no stable release yet'; Recommend = '**Next Prerelease**, then **Promote to Stable** once it''s tested and nothing else is coming for the series'; Impact = 'v1.0.1-prev044 → v1.0.1-prev045, then → v1.0.1 when promoted' }
            @{ Name = 'a prerelease label of its own'; Main = @('feat: a|v1.5.1', 'fix: c|v1.5.2-devv004'); Branch = @('fix: b'); Choice = 'Next Prerelease'; Version = '1.5.2-devv005'; Why = 'No new features or breaking changes in this branch. The v1.5.2 series is under way'; Recommend = '**Next Prerelease**, then **Promote to Stable** once it''s tested and nothing else is coming for the series'; Impact = 'v1.5.2-devv004 → v1.5.2-devv005, then → v1.5.2 when promoted' }
        )
    }
    BeforeAll{
        foreach($file in 'ConvertTo-MFSemver','Get-MFGitVersionTag','Get-MFGitCommit','ConvertFrom-MFCommitMessage','ConvertTo-MFStartVersion')
        {
            . (Get-ChildItem -LiteralPath (Join-Path $projectRoot 'source/private') -Recurse -Filter "$file.ps1").FullName
        }
        . (Join-Path $projectRoot 'source/private/project/Get-MFNextRelease.ps1')
        . (Join-Path $projectRoot 'source/private/project/Read-MFProjectConfig.ps1')
        . (Join-Path $projectRoot 'source/functions/versioning/Get-MFNextSemver.ps1')

        function New-SeriesRepo
        {
            PARAM([string[]]$Main, [string[]]$Branch, [string[]]$After = @())
            $history = @(@{ Message = 'chore: start'; Files = Get-ConfigFile @{ moduleName = 'Series' } })
            $history += foreach($entry in $Main){ $message, $tag = $entry -split '\|', 2; @{ Message = $message; Tag = $tag } }
            $history += foreach($message in $Branch){ @{ Message = $message; Branch = 'feature' } }
            $history += foreach($message in $After){ @{ Message = $message; Branch = 'main' } }
            $root = New-MFTestGitRepo -History $history -Checkout feature
            $repos.Add($root)
            $root
        }
    }

    Context '<Name>' -ForEach $series {
        BeforeAll{
            $root = New-SeriesRepo -Main $Main -Branch $Branch
            $result = & $scriptPath -ProjectPath $root -Base main
        }

        It 'names the choice and the version' {
            $result.NextRelease.Choice | Should -Be $Choice
            $result.NextRelease.Version | Should -Be $Version
        }

        It 'says the situation, what it recommends, the version it makes, and how, each on a line of its own' {
            #No Build and Release file here, so How names the choice
            #Two runs, in order, as a numbered list after a blank line
            $how = if($Recommend -like '*Promote to Stable*'){ "run Build and Release:`n`n1. **$Choice**: a prerelease with this branch in it`n2. **Promote to Stable**: once that's tested and nothing else is coming for the series" }else{ "run Build and Release, and choose **$Choice**" }
            $result.Report.Contains("**Situation:** $Why  `n**Recommend:** $Recommend  `n**Impact if followed:** $Impact  `n**How:** $how`n") | Should -BeTrue -Because $result.Report
        }

        It 'agrees with Get-MFNextRelease, as Build and Release will see it once the branch is merged' {
            Push-Location -LiteralPath $root
            try{
                git switch --quiet main
                git merge --quiet --no-ff feature -m 'Merge feature' 2>$null
                #The same Build and Release choice, at the start or, when no prerelease is needed for the notes, as the run to make first
                (Get-MFNextRelease -ModulePath $root).Choice | Should -Match "(^|run a )$([regex]::Escape($Choice))"
                $latest = (Get-MFGitVersionTag)[0].Version
            }finally{
                Pop-Location
            }
            $splat = @{ Version = "$latest"; PreRelease = $true; WarningAction = 'SilentlyContinue' }
            if($Choice -match 'Series: (?<level>\w+)$'){ $splat.Increment = $Matches.level }
            "$(Get-MFNextSemver @splat)" | Should -Be $Version
        }

        It 'leaves the choice and version in a hidden marker, for a workflow or an agent' {
            $result.Report.Contains("<!-- moduleforge:next-release choice=`"$Choice`" version=`"$Version`" -->") | Should -BeTrue
        }
    }

    It 'counts a feature merged into the base since the branch left it, as a release now would hold it' {
        $root = New-SeriesRepo -Main 'feat: a|v1.5.1' -Branch 'fix: b' -After 'feat: merged meanwhile'
        $result = & $scriptPath -ProjectPath $root -Base main
        $result.NextRelease.Choice | Should -Be 'New Prerelease Series: minor'
        $result.NextRelease.Version | Should -Be '1.6.0-prev001'
        $result.Report.Contains("**Situation:** No new features or breaking changes in this branch, and 1 new feature already merged since v1.5.1  `n**Recommend:** **New Prerelease Series: minor**") | Should -BeTrue
    }

    It 'quotes the option to choose, word for word, from <Name>' -ForEach @(
        @{ Name = 'the GitHub template'; Template = 'source/resource/github/workflows/buildandrelease.yml'; Folder = '.github/workflows' }
        @{ Name = 'the Azure DevOps template'; Template = 'source/resource/azureDevOps/pipelines/buildAndRelease.yml'; Folder = '.azuredevops/pipelines' }
    ) {
        $root = New-SeriesRepo -Main 'feat: a|v1.5.1', 'feat: c|v1.6.0-prev002' -Branch 'fix: b'
        $null = New-Item -ItemType Directory -Path (Join-Path $root $Folder) -Force
        Copy-Item -LiteralPath (Join-Path $projectRoot $Template) -Destination (Join-Path $root $Folder)
        $result = & $scriptPath -ProjectPath $root -Base main
        $result.Report.Contains("**How:** run Build and Release:`n`n1. ``Next Prerelease (x.y.z-prevN -> prevN+1, or starts a patch series from stable)``: a prerelease with this branch in it`n2. ``Promote to Stable (rebuilds the last prerelease's commit as x.y.z)``: once that's tested and nothing else is coming for the series`n") | Should -BeTrue -Because $result.Report
        $minor = & $scriptPath -ProjectPath (New-SeriesRepo -Main 'feat: a|v1.5.1' -Branch 'feat: b') -Base main
        $minor.Report.Contains('**How:** run Build and Release, and choose **New Prerelease Series: minor**') | Should -BeTrue -Because 'that project has no Build and Release file'
    }

    It 'quotes a project''s own wording of an option, and skips the ones commented out' {
        $root = New-SeriesRepo -Main 'feat: a|v1.5.1' -Branch 'feat: b'
        $folder = Join-Path $root '.github/workflows'
        $null = New-Item -ItemType Directory -Path $folder -Force
        Set-Content -LiteralPath (Join-Path $folder 'buildandrelease.yml') -Value @(
            '        options:'
            "          #- 'New Prerelease Series: minor (commented out)'"
            "          - 'Next Prerelease (our next one)'"
            "          - 'New Prerelease Series: minor (our new feature series, see the team''s wiki)'"
        )
        $result = & $scriptPath -ProjectPath $root -Base main
        $result.Report.Contains("**How:** run Build and Release, and choose ``New Prerelease Series: minor (our new feature series, see the team's wiki)```n") | Should -BeTrue -Because $result.Report
    }

    It 'gives Promote to Stable''s version only while a series is under way' {
        (& $scriptPath -ProjectPath (New-SeriesRepo -Main 'feat: a|v1.5.1' -Branch 'fix: b') -Base main).NextRelease.PromoteVersion | Should -BeNullOrEmpty
        (& $scriptPath -ProjectPath (New-SeriesRepo -Main 'feat: a|v1.5.1','feat: c|v1.6.0-prev002' -Branch 'fix: b') -Base main).NextRelease.PromoteVersion | Should -Be '1.6.0'
    }
}
