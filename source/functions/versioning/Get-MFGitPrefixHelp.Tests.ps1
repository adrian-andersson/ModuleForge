[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    #The help describes this function, so the tests check one against the other
    . $PSCommandPath.Replace('Get-MFGitPrefixHelp.Tests.ps1','Get-MFGitChangeLog.ps1')
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #Dependencies by filename anywhere under source/, loaded in this order. Throws if a name is missing or found more than once
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ConvertTo-MFSemver.ps1'
        'Get-MFGitVersionTag.ps1'
        'Get-MFGitCommit.ps1'
        'ConvertTo-MFChangeLogMarkdown.ps1'
    )
    $dependencies.ForEach{ . $_ }

}

Describe 'Get-MFGitPrefixHelp output' {
    BeforeAll{
        $help = Get-MFGitPrefixHelp
        $lines = $help -split "`n"
    }

    It 'Should return a single string' {
        $help | Should -BeOfType [string]
        @($help).Count | Should -Be 1
    }

    It 'Should link to the full guide' {
        $help | Should -Match ([regex]::Escape('https://adrian-andersson.github.io/ModuleForge/commit-prefixes.html'))
    }

    It 'Should fit in 80 columns, apart from the guide link' {
        $tooWide = $lines.where{$_.Length -gt 80 -and $_ -notlike 'Full guide:*'}
        $tooWide | Should -BeNullOrEmpty
    }

    It 'Should only contain ASCII' {
        $help | Should -Not -Match '[^\x00-\x7F]'
    }

    It 'Should include the <heading> section by default' -ForEach @(
        @{heading = 'FORMAT'}
        @{heading = 'PREFIXES'}
        @{heading = 'EXAMPLES'}
        @{heading = 'RELEASE'}
        @{heading = 'GOTCHAS'}
    ) {
        $lines | Should -Contain $heading
    }
}

Describe 'Get-MFGitPrefixHelp -Section' {
    It 'Should only return the requested section' {
        $result = Get-MFGitPrefixHelp -Section Gotchas
        $result | Should -MatchExactly 'GOTCHAS'
        $result | Should -Not -MatchExactly 'EXAMPLES'
        $result | Should -Not -MatchExactly 'PREFIXES'
    }

    It 'Should keep the guide link on a single section' {
        Get-MFGitPrefixHelp -Section Format | Should -Match 'Full guide:'
    }

    It 'Should still accept Increments, the old name for Release' {
        $result = Get-MFGitPrefixHelp -Section Increments
        $result | Should -MatchExactly 'RELEASE'
        $result | Should -Not -MatchExactly 'GOTCHAS'
    }

    It 'Should use the Build and Release choices in the Release section' {
        $result = Get-MFGitPrefixHelp -Section Release
        foreach($choice in 'Next Prerelease','New Prerelease Series: minor','New Prerelease Series: major','Promote to Stable')
        {
            $result | Should -Match ([regex]::Escape($choice))
        }
        $result | Should -Not -Match '\b(major|minor|patch|none)\s*$'
    }

    It 'Should reject an unknown section' {
        { Get-MFGitPrefixHelp -Section 'Nonsense' } | Should -Throw
    }
}

Describe 'Prefixes stay in step with Get-MFGitChangeLog' {
    BeforeAll{
        $parameterAst = (Get-Command Get-MFGitChangeLog).ScriptBlock.Ast.Body.ParamBlock.Parameters.where{$_.Name.VariablePath.UserPath -eq 'ChangeLogTypes'}[0]
        $defaultTypes = $parameterAst.DefaultValue.SafeGetValue()

        $rows = @((Get-MFGitPrefixHelp -Section Prefixes) -split "`n" | ForEach-Object {
            if($_ -match '^\s+(?<prefix>[a-z]+):\s+(?<section>.+?)\s{2,}(?<bump>\S+)$'){
                [PSCustomObject]@{Prefix = $Matches.prefix; Section = $Matches.section; Bump = $Matches.bump}
            }
        })
    }

    It 'Should list every default changelog type with the same heading' {
        foreach($key in $defaultTypes.Keys)
        {
            ($rows.where{$_.Prefix -eq $key}).Section | Should -Be $defaultTypes[$key]
        }
    }

    It 'Should only mark prefixes as excluded when they are not default types' {
        $excluded = $rows.where{$_.Section -eq '(excluded)'}.Prefix
        $excluded | Should -Be @('chore','test')
        $excluded | Should -Not -BeIn @($defaultTypes.Keys)
    }

    It 'Should give each prefix a type of change from the pull request template' {
        $rows.Count | Should -Be 7
        foreach($row in $rows)
        {
            $row.Bump | Should -BeIn @('Feature','Fix','Non-module')
        }
    }

    It 'Should list every prefix in the examples' {
        $examples = Get-MFGitPrefixHelp -Section Examples
        foreach($row in $rows)
        {
            $examples | Should -Match "(?m)^  $($row.Prefix): "
        }
    }
}

Describe 'Gotchas are true of Get-MFGitChangeLog' {
    BeforeAll{
        function Get-ChangeLogFor([string[]]$Subject)
        {
            $repo = Join-Path $TestDrive ([guid]::NewGuid().Guid)
            New-Item -ItemType Directory -Path $repo | Out-Null
            Push-Location $repo
            try{
                git init --quiet
                git config user.email 'test@example.com'
                git config user.name 'test'
                git commit --quiet --allow-empty -m 'chore: first commit'
                git tag v1.0.0
                $Subject.ForEach{git commit --quiet --allow-empty -m $_}
                Get-MFGitChangeLog -FromLastTag
            }finally{
                Pop-Location
            }
        }
    }

    It 'Should drop <subject>' -ForEach @(
        @{subject = 'feature: unknown long form'}
        @{subject = 'bugfix: unknown long form'}
        @{subject = 'ci: not a prefix'}
    ) {
        Get-ChangeLogFor -Subject $subject | Should -Match 'No relevant commit messages'
    }

    It 'Should have no entries when only chore and test commits exist' {
        Get-ChangeLogFor -Subject 'chore: housekeeping','test: more tests' | Should -Match 'No relevant commit messages'
    }

    It 'Should only show the subject, not a BREAKING CHANGE note in the body' {
        Get-ChangeLogFor -Subject "feat: new thing`n`nBREAKING CHANGE: removed old thing" | Should -Not -Match 'removed old thing'
    }

    It 'Should list a commit with a BREAKING CHANGE note under Breaking Changes' {
        Get-ChangeLogFor -Subject "feat: new thing`n`nBREAKING CHANGE: removed old thing" | Should -Match '(?s)## Breaking Changes.*- new thing'
    }

    It 'Should list <subject> under <heading>' -ForEach @(
        @{subject = 'feat!: changed the output'; heading = 'Breaking Changes'; entry = '- changed the output'}
        @{subject = 'feat(Get-Thing): add -Force'; heading = 'New Features'; entry = "- Get-Thing`n  - add -Force"}
        @{subject = 'Merged PR 11: fix: squashed in azure devops'; heading = 'Bug Fixes'; entry = '- squashed in azure devops'}
    ) {
        $changeLog = Get-ChangeLogFor -Subject $subject
        $changeLog | Should -Match "## $heading"
        $changeLog | Should -BeLike "*$entry*"
    }

    It 'Should leave out a commit with skip-changelog: true in the body' {
        Get-ChangeLogFor -Subject "feat: hidden`n`nskip-changelog: true",'fix: shown' | Should -Not -Match 'hidden'
    }
}
