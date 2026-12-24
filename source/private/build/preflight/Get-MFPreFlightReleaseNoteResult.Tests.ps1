[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightReleaseNoteResult'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls, which the tests mock
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFGitVersionTag.ps1'
        'Get-MFGitChangeLog.ps1'
    )
    $dependencies.ForEach{ . $_ }
    $tag = { param($Tag, $Label) [PSCustomObject]@{ Tag = $Tag; Version = [PSCustomObject]@{ PreReleaseLabel = $Label } } }
    Mock Get-MFGitVersionTag { & $tag 'v1.1.0-prev002' 'prev002'; & $tag 'v1.0.0' $null }
    Mock Get-MFGitChangeLog { '# Change Log'; ''; '## New Features'; '- adds a thing'; '- adds another' }
    $newContext = {
        param($Notes = 'Prerelease')
        @{
            Root = $TestDrive; ReleaseNotes = $Notes
            NewResult = { param($Step, $Status, $Summary, $Detail, $Suggestion) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail; Suggestion = $Suggestion } }
        }
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFPreFlightReleaseNoteResult' {
    It 'Should give a prerelease''s notes, since the last tag, counting the entries' {
        $result = Get-MFPreFlightReleaseNoteResult -Context (& $newContext)
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -Be 'Prerelease Change Log since v1.1.0-prev002: 2 entries'
        $result.Detail | Should -BeLike "# Prerelease Change Log`n_Changes since v1.1.0-prev002._*- adds a thing*"
    }

    It 'Should give a stable release''s notes, since the last stable release' {
        $result = Get-MFPreFlightReleaseNoteResult -Context (& $newContext 'Stable')
        $result.Summary | Should -Be 'Complete Series Change Log since v1.0.0: 2 entries'
    }

    It 'Should say everything so far when there is no release yet' {
        Mock Get-MFGitVersionTag { }
        $result = Get-MFPreFlightReleaseNoteResult -Context (& $newContext)
        $result.Summary | Should -Be 'Prerelease Change Log since the first commit: 2 entries'
        $result.Detail | Should -BeLike '*_Everything so far, as there has been no release._*'
    }

    It 'Should skip when git cannot read the history' {
        Mock Get-MFGitVersionTag { throw 'not a git repository' }
        $result = Get-MFPreFlightReleaseNoteResult -Context (& $newContext)
        $result.Status | Should -Be 'Skipped'
        $result.Summary | Should -BeLike '*not a git repository'
    }
}
