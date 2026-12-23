[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightCommitResult'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls, which the tests mock
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFGitCommit.ps1'
        'ConvertFrom-MFCommitMessage.ps1'
    )
    $dependencies.ForEach{ . $_ }
    Mock ConvertFrom-MFCommitMessage {
        $prefix = if($Subject -match '^(\w+):'){ $Matches[1] }
        [PSCustomObject]@{ HasPrefix = [bool]$prefix; Prefix = $prefix; Breaking = $false; Skipped = $prefix -eq 'Merge' }
    }
    $newContext = {
        param([scriptblock]$GetSince = { @{ Base = 'abc123'; From = 'since it left main' } })
        @{
            Root = $TestDrive; KnownPrefixes = @('feat', 'fix', 'chore'); GetSince = $GetSince
            NewResult = { param($Step, $Status, $Summary, $Detail, $Suggestion) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail; Suggestion = $Suggestion } }
        }
    }
    $commit = { param($Subject) [PSCustomObject]@{ ShortHash = 'abc1234'; Subject = $Subject; Body = '' } }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFPreFlightCommitResult' {
    It 'Should pass when each commit has a prefix the project knows' {
        Mock Get-MFGitCommit { & $commit 'feat: adds a thing'; & $commit 'chore: tidies up' }
        $result = Get-MFPreFlightCommitResult -Context (& $newContext)
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -Be '2 commits since it left main, each with a prefix this project knows'
    }

    It 'Should warn about a commit with no prefix, or one the project does not know' {
        Mock Get-MFGitCommit { & $commit 'adds a thing'; & $commit 'wip: half done'; & $commit 'fix: mends it' }
        $result = Get-MFPreFlightCommitResult -Context (& $newContext)
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -Be '2 of 3 commits since it left main would be left out of the release notes, with no prefix this project knows'
        $result.Detail[0] | Should -BeLike "abc1234 'adds a thing': no prefix*"
        $result.Detail[1] | Should -BeLike "abc1234 'wip: half done': wip: isn't a prefix this project knows*"
    }

    It 'Should note a long subject without changing the status' {
        Mock Get-MFGitCommit { & $commit ('feat: ' + ('x' * 130)) }
        $result = Get-MFPreFlightCommitResult -Context (& $newContext)
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -BeLike '*, and 1 with a long subject'
    }

    It 'Should pass with no commits, saying since when' {
        Mock Get-MFGitCommit { }
        (Get-MFPreFlightCommitResult -Context (& $newContext)).Summary | Should -Be 'No commits since it left main'
    }

    It 'Should skip when git cannot read the history' {
        $result = Get-MFPreFlightCommitResult -Context (& $newContext { throw 'not a git repository' })
        $result.Status | Should -Be 'Skipped'
        $result.Summary | Should -BeLike "Couldn't read the commits*not a git repository"
    }

    It 'Should go back to the folder it was called from' {
        Mock Get-MFGitCommit { }
        $before = (Get-Location).Path
        $null = Get-MFPreFlightCommitResult -Context (& $newContext)
        (Get-Location).Path | Should -Be $before
    }
}
