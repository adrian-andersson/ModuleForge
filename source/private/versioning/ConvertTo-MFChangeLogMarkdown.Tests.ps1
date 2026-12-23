[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Load This File (the function lives alongside this test in source/private)
    $functionName = 'ConvertTo-MFChangeLogMarkdown'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    . ($PSCommandPath -replace 'ConvertTo-MFChangeLogMarkdown\.tests\.ps1$','ConvertFrom-MFCommitMessage.ps1')

    $types = @{ feat = 'New Features'; fix = 'Bug Fixes'; docs = 'Documentation Changes'; refactor = 'Code Rewrite/Refactor'; perf = 'Performance Improvements' }

    #A commit as Get-MFGitCommit returns it
    $newCommit = {
        param([string]$Subject,[string]$Body = '',[string]$Author = 'Ada Lovelace',$PullRequest = $null,[string]$Source = $null)
        $hash = -join ((1..40) | ForEach-Object { '0123456789abcdef'[(Get-Random -Maximum 16)] })
        [PSCustomObject]@{ Hash = $hash; ShortHash = $hash.Substring(0,7); Author = $Author; Subject = $Subject; Body = $Body; PullRequest = $PullRequest; PullRequestSource = $Source }
    }
    $toText = { param($commits,[hashtable]$extra = @{}) (ConvertTo-MFChangeLogMarkdown -Commit $commits -ChangeLogTypes $types @extra) -join "`n" }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (get-command $functionName).source | should -BeNullOrEmpty
    }
}

Describe 'ConvertTo-MFChangeLogMarkdown sections' {
    It 'Should put each commit under its type heading, showing only the subject' {
        $text = & $toText @((& $newCommit 'feat: add a thing' 'A longer body that should not show'), (& $newCommit 'fix: mend a thing'))
        $text | Should -BeLike "*## New Features`n`n- add a thing*"
        $text | Should -BeLike "*## Bug Fixes`n`n- mend a thing*"
        $text | Should -Not -BeLike '*longer body*'
    }

    It 'Should leave out types that are not in the changelog, and unprefixed commits' {
        & $toText @((& $newCommit 'chore: tidy up'), (& $newCommit 'Update readme'), (& $newCommit 'Merge pull request #1 from x/y')) | Should -BeNullOrEmpty
    }

    It 'Should read the type whatever its case' {
        & $toText @(& $newCommit 'Feat: capitalised') | Should -BeLike '*## New Features*- capitalised*'
    }

    It 'Should keep colons in the description' {
        & $toText @(& $newCommit 'fix: bad path: C:\temp') | Should -BeLike '*- bad path: C:\temp*'
    }

    It 'Should put sections in reading order: Breaking Changes, New Features, Bug Fixes, then the rest' {
        $text = & $toText @((& $newCommit 'docs: a doc'), (& $newCommit 'fix: a fix'), (& $newCommit 'feat!: a break'), (& $newCommit 'feat: a feature'), (& $newCommit 'perf: faster'))
        $order = [regex]::Matches($text, '(?m)^## (.+)$').ForEach{ $_.Groups[1].Value }
        $order | Should -Be @('Breaking Changes','New Features','Bug Fixes','Performance Improvements','Documentation Changes')
    }

    It 'Should use the heading level asked for' {
        (ConvertTo-MFChangeLogMarkdown -Commit @(& $newCommit 'feat: a thing') -ChangeLogTypes $types -HeadingLevel 3) -join "`n" | Should -BeLike '*### New Features*'
    }

    It 'Should return nothing for no commits' {
        ConvertTo-MFChangeLogMarkdown -Commit @() -ChangeLogTypes $types | Should -BeNullOrEmpty
    }

    It 'Should leave out a commit with skip-changelog: true in its body' {
        & $toText @((& $newCommit 'feat: hidden' "Why it's hidden`n`nskip-changelog: true"), (& $newCommit 'feat: shown')) | Should -Not -BeLike '*hidden*'
    }
}

Describe 'ConvertTo-MFChangeLogMarkdown breaking changes' {
    It 'Should list a commit with ! under Breaking Changes, and not under its type' {
        $text = & $toText @(& $newCommit 'feat!: output is now an object')
        $text | Should -BeLike '*## Breaking Changes*- output is now an object*'
        $text | Should -Not -BeLike '*New Features*'
    }

    It 'Should list a commit with a BREAKING CHANGE line in its body under Breaking Changes' {
        & $toText @(& $newCommit 'refactor: rename -Path' "Explanation`n`nBREAKING CHANGE: -Path is now -LiteralPath") | Should -BeLike '*## Breaking Changes*- rename -Path*'
        & $toText @(& $newCommit 'fix: tidy' 'BREAKING-CHANGE: the dashed form counts too') | Should -BeLike '*## Breaking Changes*'
    }

    It 'Should list a breaking change even when its type is not in the changelog' {
        & $toText @(& $newCommit 'chore!: drop Windows PowerShell 5.1 support') | Should -BeLike '*## Breaking Changes*- drop Windows PowerShell 5.1 support*'
    }

    It 'Should not treat BREAKING CHANGE in the middle of a line as a breaking change' {
        & $toText @(& $newCommit 'feat: a thing' 'This is not a BREAKING CHANGE: honestly') | Should -Not -BeLike '*Breaking Changes*'
    }
}

Describe 'ConvertTo-MFChangeLogMarkdown scopes' {
    BeforeAll {
        $text = & $toText @(
            (& $newCommit 'feat(Get-OtherThing): alias X for parameter Y')
            (& $newCommit 'feat: unscoped feature')
            (& $newCommit 'feat(get-otherthing): Y now has tab completion')
            (& $newCommit 'feat(Add-Thing): a new parameter')
            (& $newCommit 'feat(): empty scope counts as none')
            (& $newCommit 'feat(Get-TheThing)!: changed input parameters')
        )
    }

    It 'Should list commits with no scope first, as they are' {
        $text | Should -BeLike "*## New Features`n`n- unscoped feature`n- empty scope counts as none`n- *"
    }

    It 'Should list each scope as a bullet, with its commits under it, whatever the case of the scope' {
        $text | Should -BeLike "*- Get-OtherThing`n  - alias X for parameter Y`n  - Y now has tab completion*"
    }

    It 'Should list scopes by name' {
        $text.IndexOf('- Add-Thing') | Should -BeLessThan $text.IndexOf('- Get-OtherThing')
    }

    It 'Should group a breaking change by its scope too' {
        $text | Should -BeLike "*## Breaking Changes`n`n- Get-TheThing`n  - changed input parameters*"
    }
}

Describe 'ConvertTo-MFChangeLogMarkdown showing a commit''s words as text' {
    BeforeAll {
        $at = "@$([char]0x200B)"
    }

    It 'Should write angle brackets as entities, so a type name isn''t dropped as a tag' {
        & $toText @(& $newCommit 'feat: returns List<string>, not <b>a string</b>') | Should -BeLike '*- returns List&lt;string&gt;, not &lt;b&gt;a string&lt;/b&gt;*'
    }

    It 'Should keep an @ from mentioning anyone' {
        $text = & $toText @(& $newCommit 'fix: thanks @someone')
        $text.Contains("- thanks ${at}someone") | Should -BeTrue
        $text.Contains('@someone') | Should -BeFalse
    }

    It 'Should leave a code span as it was written' {
        $text = & $toText @(& $newCommit 'feat: takes `Get-Thing <name> @splat`, and returns <int>')
        $text.Contains('- takes `Get-Thing <name> @splat`, and returns &lt;int&gt;') | Should -BeTrue
    }

    It 'Should not put a second copy of a marker in the notes when a code span quotes it' {
        #A tool finds its own section of the notes by a comment like these, so a quoted one must not match it
        $text = & $toText @(& $newCommit 'fix: reads `<!-- buildtest:start -->` and `<!-- buildtest:end -->` only on their own lines')
        $text.Contains('<!--') | Should -BeFalse
        $opening = "<$([char]0x200B)!--"
        $text.Contains("- reads ``$opening buildtest:start -->`` and ``$opening buildtest:end -->`` only on their own lines") | Should -BeTrue
    }

    It 'Should write a comment outside a code span as text, as any other tag' {
        (& $toText @(& $newCommit 'fix: drops <!-- downstream:start --> from a subject')).Contains('- drops &lt;!-- downstream:start --&gt; from a subject') | Should -BeTrue
    }

    It 'Should not take <Name> for a code span' -ForEach @(
        @{ Name = 'a run of backticks'; Subject = 'feat: a ```<b>``` run'; Expected = '- a ```&lt;b&gt;``` run' }
        @{ Name = 'a backtick after a backslash'; Subject = 'feat: an escaped \`<i>\` tick'; Expected = '- an escaped \`&lt;i&gt;\` tick' }
        @{ Name = 'one backtick with no partner'; Subject = 'feat: a lone ` before <u>'; Expected = '- a lone ` before &lt;u&gt;' }
    ) {
        (& $toText @(& $newCommit $Subject)).Contains($Expected) | Should -BeTrue
    }

    It 'Should show the scope as text too' {
        $text = & $toText @(& $newCommit 'feat(Get-Thing<T>): a typed thing')
        $text.Contains("- Get-Thing&lt;T&gt;`n  - a typed thing") | Should -BeTrue
    }

    It 'Should leave the attribution''s link as it is' {
        $text = & $toText @(& $newCommit 'fix: a <fix>' -PullRequest 12 -Source 'GitHub') @{ Attribution = $true; ProjectUri = 'https://github.com/owner/repo' }
        $text.Contains('- a &lt;fix&gt; _[by: Ada Lovelace in: [#12](https://github.com/owner/repo/pull/12)]_') | Should -BeTrue
    }
}

Describe 'ConvertTo-MFChangeLogMarkdown attribution' {
    It 'Should not add attribution unless asked' {
        & $toText @(& $newCommit 'feat: a thing' -PullRequest 12 -Source 'GitHub') | Should -Not -BeLike '*by:*'
    }

    It 'Should link the GitHub pull request on the lowest bullet' {
        $text = & $toText @(& $newCommit 'feat(Get-Thing): a thing' -PullRequest 12 -Source 'GitHub') @{ Attribution = $true; ProjectUri = 'https://github.com/owner/repo' }
        $text.Contains("- Get-Thing`n  - a thing _[by: Ada Lovelace in: [#12](https://github.com/owner/repo/pull/12)]_") | Should -BeTrue
    }

    It 'Should link the Azure DevOps pull request as !number' {
        $text = & $toText @(& $newCommit 'fix: a fix' -PullRequest 27 -Source 'AzureDevOps') @{ Attribution = $true; ProjectUri = 'https://dev.azure.com/org/project/_git/repo' }
        $text | Should -BeLike '*- a fix _`[by: Ada Lovelace in: `[!27`](https://dev.azure.com/org/project/_git/repo/pullrequest/27)`]_*'
    }

    It 'Should link the commit when there is no pull request' {
        $commit = & $newCommit 'fix: a fix'
        $text = & $toText @($commit) @{ Attribution = $true; ProjectUri = 'https://github.com/owner/repo.git' }
        $text | Should -BeLike "*in: ``[$($commit.ShortHash)``](https://github.com/owner/repo/commit/$($commit.Hash))*"
    }

    It 'Should show the reference without a link when the project has no known repository address' {
        & $toText @(& $newCommit 'fix: a fix' -PullRequest 12 -Source 'GitHub') @{ Attribution = $true; ProjectUri = 'https://gitlab.com/owner/repo' } | Should -BeLike '*_`[by: Ada Lovelace in: #12`]_*'
        & $toText @(& $newCommit 'fix: a fix' -PullRequest 27 -Source 'AzureDevOps') @{ Attribution = $true } | Should -BeLike '*in: !27`]_*'
    }

    It 'Should show the author as plain text, with no @mention' {
        $text = & $toText @(& $newCommit 'fix: a fix' -Author 'Some_[Name]*' -PullRequest 1 -Source 'GitHub') @{ Attribution = $true }
        $text | Should -BeLike '*by: Some\_\`[Name\`]\* in:*'
        $text | Should -Not -Match '@'
    }
}
