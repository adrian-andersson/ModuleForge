[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    #Dependencies by filename anywhere under source/, loaded in this order. Throws if a name is missing or found more than once
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Read-MFProjectConfig.ps1'
        'ConvertTo-MFSemver.ps1'
        'Get-MFGitVersionTag.ps1'
        'Get-MFChangeLogPrefix.ps1'
        'Get-MFGitCommit.ps1'
        'ConvertFrom-MFCommitMessage.ps1'
        'ConvertTo-MFChangeLogMarkdown.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Get-MFGitChangeLog'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A new repository in its own folder, which the test then works in
    $newRepository = {
        $path = Join-Path $TestDrive ([guid]::NewGuid().Guid)
        $null = New-Item -ItemType Directory -Path $path
        Set-Location $path
        git -c init.defaultBranch=main init --quiet
        git config user.email 'test@example.com'
        git config user.name 'Ada Lovelace'
        git config commit.gpgsign false
        $path
    }
    #Each commit a minute after the last, as tags are sorted by date and commits made in the same second would tie
    $clock = @{ Time = [datetimeoffset]'2026-01-01T00:00:00+00:00' }
    $commit = {
        param([string]$Subject,[string]$Body)
        $clock.Time = $clock.Time.AddMinutes(1)
        $env:GIT_AUTHOR_DATE = $clock.Time.ToString('o')
        $env:GIT_COMMITTER_DATE = $env:GIT_AUTHOR_DATE
        if($Body){ git commit --quiet --allow-empty -m $Subject -m $Body }else{ git commit --quiet --allow-empty -m $Subject }
    }
    $startLocation = Get-Location
}

AfterAll{
    Set-Location $startLocation
    Remove-Item env:GIT_AUTHOR_DATE,env:GIT_COMMITTER_DATE -ErrorAction Ignore
    #Git makes its object files read-only, which Pester can't clear from TestDrive, so remove the repositories here
    Get-ChildItem -LiteralPath $TestDrive -Directory | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (get-command $functionName).source | should -BeNullOrEmpty
    }
}

Describe 'Get-MFGitChangeLog ranges' {
    BeforeAll{
        $null = & $newRepository
        & $commit 'chore: first commit'
        & $commit 'feat: the first feature'
        git tag v1.0.0
        & $commit 'fix: a fix in the release'
        & $commit 'chore: housekeeping in the release'
        & $commit 'docs: a doc in the release'
        & $commit 'test: a test in the release'
        git tag v1.1.0
        & $commit 'feat: untagged feature'
    }

    It 'Should give the changes between the latest and previous release by default' {
        $result = Get-MFGitChangeLog
        $result | Should -BeLike '# Change Log*'
        $result | Should -BeLike '*## Version: v1.0.0 --> v1.1.0*'
        $result | Should -BeLike '*## Bug Fixes*- a fix in the release*'
        $result | Should -BeLike '*## Documentation Changes*- a doc in the release*'
        $result | Should -Not -BeLike '*the first feature*'
        $result | Should -Not -BeLike '*untagged feature*'
    }

    It 'Should leave out chore: and test: by default' {
        $result = Get-MFGitChangeLog
        $result | Should -Not -BeLike '*housekeeping*'
        $result | Should -Not -BeLike '*a test in the release*'
    }

    It 'Should give the changes since the last tag with -FromLastTag' {
        $result = Get-MFGitChangeLog -FromLastTag
        $result | Should -BeLike '*## New Features*- untagged feature*'
        $result | Should -Not -BeLike '*a fix in the release*'
        $result | Should -Not -BeLike '*Version:*'
    }

    It 'Should give every release with -All, newest first, with the oldest release holding everything before it' {
        $result = Get-MFGitChangeLog -All
        $result | Should -BeLike '*## Version: v1.1.0*### Bug Fixes*- a fix in the release*## Version: v1.0.0*### New Features*- the first feature*'
    }

    It 'Should use the changelog types given' {
        $result = Get-MFGitChangeLog -ChangeLogTypes @{ chore = 'Chores'; test = 'Testing' }
        $result | Should -BeLike '*## Chores*- housekeeping in the release*'
        $result | Should -BeLike '*## Testing*- a test in the release*'
        $result | Should -Not -BeLike '*Bug Fixes*'
    }
}

Describe 'Get-MFGitChangeLog tag order' {
    BeforeAll{
        $null = & $newRepository
        & $commit 'chore: first commit'
        git tag v1.0.0-prev001
        #Near-versions that PowerShell's [semver] reads as newer, but that aren't semantic versions, on the oldest commit:
        #counted, they'd be the newest release, and -FromLastTag would start back here
        git tag v2.0
        git tag v3
        git tag v4.0.0.0
        git tag 05.0.0
        & $commit 'feat: in prev002'
        #Released twice from the same commit, as a rerun does, so both tags carry the same date
        git tag v1.0.0-prev002
        git tag v1.0.0-prev003
        git tag not-a-version
        & $commit 'fix: in prev004'
        git tag v1.0.0-prev004
        & $commit 'fix: since the last release'
    }

    It 'Should order releases by version, even when they tag the same commit' {
        $versions = [regex]::Matches((Get-MFGitChangeLog -All), '(?m)^## Version: (\S+)').ForEach{ $_.Groups[1].Value }
        $versions | Should -Be @('v1.0.0-prev004','v1.0.0-prev003','v1.0.0-prev002','v1.0.0-prev001')
    }

    It 'Should list changes under the first release that had them' {
        Get-MFGitChangeLog -All | Should -BeLike '*## Version: v1.0.0-prev002*### New Features*- in prev002*## Version: v1.0.0-prev001*'
    }

    It 'Should start -FromLastTag at the newest version' {
        $result = Get-MFGitChangeLog -FromLastTag
        $result | Should -BeLike '*- since the last release*'
        $result | Should -Not -BeLike '*in prev004*'
    }

    It 'Should give the latest release by default' {
        Get-MFGitChangeLog | Should -BeLike '*## Version: v1.0.0-prev003 --> v1.0.0-prev004*- in prev004*'
    }

    It 'Should leave out tags that are not versions' {
        Get-MFGitChangeLog -All | Should -Not -BeLike '*not-a-version*'
    }

    It 'Should leave out near-versions that aren''t semantic versions, such as v2.0 and v4.0.0.0' {
        $result = Get-MFGitChangeLog -All
        foreach($tag in 'v2.0','v3','v4.0.0.0','05.0.0'){ $result.Contains("Version: $tag") | Should -BeFalse -Because "$tag isn't a semantic version" }
    }
}

Describe 'Get-MFGitChangeLog ranges' {
    BeforeAll{
        #Two stable releases, with a prerelease series between them and another started after
        $null = & $newRepository
        & $commit 'chore: first commit'
        git tag v1.0.0
        & $commit 'feat: alpha in prev001'
        git tag v1.1.0-prev001
        & $commit 'fix: bravo in prev002'
        git tag v1.1.0-prev002
        & $commit 'feat: charlie in 1.1.0'
        git tag v1.1.0
        & $commit 'feat: delta in 1.2.0-prev001'
        git tag v1.2.0-prev001
        & $commit 'fix: echo not released yet'
        git tag not-a-version
        $has = { param([string]$Result,[string[]]$Expected) foreach($name in 'alpha','bravo','charlie','delta','echo'){ $Result -match "- $name " | Should -Be ($name -in $Expected) -Because "$name should$(if($name -notin $Expected){' not'}) be listed" } }
    }

    It 'Should give everything since the last stable release with -FromLastStable' {
        $result = Get-MFGitChangeLog -FromLastStable
        & $has $result 'delta','echo'
        $result | Should -Not -BeLike '*Version:*'
    }

    It 'Should give a past stable release its whole series with -FromLastStable -ToTag' {
        $result = Get-MFGitChangeLog -FromLastStable -ToTag v1.1.0
        & $has $result 'alpha','bravo','charlie'
        $result | Should -BeLike '*## Version: v1.0.0 --> v1.1.0*'
    }

    It 'Should run from -FromTag to now' {
        $result = Get-MFGitChangeLog -FromTag v1.1.0-prev001
        & $has $result 'bravo','charlie','delta','echo'
        $result | Should -Not -BeLike '*Version:*'
    }

    It 'Should give exactly the range between -FromTag and -ToTag' {
        $result = Get-MFGitChangeLog -FromTag v1.1.0-prev001 -ToTag v1.1.0
        & $has $result 'bravo','charlie'
        $result | Should -BeLike '*## Version: v1.1.0-prev001 --> v1.1.0*'
    }

    It 'Should start -ToTag on its own at the release before it, by version' {
        $result = Get-MFGitChangeLog -ToTag v1.1.0-prev002
        & $has $result 'bravo'
        $result | Should -BeLike '*## Version: v1.1.0-prev001 --> v1.1.0-prev002*'
    }

    It 'Should accept a tag that is not a version with -FromTag' {
        & $has (Get-MFGitChangeLog -FromTag not-a-version) @()
        & $has (Get-MFGitChangeLog -FromTag v1.2.0-prev001 -ToTag not-a-version) 'echo'
    }

    It 'Should throw for a tag that does not exist' {
        { Get-MFGitChangeLog -FromTag v9.9.9 } | Should -Throw "*no tag named v9.9.9*"
        { Get-MFGitChangeLog -ToTag v9.9.9 } | Should -Throw "*no tag named v9.9.9*"
    }

    It 'Should throw for -ToTag on its own when it is not a version, as there is no release before it' {
        { Get-MFGitChangeLog -ToTag not-a-version } | Should -Throw '*-FromTag as well*'
    }

    It 'Should reject <combination>' -ForEach @(
        @{ combination = '-FromTag with -FromLastStable'; splat = @{ FromTag = 'v1.0.0'; FromLastStable = $true } }
        @{ combination = '-ToTag with -FromLastTag'; splat = @{ ToTag = 'v1.1.0'; FromLastTag = $true } }
        @{ combination = '-ToTag with -All'; splat = @{ ToTag = 'v1.1.0'; All = $true } }
    ) {
        { Get-MFGitChangeLog @splat } | Should -Throw '*Parameter set cannot be resolved*'
    }
}

Describe 'Get-MFGitChangeLog -FromLastStable before any stable release' {
    It 'Should give everything' {
        $null = & $newRepository
        & $commit 'feat: first feature'
        git tag v1.0.0-prev001
        & $commit 'fix: first fix'
        $result = Get-MFGitChangeLog -FromLastStable
        $result | Should -BeLike '*- first feature*'
        $result | Should -BeLike '*- first fix*'
    }
}

Describe 'Get-MFGitChangeLog with one tag or none' {
    It 'Should give every commit when there is a single tag' {
        $null = & $newRepository
        & $commit 'feat: a feature'
        git tag v1.0.0
        & $commit 'fix: after the tag'
        $result = Get-MFGitChangeLog
        $result | Should -BeLike '*- a feature*'
        $result | Should -BeLike '*- after the tag*'
    }

    It 'Should say so when there is nothing for the changelog' {
        $null = & $newRepository
        & $commit 'chore: housekeeping'
        & $commit 'test: more tests'
        Get-MFGitChangeLog | Should -Be '# No relevant commit messages to convert to changelog'
    }

    It 'Should say so when -All finds nothing for the changelog in any release' {
        $null = & $newRepository
        & $commit 'chore: housekeeping'
        git tag v1.0.0
        & $commit 'chore: more housekeeping'
        git tag v1.0.1
        Get-MFGitChangeLog -All | Should -Be '# No relevant commit messages to convert to changelog'
    }
}

Describe 'Get-MFGitChangeLog commit messages' {
    BeforeAll{
        $null = & $newRepository
        & $commit 'chore: first commit'
        git tag v1.0.0
        & $commit 'fix: bad path: C:\temp'
        & $commit 'feat: add options: one, two: three'
        & $commit 'feat(Get-Thing)!: output is now an object'
        & $commit 'refactor: rename -Path' 'BREAKING CHANGE: -Path is now -LiteralPath'
        & $commit 'feat(Get-Thing): add -Force'
        & $commit 'feat: not for the changelog' 'skip-changelog: true'
        $result = Get-MFGitChangeLog -FromLastTag
    }

    It 'Should keep the full description, colons and all' {
        $result | Should -BeLike '*- add options: one, two: three*'
        $result | Should -BeLike '*- bad path: C:\temp*'
    }

    It 'Should put Breaking Changes first, from ! or a BREAKING CHANGE line' {
        $result | Should -BeLike "*# Change Log*## Breaking Changes`n`n- rename -Path`n- Get-Thing`n  - output is now an object*## New Features*"
    }

    It 'Should group commits under their scope' {
        $result | Should -BeLike "*## New Features`n`n- add options: one, two: three`n- Get-Thing`n  - add -Force*"
    }

    It 'Should leave out a commit with skip-changelog: true' {
        $result | Should -Not -BeLike '*not for the changelog*'
    }
}

Describe 'Get-MFGitChangeLog attribution' {
    BeforeAll{
        $repository = & $newRepository
        & $commit 'chore: first commit'
        git tag v1.0.0
        git switch --quiet -c feature/thing
        & $commit 'feat(Get-Thing): from a pull request'
        git switch --quiet main
        git merge --quiet --no-ff feature/thing -m 'Merge pull request #12 from someone/feature/thing'
        & $commit 'fix: straight on main'
        $configPath = Join-Path $repository 'moduleForgeConfig.xml'
        $writeConfig = { param([hashtable]$Settings) [PSCustomObject]$Settings | Export-Clixml -Path $configPath }
    }

    AfterEach{
        Remove-Item $configPath -ErrorAction Ignore
    }

    It 'Should not add attribution when the project has no config' {
        Get-MFGitChangeLog -FromLastTag | Should -Not -BeLike '*by:*'
    }

    It 'Should not add attribution when the config leaves it off' {
        & $writeConfig @{ moduleName = 'Test'; projectUri = 'https://github.com/owner/repo' }
        Get-MFGitChangeLog -FromLastTag | Should -Not -BeLike '*by:*'
    }

    It 'Should add linked attribution when the config turns it on' {
        & $writeConfig @{ moduleName = 'Test'; changelogAttribution = $true; projectUri = 'https://github.com/owner/repo' }
        $result = Get-MFGitChangeLog -FromLastTag
        $result.Contains("- Get-Thing`n  - from a pull request _[by: Ada Lovelace in: [#12](https://github.com/owner/repo/pull/12)]_") | Should -BeTrue
        $result | Should -Match '- straight on main _\[by: Ada Lovelace in: \[[0-9a-f]{7}\]\(https://github\.com/owner/repo/commit/[0-9a-f]{40}\)\]_'
    }

    It 'Should let -Attribution:$false turn the config off' {
        & $writeConfig @{ moduleName = 'Test'; changelogAttribution = $true; projectUri = 'https://github.com/owner/repo' }
        Get-MFGitChangeLog -FromLastTag -Attribution:$false | Should -Not -BeLike '*by:*'
    }

    It 'Should let -Attribution and -ProjectUri work without a config' {
        Get-MFGitChangeLog -FromLastTag -Attribution -ProjectUri 'https://dev.azure.com/org/project/_git/repo' | Should -BeLike '*pull request _`[by: Ada Lovelace in: `[!12`](https://dev.azure.com/org/project/_git/repo/pullrequest/12)`]_*'
    }
}

Describe 'Get-MFGitChangeLog prefixes from the project' {
    BeforeAll{
        $repository = & $newRepository
        & $commit 'chore: first commit'
        git tag v1.0.0
        & $commit 'feat: a feature'
        & $commit 'docs: a doc'
        & $commit 'ci: a pipeline change'
        & $commit 'security: a security fix'
        & $commit 'chore: housekeeping'
        $configPath = Join-Path $repository 'moduleForgeConfig.xml'
        $writeConfig = { param([hashtable]$Settings) [PSCustomObject]$Settings | Export-Clixml -Path $configPath }
    }

    AfterEach{
        Remove-Item $configPath -ErrorAction Ignore
    }

    It 'Should use the defaults when the project has no config' {
        $result = Get-MFGitChangeLog -FromLastTag
        $result | Should -BeLike '*## New Features*- a feature*## Documentation Changes*- a doc*'
        $result | Should -Not -BeLike '*pipeline change*'
        $result | Should -Not -BeLike '*security fix*'
        $result | Should -Not -BeLike '*housekeeping*'
    }

    It 'Should use the defaults when the config has no changeLogTypes' {
        & $writeConfig @{ moduleName = 'Test' }
        $result = Get-MFGitChangeLog -FromLastTag
        $result | Should -BeLike '*- a doc*'
        $result | Should -Not -BeLike '*pipeline change*'
    }

    It 'Should apply the project''s changes over the defaults' {
        & $writeConfig @{ moduleName = 'Test'; changeLogTypes = @{ ci = $true; docs = $false; security = 'Security Fixes' } }
        $result = Get-MFGitChangeLog -FromLastTag
        $result | Should -BeLike '*## New Features*- a feature*'
        $result | Should -BeLike '*## CI and Pipeline Changes*- a pipeline change*'
        $result | Should -BeLike '*## Security Fixes*- a security fix*'
        $result | Should -Not -BeLike '*- a doc*'
        $result | Should -Not -BeLike '*housekeeping*'
    }

    It 'Should let -ChangeLogTypes replace the defaults and the project''s changes' {
        & $writeConfig @{ moduleName = 'Test'; changeLogTypes = @{ ci = $true } }
        $result = Get-MFGitChangeLog -FromLastTag -ChangeLogTypes @{ chore = 'Chores' }
        $result | Should -BeLike '*## Chores*- housekeeping*'
        $result | Should -Not -BeLike '*a feature*'
        $result | Should -Not -BeLike '*pipeline change*'
    }

    It 'Should still read the project''s attribution when -ChangeLogTypes is given' {
        & $writeConfig @{ moduleName = 'Test'; changelogAttribution = $true; projectUri = 'https://github.com/owner/repo' }
        Get-MFGitChangeLog -FromLastTag -ChangeLogTypes @{ feat = 'New Features' } | Should -BeLike '*a feature _`[by: Ada Lovelace*'
    }

    It 'Should warn, and use what it can, when a change can''t be applied' {
        & $writeConfig @{ moduleName = 'Test'; changeLogTypes = @{ security = $true; ci = $true } }
        #The warning comes from Get-MFChangeLogPrefix, which -WarningVariable doesn't collect, so read the stream.
        #-WarningAction Continue, as this file silences warnings, and the helper inherits that
        $output = @(Get-MFGitChangeLog -FromLastTag -WarningAction Continue 3>&1)
        $warnings = $output.Where{ $_ -is [Management.Automation.WarningRecord] }
        $result = $output.Where{ $_ -isnot [Management.Automation.WarningRecord] } -join "`n"
        "$warnings" | Should -BeLike "*isn't a known prefix*"
        $result | Should -BeLike '*- a pipeline change*'
        $result | Should -Not -BeLike '*security fix*'
    }

    It 'Should warn, and use the defaults, when changeLogTypes isn''t a hashtable' {
        & $writeConfig @{ moduleName = 'Test'; changeLogTypes = 'ci' }
        $result = Get-MFGitChangeLog -FromLastTag -WarningVariable warnings -WarningAction SilentlyContinue
        "$warnings" | Should -BeLike '*should be a hashtable*'
        $result | Should -BeLike '*- a doc*'
        $result | Should -Not -BeLike '*pipeline change*'
    }
}
