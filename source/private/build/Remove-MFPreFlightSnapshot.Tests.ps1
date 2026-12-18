[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    . (join-path -path $projectRoot -childPath 'tests/fixtures/GitRepoFixture.ps1')

    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFLinkItem.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Remove-MFPreFlightSnapshot'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $linkType = if($IsWindows){ 'Junction' }else{ 'SymbolicLink' }
    $snapshots = Join-Path ([IO.Path]::GetTempPath()) "mfSnapshots-$([guid]::NewGuid().Guid.Substring(0,8))"
    $repo = New-MFTestGitRepo -History @(
        @{ Message = 'feat: first'; Files = @{ 'source/resource/scripts/Invoke-Thing.ps1' = "thing`n" } }
    )
    $started = (Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks
    #A worktree as New-MFPreFlightSnapshot makes one: locked with a reason, and with a junction into itself
    $newWorktree = {
        param([string]$Name, [string]$Reason, [switch]$WithLink)
        $path = Join-Path $snapshots $Name
        #git says where HEAD is on its output, which would be returned with the path
        if($Reason){ $null = git -C $repo worktree add --detach --lock --reason $Reason $path HEAD 2>&1 }
        else{ $null = git -C $repo worktree add --detach $path HEAD 2>&1 }
        if($WithLink){ $null = New-Item -ItemType $linkType -Path (Join-Path $path 'scripts') -Target (Join-Path $path 'source/resource/scripts') }
        [IO.Path]::GetFullPath($path)
    }
    #By folder name, as git gives each worktree's real path, which on macOS is under /private/var, not the /var the temp folder is
    $listed = { @(git -C $repo worktree list --porcelain | Where-Object { $_ -like 'worktree *' } | ForEach-Object { Split-Path -Path $_.Substring(9) -Leaf }) }
}

AfterAll{
    Get-ChildItem -LiteralPath $snapshots -Directory -ErrorAction Ignore | ForEach-Object { @(Get-MFLinkItem -Path $_.FullName) | ForEach-Object { $_.Item.Delete() } }
    Remove-Item -LiteralPath $repo, $snapshots -Recurse -Force -ErrorAction Ignore
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Remove-MFPreFlightSnapshot' {
    Context '-Snapshot' {
        It 'Should remove the worktree, and git''s record of it, even though it''s locked' {
            $path = & $newWorktree 'one' "ModuleForge preflight snapshot, process $PID started $started" -WithLink
            Remove-MFPreFlightSnapshot -Snapshot ([PSCustomObject]@{ WorktreePath = $path; RepositoryRoot = $repo }) -Confirm:$false
            $path | Should -Not -Exist
            & $listed | Should -Not -Contain (Split-Path -Path $path -Leaf)
        }
        It 'Should remove a link without following it, so what it points to is left alone' {
            #A link from the snapshot to a folder of the project, as a refused link would have been
            $path = & $newWorktree 'two' "ModuleForge preflight snapshot, process $PID started $started"
            $null = New-Item -ItemType $linkType -Path (Join-Path $path 'project-scripts') -Target (Join-Path $repo 'source/resource/scripts')
            Remove-MFPreFlightSnapshot -Snapshot ([PSCustomObject]@{ WorktreePath = $path; RepositoryRoot = $repo }) -Confirm:$false
            $path | Should -Not -Exist
            Join-Path $repo 'source/resource/scripts/Invoke-Thing.ps1' | Should -Exist
        }
        It 'Should warn, not throw, when the snapshot can''t be removed' {
            Mock Write-Warning {}
            Remove-MFPreFlightSnapshot -Snapshot ([PSCustomObject]@{ WorktreePath = (Join-Path $snapshots 'never-made'); RepositoryRoot = $repo }) -Confirm:$false
            Should -Invoke Write-Warning -Times 1 -Exactly
        }
    }

    Context '-Stale' {
        BeforeAll{
            $gone = & $newWorktree 'gone' 'ModuleForge preflight snapshot, process 999999 started 1' -WithLink
            $reused = & $newWorktree 'reused' "ModuleForge preflight snapshot, process $PID started 1"
            $running = & $newWorktree 'running' "ModuleForge preflight snapshot, process $PID started $started"
            $unlocked = & $newWorktree 'unlocked'
            #Someone's own worktree, elsewhere and not ModuleForge's, which is never touched
            $theirs = Join-Path ([IO.Path]::GetTempPath()) "mfTheirs-$([guid]::NewGuid().Guid.Substring(0,8))"
            $null = git -C $repo worktree add --detach --lock --reason 'my own work' $theirs HEAD 2>&1
            $theirs = [IO.Path]::GetFullPath($theirs)
            $results = @(Remove-MFPreFlightSnapshot -ProjectRoot $repo -Stale -SnapshotFolder $snapshots -Confirm:$false)
            $byName = { param([string]$Path) $results.Where({ (Split-Path -Path $_.Path -Leaf) -eq (Split-Path -Path $Path -Leaf) }, 'First')[0] }
            $statusOf = { param([string]$Path) (& $byName $Path).Status }
        }
        AfterAll{
            git -C $repo worktree unlock $theirs 2>$null
            git -C $repo worktree remove --force $theirs 2>$null
        }
        It 'Should remove one whose process has gone' {
            & $statusOf $gone | Should -Be 'Removed'
            $gone | Should -Not -Exist
        }
        It 'Should remove one whose process id now belongs to a later process' {
            & $statusOf $reused | Should -Be 'Removed'
            $reused | Should -Not -Exist
        }
        It 'Should remove one in the snapshot folder that has lost its lock' {
            & $statusOf $unlocked | Should -Be 'Removed'
        }
        It 'Should leave one whose run is still going' {
            & $statusOf $running | Should -Be 'Running'
            $running | Should -Exist
            (& $byName $running).Process | Should -Be $PID
        }
        It 'Should leave a worktree that isn''t a snapshot alone, and not list it' {
            $theirs | Should -Exist
            & $byName $theirs | Should -BeNullOrEmpty
            & $listed | Should -Contain (Split-Path -Path $theirs -Leaf)
        }
    }

    It 'Should find one that lost its lock when the snapshot folder is given through a link, as macOS''s temp folder is, under /var' {
        $lost = & $newWorktree 'lost-via-link'
        $alias = Join-Path ([IO.Path]::GetTempPath()) "mfAlias-$([guid]::NewGuid().Guid.Substring(0,8))"
        $null = New-Item -ItemType $linkType -Path $alias -Target $snapshots
        try{
            $found = @(Remove-MFPreFlightSnapshot -ProjectRoot $repo -Stale -SnapshotFolder $alias -Confirm:$false)
            $found.Where({ (Split-Path -Path $_.Path -Leaf) -eq 'lost-via-link' }, 'First')[0].Status | Should -Be 'Removed'
            $lost | Should -Not -Exist
        }finally{
            if($IsWindows){ (Get-Item -LiteralPath $alias).Delete() }else{ [IO.File]::Delete($alias) }
        }
    }

    It 'Should return nothing for a folder that isn''t in a git repository' {
        $plain = Join-Path $TestDrive 'plain'
        $null = New-Item -ItemType Directory -Path $plain
        Remove-MFPreFlightSnapshot -ProjectRoot $plain -Stale -SnapshotFolder $snapshots -Confirm:$false | Should -BeNullOrEmpty
    }
}
