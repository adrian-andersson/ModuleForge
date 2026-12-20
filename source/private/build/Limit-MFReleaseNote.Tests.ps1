[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Limit-MFReleaseNote'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A whole series' notes: a heading, then many bullets, each a full line
    $longNotes = (@('# Complete Series Change Log', '', '#### New Features', '') + @(1..400 | ForEach-Object { "- feat number $_ does a thing worth reading about" })) -join "`n"
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Limit-MFReleaseNote' {
    It 'Should return notes that fit as they are' {
        $short = "# Change Log`n`n- fix: one thing"
        Limit-MFReleaseNote -ReleaseNotes $short -Version '1.5.1' | Should -BeExactly $short
    }

    It 'Should return empty notes as they are' {
        Limit-MFReleaseNote -ReleaseNotes '' -Version '1.5.1' | Should -BeExactly ''
    }

    It 'Should cut long notes to the length, at the end of a line, linking to the GitHub release' {
        $longNotes.Length | Should -BeGreaterThan 10600 -Because 'it stands for notes PSGallery refused'
        $result = Limit-MFReleaseNote -ReleaseNotes $longNotes -Version '1.5.0' -ProjectUri 'https://github.com/me/MyModule'
        $result.Length | Should -BeLessOrEqual 2000
        $result.StartsWith('# Complete Series Change Log') | Should -BeTrue
        $result.EndsWith("`n`n_Shortened to fit the module manifest. The full release notes: https://github.com/me/MyModule/releases/tag/v1.5.0_") | Should -BeTrue
        #Every kept line is whole
        $kept = $result.Substring(0, $result.IndexOf("`n`n_Shortened"))
        @($kept -split "`n" | Where-Object { $_ -like '- *' } | Where-Object { $_ -notmatch '^- feat number \d+ does a thing worth reading about$' }).Count | Should -Be 0
    }

    It 'Should link to a prerelease''s release by its tag' {
        $result = Limit-MFReleaseNote -ReleaseNotes $longNotes -Version '1.5.1-prev001' -ProjectUri 'https://github.com/me/MyModule/'
        $result.EndsWith('https://github.com/me/MyModule/releases/tag/v1.5.1-prev001_') | Should -BeTrue
    }

    It 'Should point to the project when it isn''t on GitHub' {
        $result = Limit-MFReleaseNote -ReleaseNotes $longNotes -Version '1.5.0' -ProjectUri 'https://dev.azure.com/me/Project/_git/MyModule'
        $result.EndsWith('The full release notes are with the release: https://dev.azure.com/me/Project/_git/MyModule_') | Should -BeTrue
        $result.Length | Should -BeLessOrEqual 2000
    }

    It 'Should still say where the notes are with no project URI' {
        $result = Limit-MFReleaseNote -ReleaseNotes $longNotes -Version '1.5.0'
        $result.EndsWith('The full release notes are with the release_') | Should -BeTrue
    }

    It 'Should keep to a longer limit when given one' {
        $result = Limit-MFReleaseNote -ReleaseNotes $longNotes -Version '1.5.0' -MaxLength 10000
        $result.Length | Should -BeLessOrEqual 10000
        $result.Length | Should -BeGreaterThan 9000
    }

    It 'Should refuse a limit over what PSGallery accepts' {
        { Limit-MFReleaseNote -ReleaseNotes $longNotes -Version '1.5.0' -MaxLength 20000 } | Should -Throw "*parameter 'MaxLength'*"
    }
}
