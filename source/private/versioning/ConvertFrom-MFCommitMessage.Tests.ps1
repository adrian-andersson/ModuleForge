[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'ConvertFrom-MFCommitMessage' {

    It 'reads the prefix, scope and message' {
        $read = ConvertFrom-MFCommitMessage -Subject 'feat(Get-Thing): adds -Force'
        $read.HasPrefix | Should -BeTrue
        $read.Prefix | Should -Be 'feat'
        $read.Scope | Should -Be 'Get-Thing'
        $read.Message | Should -Be 'adds -Force'
        $read.Breaking | Should -BeFalse
        $read.Skipped | Should -BeFalse
    }

    It 'reads the prefix in lower case, and trims the scope and message' {
        $read = ConvertFrom-MFCommitMessage -Subject 'FIX( Get-Thing ) :  works again  '
        $read.Prefix | Should -Be 'fix'
        $read.Scope | Should -Be 'Get-Thing'
        $read.Message | Should -Be 'works again'
    }

    It 'reads a ! or a BREAKING CHANGE: line as breaking' {
        (ConvertFrom-MFCommitMessage -Subject 'feat!: new shape').Breaking | Should -BeTrue
        (ConvertFrom-MFCommitMessage -Subject 'fix: new shape' -Body "Some detail`nBREAKING CHANGE: it's different").Breaking | Should -BeTrue
        (ConvertFrom-MFCommitMessage -Subject 'fix: new shape' -Body 'BREAKING-CHANGE: it is different').Breaking | Should -BeTrue
        (ConvertFrom-MFCommitMessage -Subject 'fix: new shape' -Body 'mentions a BREAKING CHANGE: in passing').Breaking | Should -BeFalse
    }

    It 'reads a skip-changelog: true line as skipped' {
        (ConvertFrom-MFCommitMessage -Subject 'fix: a' -Body "Detail`nSkip-Changelog: TRUE").Skipped | Should -BeTrue
        (ConvertFrom-MFCommitMessage -Subject 'fix: a' -Body 'skip-changelog: false').Skipped | Should -BeFalse
    }

    It 'has no prefix, and is never breaking, without a prefix' {
        $read = ConvertFrom-MFCommitMessage -Subject 'tidied things' -Body 'BREAKING CHANGE: maybe'
        $read.HasPrefix | Should -BeFalse
        $read.Prefix | Should -BeNullOrEmpty
        $read.Breaking | Should -BeFalse
    }

    It 'needs a message after the colon' {
        (ConvertFrom-MFCommitMessage -Subject 'feat:').HasPrefix | Should -BeFalse
        (ConvertFrom-MFCommitMessage -Subject '').HasPrefix | Should -BeFalse
    }

    It 'reads commits from the pipeline by property name' {
        $read = @([PSCustomObject]@{ Subject = 'feat: one'; Body = '' }, [PSCustomObject]@{ Subject = 'docs: two'; Body = $null } | ConvertFrom-MFCommitMessage)
        $read.Prefix | Should -Be @('feat','docs')
    }
}
