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
        'Remove-MFPreFlightSnapshot.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'New-MFPreFlightSnapshot'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $linkType = if($IsWindows){ 'Junction' }else{ 'SymbolicLink' }
    $snapshots = Join-Path ([IO.Path]::GetTempPath()) "mfSnapshots-$([guid]::NewGuid().Guid.Substring(0,8))"
    $outside = Join-Path ([IO.Path]::GetTempPath()) "mfOutside-$([guid]::NewGuid().Guid.Substring(0,8))"
    $null = New-Item -ItemType Directory -Path $outside
    $read = { param([string]$Root, [string]$Path) (Get-Content -LiteralPath (Join-Path $Root $Path) -Raw).Trim() }

    #A release on main, then a branch, with work of every kind not yet committed, an ignored junction into the project,
    #and an ignored link out of it
    $repo = New-MFTestGitRepo -History @(
        @{ Message = 'feat: first'; Files = @{
            '.gitignore' = "/scripts`n/outside`nignored.txt`n"
            'source/changed.ps1' = "old`n"
            'source/staged.ps1' = "old`n"
            'source/deleted.ps1' = "old`n"
            'source/renamed.ps1' = "old`n"
            'source/resource/scripts/Invoke-Thing.ps1' = "old`n"
            'sub/project/Get-Sub.ps1' = "sub`n"
        } }
        @{ Message = 'feat: on the branch'; Branch = 'feature' }
    )
    Push-Location $repo
    Set-Content -LiteralPath 'source/changed.ps1' -Value 'new'
    Set-Content -LiteralPath 'source/staged.ps1' -Value 'new'
    git add source/staged.ps1
    Remove-Item -LiteralPath 'source/deleted.ps1'
    git mv source/renamed.ps1 source/now-named.ps1 2>$null
    Set-Content -LiteralPath 'source/untracked file.ps1' -Value 'new'
    Set-Content -LiteralPath 'source/resource/scripts/Invoke-Thing.ps1' -Value 'new'
    Set-Content -LiteralPath 'ignored.txt' -Value 'ignored'
    $null = New-Item -ItemType $linkType -Path 'scripts' -Target (Join-Path $repo 'source/resource/scripts')
    $null = New-Item -ItemType $linkType -Path 'outside' -Target $outside
    $statusBefore = git status --porcelain
    $headBefore = git rev-parse HEAD
    Pop-Location

    $snapshot = New-MFPreFlightSnapshot -ProjectRoot $repo -SnapshotFolder $snapshots -Confirm:$false
}

AfterAll{
    #Snapshots first, through git, then the links, so nothing removed can follow one
    Get-ChildItem -LiteralPath $snapshots -Directory -ErrorAction Ignore | ForEach-Object { @(Get-MFLinkItem -Path $_.FullName) | ForEach-Object { $_.Item.Delete() } }
    if(Test-Path $repo){ @(Get-MFLinkItem -Path $repo) | ForEach-Object { $_.Item.Delete() } }
    Remove-Item -LiteralPath $repo, $snapshots, $outside -Recurse -Force -ErrorAction Ignore
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'New-MFPreFlightSnapshot' {
    Context 'A snapshot of a project with work not yet committed' {
        It 'Should make it in a folder of its own under the snapshot folder' {
            Split-Path -Path $snapshot.WorktreePath -Parent | Should -Be ([IO.Path]::GetFullPath($snapshots))
            Split-Path -Path $snapshot.WorktreePath -Leaf | Should -Match "^$([regex]::Escape((Split-Path $repo -Leaf)))-$PID-\w{6}$"
            $snapshot.Path | Should -Be $snapshot.WorktreePath
        }
        It 'Should say the commit and branch it was made from' {
            $snapshot.Commit | Should -Be $headBefore
            $snapshot.ShortCommit | Should -Be $headBefore.Substring(0, 7)
            $snapshot.Branch | Should -Be 'feature'
            $snapshot.ProjectRoot | Should -Be ([IO.Path]::GetFullPath($repo))
        }
        It 'Should copy in changed files, staged or not, and new ones' {
            & $read $snapshot.Path 'source/changed.ps1' | Should -Be 'new'
            & $read $snapshot.Path 'source/staged.ps1' | Should -Be 'new'
            & $read $snapshot.Path 'source/untracked file.ps1' | Should -Be 'new'
            & $read $snapshot.Path 'source/now-named.ps1' | Should -Be 'old'
        }
        It 'Should list what it copied, relative to the repository' {
            @($snapshot.Copied | Sort-Object) | Should -Be @('source/changed.ps1', 'source/now-named.ps1', 'source/resource/scripts/Invoke-Thing.ps1', 'source/staged.ps1', 'source/untracked file.ps1')
        }
        It 'Should remove deleted files, and a renamed file''s old name' {
            Join-Path $snapshot.Path 'source/deleted.ps1' | Should -Not -Exist
            Join-Path $snapshot.Path 'source/renamed.ps1' | Should -Not -Exist
            @($snapshot.Removed | Sort-Object) | Should -Be @('source/deleted.ps1', 'source/renamed.ps1')
        }
        It 'Should leave out files git ignores' {
            Join-Path $snapshot.Path 'ignored.txt' | Should -Not -Exist
        }
        It 'Should make a link that points inside the repository again, pointing inside the snapshot' {
            $snapshot.Links | Should -Be @('scripts')
            $link = Get-Item -LiteralPath (Join-Path $snapshot.Path 'scripts')
            [IO.Path]::GetFullPath($link.LinkTarget) | Should -Be ([IO.Path]::GetFullPath((Join-Path $snapshot.Path 'source/resource/scripts')))
            & $read $snapshot.Path 'scripts/Invoke-Thing.ps1' | Should -Be 'new'
        }
        It 'Should refuse a link that points outside the repository, and say so' {
            Join-Path $snapshot.Path 'outside' | Should -Not -Exist
            $snapshot.Refused.Count | Should -Be 1
            $snapshot.Refused[0] | Should -BeLike 'outside: points outside the repository*'
        }
        It 'Should lock the worktree, naming this process and when it started' {
            $started = (Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks
            $list = git -C $repo worktree list --porcelain
            $list | Should -Contain "locked ModuleForge preflight snapshot, process $PID started $started"
        }
        It 'Should leave the project as it was' {
            Push-Location $repo
            try{
                git status --porcelain | Should -Be $statusBefore
                git rev-parse HEAD | Should -Be $headBefore
                git branch --show-current | Should -Be 'feature'
            }finally{
                Pop-Location
            }
        }
    }

    Context 'A project in a folder of a larger repository' {
        It 'Should snapshot the repository, and give the project''s folder inside it' {
            $sub = New-MFPreFlightSnapshot -ProjectRoot (Join-Path $repo 'sub/project') -SnapshotFolder $snapshots -Confirm:$false
            try{
                $sub.RepositoryRoot | Should -Be ([IO.Path]::GetFullPath($repo))
                $sub.Path | Should -Be (Join-Path $sub.WorktreePath 'sub' -AdditionalChildPath 'project')
                Join-Path $sub.Path 'Get-Sub.ps1' | Should -Exist
            }finally{
                Remove-MFPreFlightSnapshot -Snapshot $sub -Confirm:$false
            }
        }
    }

    Context 'A project reached through a link, as macOS''s temp folder is, under /var, a link to /private/var' {
        It 'Should find the project in the snapshot from the path it was given, not git''s resolved one' {
            $alias = Join-Path ([IO.Path]::GetTempPath()) "mfAlias-$([guid]::NewGuid().Guid.Substring(0,8))"
            $null = New-Item -ItemType $linkType -Path $alias -Target $repo
            try{
                $viaLink = New-MFPreFlightSnapshot -ProjectRoot (Join-Path $alias 'sub/project') -SnapshotFolder $snapshots -Confirm:$false
                try{
                    $viaLink.RepositoryRoot | Should -Be ([IO.Path]::GetFullPath($alias))
                    $viaLink.Path | Should -Be (Join-Path $viaLink.WorktreePath 'sub' -AdditionalChildPath 'project')
                    Join-Path $viaLink.Path 'Get-Sub.ps1' | Should -Exist
                    & $read $viaLink.Path '../../source/changed.ps1' | Should -Be 'new'
                }finally{
                    Remove-MFPreFlightSnapshot -Snapshot $viaLink -Confirm:$false
                }
            }finally{
                if($IsWindows){ (Get-Item -LiteralPath $alias).Delete() }else{ [IO.File]::Delete($alias) }
            }
        }
    }

    Context 'Housekeeping' {
        It 'Should remove a snapshot left by a run whose process has gone, before making its own' {
            $stale = Join-Path $snapshots 'left-behind'
            git -C $repo worktree add --detach --lock --reason 'ModuleForge preflight snapshot, process 999999 started 1' $stale HEAD 2>$null
            $stale | Should -Exist
            $fresh = New-MFPreFlightSnapshot -ProjectRoot $repo -SnapshotFolder $snapshots -Confirm:$false
            try{
                $stale | Should -Not -Exist
                $snapshot.WorktreePath | Should -Exist
            }finally{
                Remove-MFPreFlightSnapshot -Snapshot $fresh -Confirm:$false
            }
        }
    }

    Context 'When a snapshot can''t be made' {
        It 'Should throw for a folder that isn''t in a git repository' {
            $plain = Join-Path $TestDrive 'plain'
            $null = New-Item -ItemType Directory -Path $plain
            { New-MFPreFlightSnapshot -ProjectRoot $plain -SnapshotFolder $snapshots -Confirm:$false } | Should -Throw '*isn''t in a git repository*'
        }
        It 'Should throw for a repository with no commits' {
            $empty = New-MFTestGitRepo
            try{
                { New-MFPreFlightSnapshot -ProjectRoot $empty -SnapshotFolder $snapshots -Confirm:$false } | Should -Throw '*no commits*'
            }finally{
                Remove-Item -LiteralPath $empty -Recurse -Force -ErrorAction Ignore
            }
        }
        It 'Should make nothing with -WhatIf' {
            $before = @(Get-ChildItem -LiteralPath $snapshots -Directory).Count
            New-MFPreFlightSnapshot -ProjectRoot $repo -SnapshotFolder $snapshots -WhatIf | Should -BeNullOrEmpty
            @(Get-ChildItem -LiteralPath $snapshots -Directory).Count | Should -Be $before
        }
    }
}
