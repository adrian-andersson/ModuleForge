[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightSnapshotResult'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls, which the tests mock
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'New-MFPreFlightSnapshot.ps1'
        'Remove-MFPreFlightSnapshot.ps1'
        'Get-MFGitReadiness.ps1'
    )
    $dependencies.ForEach{ . $_ }
    #A repository with commits, unless a test says otherwise
    Mock Get-MFGitReadiness { [PSCustomObject]@{ State = 'Ready'; Reason = $null; Fix = $null } }
    $newResult = { param($Step, $Status, $Summary, $Detail) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail } }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFPreFlightSnapshotResult' {
    It 'Should return the snapshot it made, and say what it copied' {
        Mock New-MFPreFlightSnapshot { [PSCustomObject]@{ Path = 'C:\snap'; ShortCommit = 'abc1234'; Branch = 'feature'; Copied = @('a.ps1', 'b.ps1'); Removed = @(); Links = @('scripts'); Refused = @() } }
        $prepared = Get-MFPreFlightSnapshotResult -Root $TestDrive -NewResult $newResult
        $prepared.Snapshot.Path | Should -Be 'C:\snap'
        $prepared.Result.Status | Should -Be 'Passed'
        $prepared.Result.Summary | Should -Be 'Checking a snapshot of abc1234 on feature, with 2 uncommitted files copied and 0 removed. The project can be changed while the checks run'
        $prepared.Result.Detail | Should -Be @('Copied: a.ps1', 'Copied: b.ps1', 'Linked: scripts')
    }

    It 'Should warn when a link points outside the repository' {
        Mock New-MFPreFlightSnapshot { [PSCustomObject]@{ Path = 'C:\snap'; ShortCommit = 'abc1234'; Copied = @(); Removed = @(); Links = @(); Refused = @('outside') } }
        $prepared = Get-MFPreFlightSnapshotResult -Root $TestDrive -NewResult $newResult
        $prepared.Result.Status | Should -Be 'Warning'
        $prepared.Result.Summary | Should -BeLike '*. 1 links point outside the repository*'
    }

    It 'Should fail, with no snapshot, when it cannot make one' {
        Mock New-MFPreFlightSnapshot { throw 'not a git repository' }
        $prepared = Get-MFPreFlightSnapshotResult -Root $TestDrive -NewResult $newResult
        $prepared.Snapshot | Should -BeNullOrEmpty
        $prepared.Result.Status | Should -Be 'Failed'
        $prepared.Result.Summary | Should -BeLike "Snapshots aren't available for this project: not a git repository. Nothing was checked*"
    }

    It 'Should say what to do when it''s a new project, with no repository or no commits yet' {
        Mock New-MFPreFlightSnapshot { throw 'The repository has no commits yet' }
        Mock Get-MFGitReadiness { [PSCustomObject]@{ State = 'NoCommits'; Reason = 'This repository has no commits yet'; Fix = 'Make a first commit: git add -A, then git commit' } }
        $prepared = Get-MFPreFlightSnapshotResult -Root $TestDrive -NewResult $newResult
        $prepared.Result.Status | Should -Be 'Failed'
        $prepared.Result.Summary | Should -Be "Snapshots aren't available for this project: The repository has no commits yet. Make a first commit: git add -A, then git commit, or run without -Snapshot. Nothing was checked, as -Snapshot never checks the project itself instead"
    }

    It 'Should remove the snapshots earlier runs left, with no snapshot to check' {
        Mock Remove-MFPreFlightSnapshot { [PSCustomObject]@{ Status = 'Removed'; Path = 'C:\old' }; [PSCustomObject]@{ Status = 'Running'; Path = 'C:\busy' } }
        $prepared = Get-MFPreFlightSnapshotResult -Root $TestDrive -NewResult $newResult -RemoveSnapshots
        $prepared.Snapshot | Should -BeNullOrEmpty
        $prepared.Result.Status | Should -Be 'Passed'
        $prepared.Result.Summary | Should -Be 'Removed 1 snapshot left by a run that ended, and left 1 whose run is still going'
        $prepared.Result.Detail | Should -Be @('Removed: C:\old', 'Running: C:\busy')
    }

    It 'Should warn when a snapshot could not be removed' {
        Mock Remove-MFPreFlightSnapshot { [PSCustomObject]@{ Status = 'Failed'; Path = 'C:\stuck' } }
        $prepared = Get-MFPreFlightSnapshotResult -Root $TestDrive -NewResult $newResult -RemoveSnapshots
        $prepared.Result.Status | Should -Be 'Warning'
        $prepared.Result.Summary | Should -Be "Removed 0 snapshots left by a run that ended, and left 0 whose run is still going. 1 couldn't be removed"
    }
}
