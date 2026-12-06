[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFChangeLogPrefix'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFChangeLogPrefix defaults' {
    BeforeAll{
        $rows = @(Get-MFChangeLogPrefix)
    }

    It 'Should list feat, fix, perf, refactor and docs, in that order' {
        $rows.Where{ $_.Included }.Prefix | Should -Be @('feat','fix','perf','refactor','docs')
    }

    It 'Should know chore, ci and test, but leave them out' {
        $rows.Where{ !$_.Included }.Prefix | Should -Be @('chore','ci','test')
    }

    It 'Should give every default a heading, a type of change and an example' {
        foreach($row in $rows)
        {
            $row.Heading | Should -Not -BeNullOrEmpty
            $row.Type | Should -BeIn @('Feature','Fix','Non-module')
            $row.Example | Should -Not -BeNullOrEmpty
        }
    }

    It 'Should give the headings Get-MFGitChangeLog has always used, so existing release notes read the same' {
        ($rows.Where{ $_.Prefix -eq 'feat' }).Heading | Should -Be 'New Features'
        ($rows.Where{ $_.Prefix -eq 'fix' }).Heading | Should -Be 'Bug Fixes'
        ($rows.Where{ $_.Prefix -eq 'docs' }).Heading | Should -Be 'Documentation Changes'
        ($rows.Where{ $_.Prefix -eq 'refactor' }).Heading | Should -Be 'Code Rewrite/Refactor'
        ($rows.Where{ $_.Prefix -eq 'perf' }).Heading | Should -Be 'Performance Improvements'
    }

    It 'Should give fresh rows each time, so a change in one call doesn''t carry into the next' {
        $null = Get-MFChangeLogPrefix -Change @{ docs = $false; feat = 'Features' }
        $again = @(Get-MFChangeLogPrefix)
        ($again.Where{ $_.Prefix -eq 'docs' }).Included | Should -BeTrue
        ($again.Where{ $_.Prefix -eq 'feat' }).Heading | Should -Be 'New Features'
    }
}

Describe 'Get-MFChangeLogPrefix -Change' {
    It 'Should list a known prefix with $true, under its usual heading' {
        $ci = (Get-MFChangeLogPrefix -Change @{ ci = $true }).Where{ $_.Prefix -eq 'ci' }
        $ci.Included | Should -BeTrue
        $ci.Heading | Should -Be 'CI and Pipeline Changes'
    }

    It 'Should leave a prefix out with $false' {
        (Get-MFChangeLogPrefix -Change @{ docs = $false }).Where{ $_.Prefix -eq 'docs' }.Included | Should -BeFalse
    }

    It 'Should rename a heading, and list the prefix, with text' {
        $chore = (Get-MFChangeLogPrefix -Change @{ chore = 'Housekeeping' }).Where{ $_.Prefix -eq 'chore' }
        $chore.Heading | Should -Be 'Housekeeping'
        $chore.Included | Should -BeTrue
    }

    It 'Should add a prefix that isn''t known, after the defaults, sorted by name' {
        $rows = @(Get-MFChangeLogPrefix -Change @{ security = 'Security Fixes'; deps = 'Dependencies' })
        $rows[-2..-1].Prefix | Should -Be @('deps','security')
        $rows[-1].Type | Should -Be 'Custom'
        $rows[-1].Included | Should -BeTrue
    }

    It 'Should keep the defaults it doesn''t change' {
        $rows = @(Get-MFChangeLogPrefix -Change @{ ci = $true })
        $rows.Where{ $_.Included }.Prefix | Should -Be @('feat','fix','perf','refactor','docs','ci')
    }

    It 'Should warn, and skip, <Why>' -ForEach @(
        @{ Change = @{ security = $true }; Why = '$true for a prefix that isn''t known, as it has no heading'; Message = "*isn't a known prefix*" }
        @{ Change = @{ 'Feat' = 'Features' }; Why = 'a prefix in capitals, which commits don''t use'; Message = "*isn't a prefix commits can use*" }
        @{ Change = @{ 'my prefix' = 'Mine' }; Why = 'a prefix with a space'; Message = "*isn't a prefix commits can use*" }
        @{ Change = @{ docs = '  ' }; Why = 'a blank heading'; Message = '*Use $true to list it*' }
        @{ Change = @{ docs = 3 }; Why = 'a number'; Message = '*Use $true to list it*' }
    ) {
        $rows = @(Get-MFChangeLogPrefix -Change $Change -WarningVariable warnings -WarningAction SilentlyContinue)
        "$warnings" | Should -BeLike $Message
        $rows.Count | Should -Be 8
        $rows.Where{ $_.Included }.Prefix | Should -Be @('feat','fix','perf','refactor','docs')
    }

    It 'Should leave out a prefix that isn''t known with $false, quietly, as there''s nothing to leave out' {
        $rows = @(Get-MFChangeLogPrefix -Change @{ security = $false } -WarningVariable warnings)
        $warnings | Should -BeNullOrEmpty
        $rows.Count | Should -Be 8
    }
}
