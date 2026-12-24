[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightGitResult'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $newResult = { param($Step, $Status, $Summary, $Detail, $Suggestion) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail; Suggestion = $Suggestion } }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}
Describe 'Get-MFPreFlightGitResult' {
    It 'Should name what''s skipped, and what to do: <Skipped>' -ForEach @(
        @{ Skipped = @('Commits'); Text = 'so Commits is skipped' }
        @{ Skipped = @('Commits', 'Exceptions', 'NextRelease'); Text = 'so Commits, Exceptions and NextRelease are skipped' }
        @{ Skipped = @(); Text = 'which the checks being run don''t need' }
    ) {
        $result = Get-MFPreFlightGitResult -Git ([PSCustomObject]@{ State = 'NoRepository'; Reason = 'Not a repository'; Fix = 'Run git init' }) -Skipped $Skipped -NewResult $newResult
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -BeLike "Not a repository, $Text*Run git init"
        $result.Suggestion | Should -Be 'Run git init'
    }

    It 'Should not say anything is skipped in a repository with no commits yet' {
        (Get-MFPreFlightGitResult -Git ([PSCustomObject]@{ State = 'NoCommits'; Reason = 'No commits'; Fix = 'Commit' }) -Skipped 'Commits' -NewResult $newResult).Summary | Should -Be 'No commits, so there''s nothing yet to compare your work with. Commit'
    }
}
