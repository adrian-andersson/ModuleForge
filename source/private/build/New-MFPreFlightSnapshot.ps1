function New-MFPreFlightSnapshot
{
    <#
        .SYNOPSIS
            Makes a copy of a project, as it stands now, for Invoke-MFPreFlight -Snapshot to check while the project changes

        .DESCRIPTION
            Makes a detached git worktree at the project's HEAD, under <temp>/ModuleForge/snapshots/, then copies in the work
            not yet committed: changed and new files git doesn't ignore are copied, and deleted ones are removed. The checks
            then run against the copy, so the project can be edited, stashed or switched to another branch while they run.

            Links the checkout doesn't have, such as ModuleForge's git-ignored scripts junction, are made again. A link that
            points inside the repository points at the same place inside the snapshot. One that points outside it is refused,
            and listed in Refused, so removing a snapshot can never reach outside it.

            The worktree is locked, with a reason naming this process and when it started, so housekeeping never removes it
            while its run is going. Before making one, snapshots of this repository whose process has gone are removed, as a
            run that was killed couldn't remove its own.

            Throws when there's no git, the project isn't in a git repository, it has no commits, or the worktree can't be
            made. It never falls back to the project itself.

            Returns the snapshot: the project's path inside it, the worktree and repository it came from, the commit and
            branch, and the paths copied, removed and linked, relative to the repository's root.

        .EXAMPLE
            New-MFPreFlightSnapshot -ProjectRoot C:\Projects\MyModule

            #### DESCRIPTION
            A snapshot of MyModule, with its two uncommitted changes.

            #### OUTPUT
            Path           : C:\Users\me\AppData\Local\Temp\ModuleForge\snapshots\MyModule-1234-k3j9x2
            ProjectRoot    : C:\Projects\MyModule
            ShortCommit    : 8f4a4c4
            Branch         : feat/thing
            Copied         : {source/functions/Get-Thing.ps1, source/functions/Get-Thing.Tests.ps1}
            Removed        : {}
            Links          : {}
            Refused        : {}

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's root folder
        [Parameter(Mandatory)]
        [string]$ProjectRoot,
        #Where snapshots are made. Each run gets a folder of its own inside it
        [Parameter(DontShow)]
        [string]$SnapshotFolder = (Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath 'ModuleForge' -AdditionalChildPath 'snapshots')
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        if(!(Get-Command -Name git -CommandType Application -ErrorAction Ignore)){ throw 'git isn''t installed' }
        $ProjectRoot = [IO.Path]::GetFullPath($ProjectRoot)

        #A project can sit in a folder of a larger repository, so the worktree is of the whole repository. Its root is found
        #by going up from the project's own path, not from git's, which resolves links: on macOS the temp folder is under
        #/var, a link to /private/var, and on Windows a path can use a short name. Mixing the two forms would put the
        #project in the wrong place in the snapshot, and count links into it as pointing outside
        $prefix = "$(git -C $ProjectRoot rev-parse --show-prefix 2>$null)".Trim()
        if($LASTEXITCODE){ throw "$ProjectRoot isn't in a git repository" }
        $top = $ProjectRoot.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
        foreach($segment in @($prefix -split '/' | Where-Object { $_ })){ $top = Split-Path -Path $top -Parent }
        $commit = "$(git -C $top rev-parse --verify --quiet HEAD 2>$null)".Trim()
        if(!$commit){ throw 'The repository has no commits yet' }
        $branch = "$(git -C $top branch --show-current 2>$null)".Trim()
        Write-Verbose "Repository: $top, at $commit$(if($branch){ " on $branch" })"

        #git with its output split on the NUL that -z puts after each path, so a path with spaces or quotes comes back whole
        $gitPaths = {
            param([string[]]$Arguments)
            $output = & git -C $top -c core.quotepath=off @Arguments 2>$null
            if($LASTEXITCODE){ throw "git $($Arguments -join ' ') failed" }
            @(($output -join "`n") -split "`0" | Where-Object { $_ })
        }

        $removedStale = @(Remove-MFPreFlightSnapshot -ProjectRoot $top -Stale -SnapshotFolder $SnapshotFolder | Where-Object Status -eq 'Removed')
        if($removedStale){ Write-Verbose "Removed $($removedStale.Count) snapshots left by runs that ended without removing them" }

        $null = New-Item -ItemType Directory -Path $SnapshotFolder -Force
        $name = '{0}-{1}-{2}' -f (Split-Path -Path $top -Leaf), $PID, [IO.Path]::GetRandomFileName().Replace('.', '').Substring(0, 6)
        $worktree = Join-Path -Path $SnapshotFolder -ChildPath $name
        #The process and its start time, so a later run can tell this one ended, even if its process id is used again
        $started = (Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks
        $reason = "ModuleForge preflight snapshot, process $PID started $started"

        if(!$PSCmdlet.ShouldProcess($worktree, "Make a snapshot of $top")){ return }
        $output = git -C $top worktree add --detach --lock --reason $reason $worktree $commit 2>&1
        if($LASTEXITCODE)
        {
            $message = ($output | ForEach-Object { "$_" }) -join ' '
            #An older git lacks worktree add --reason, which the lock needs, so a later run can tell this one is still going
            $hint = if($message -match 'unknown option|usage:'){ '. A newer git is needed, one whose git worktree add takes --lock --reason' }
            throw "git couldn't make the worktree: $message$hint"
        }

        $snapshot = [PSCustomObject]@{
            Path = Join-Path -Path $worktree -ChildPath ([IO.Path]::GetRelativePath($top, $ProjectRoot))
            ProjectRoot = $ProjectRoot
            WorktreePath = $worktree
            RepositoryRoot = $top
            Commit = $commit
            ShortCommit = $commit.Substring(0, 7)
            Branch = $branch
            Copied = @()
            Removed = @()
            Links = @()
            Refused = @()
        }
        $snapshot.Path = [IO.Path]::GetFullPath($snapshot.Path).TrimEnd([IO.Path]::DirectorySeparatorChar)

        try{
            #The work not committed: what differs from HEAD, staged or not, and new files. --no-renames, so a renamed file's
            #old path is listed as deleted
            $deleted = & $gitPaths @('diff', '--name-only', '--no-renames', '--diff-filter=D', '-z', 'HEAD')
            $changed = & $gitPaths @('diff', '--name-only', '--no-renames', '--diff-filter=d', '-z', 'HEAD')
            $untracked = & $gitPaths @('ls-files', '--others', '--exclude-standard', '-z')
            $copied = [Collections.Generic.List[string]]::new()
            foreach($file in @($changed) + @($untracked))
            {
                $from = Join-Path -Path $top -ChildPath $file
                #A submodule's change is a folder, and a file can go between git listing it and the copy
                if(!(Test-Path -LiteralPath $from -PathType Leaf)){ continue }
                $to = Join-Path -Path $worktree -ChildPath $file
                $null = New-Item -ItemType Directory -Path (Split-Path -Path $to -Parent) -Force -ErrorAction Stop
                Copy-Item -LiteralPath $from -Destination $to -Force -ErrorAction Stop
                $copied.Add($file)
            }
            foreach($file in $deleted)
            {
                $at = Join-Path -Path $worktree -ChildPath $file
                if(Test-Path -LiteralPath $at -PathType Leaf){ Remove-Item -LiteralPath $at -Force -ErrorAction Stop }
            }
            $snapshot.Copied = $copied.ToArray()
            $snapshot.Removed = @($deleted)
            Write-Verbose "Copied $($copied.Count) uncommitted files, removed $(@($deleted).Count)"

            #Links git didn't make, such as an ignored junction. Only ones that point inside the repository
            $links = [Collections.Generic.List[string]]::new()
            $refused = [Collections.Generic.List[string]]::new()
            foreach($link in Get-MFLinkItem -Path $top -ErrorAction Stop)
            {
                $relative = $link.RelativePath.Replace('\', '/')
                Write-Verbose "Recreating link: $relative"
                $at = Join-Path -Path $worktree -ChildPath $link.RelativePath
                if(Test-Path -LiteralPath $at){ continue }
                if(!$link.Inside)
                {
                    $refused.Add("${relative}: points outside the repository, to $($link.Target), so it isn't in the snapshot")
                    continue
                }
                $target = Join-Path -Path $worktree -ChildPath ([IO.Path]::GetRelativePath($top, $link.Target))
                $null = New-Item -ItemType Directory -Path (Split-Path -Path $at -Parent) -Force -ErrorAction Stop
                try{
                    #A junction needs no rights on Windows, as a symbolic link can
                    $type = if($link.Item -is [IO.DirectoryInfo] -and $IsWindows){ 'Junction' }else{ 'SymbolicLink' }
                    $null = New-Item -ItemType $type -Path $at -Target $target -ErrorAction Stop
                    $links.Add($relative)
                }catch{
                    $refused.Add("${relative}: couldn't be made in the snapshot: $($_.Exception.Message)")
                }
            }
            $snapshot.Links = $links.ToArray()
            $snapshot.Refused = $refused.ToArray()
        }catch{
            Remove-MFPreFlightSnapshot -Snapshot $snapshot -Confirm:$false
            throw
        }
        $snapshot
    }
}
