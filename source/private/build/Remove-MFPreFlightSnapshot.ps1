function Remove-MFPreFlightSnapshot
{
    <#
        .SYNOPSIS
            Removes a snapshot Invoke-MFPreFlight -Snapshot made, or every one of a repository's whose run has ended

        .DESCRIPTION
            Removes the links in the snapshot first, without following them, then the worktree through git worktree remove.
            Nothing is deleted by a command that could follow a junction, as Windows PowerShell 5.1's Remove-Item -Recurse
            can, so removing a snapshot never reaches the project it was made from.

            -Snapshot removes the one given, as Invoke-MFPreFlight does when its checks end.

            -Stale removes the repository's snapshots whose process has gone, such as one left by a run that was killed, and
            leaves those whose run is still going, as their lock names the process and when it started. Then it runs
            git worktree prune, for snapshots whose folder has already gone. It returns each snapshot it found, with
            whether it was Removed, left as Running, or Failed to remove.

        .EXAMPLE
            Remove-MFPreFlightSnapshot -ProjectRoot C:\Projects\MyModule -Stale

            #### DESCRIPTION
            Removes MyModule's snapshots from runs that ended without removing them.

            #### OUTPUT
            Path                                                                      Process Status
            ----                                                                      ------- ------
            C:\Users\me\AppData\Local\Temp\ModuleForge\snapshots\MyModule-1234-k3j9x2    1234 Removed

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'One')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Stale', Justification='Chooses the parameter set, which is what the function reads')]
    [OutputType([PSCustomObject])]
    PARAM(
        #The snapshot to remove, as New-MFPreFlightSnapshot returned it
        [Parameter(Mandatory, ParameterSetName = 'One')]
        [PSCustomObject]$Snapshot,
        #The project, or repository, whose snapshots to look through
        [Parameter(Mandatory, ParameterSetName = 'Stale')]
        [string]$ProjectRoot,
        #Remove the snapshots whose process has gone
        [Parameter(Mandatory, ParameterSetName = 'Stale')]
        [switch]$Stale,
        #Where snapshots are made
        [Parameter(ParameterSetName = 'Stale', DontShow)]
        [string]$SnapshotFolder = (Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath 'ModuleForge' -AdditionalChildPath 'snapshots')
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="

        #Links first, each deleted as a link, never followed, then the worktree, through git
        $removeWorktree = {
            param([string]$Repository, [string]$Worktree)
            if(!$PSCmdlet.ShouldProcess($Worktree, 'Remove the snapshot')){ return $false }
            if(Test-Path -LiteralPath $Worktree)
            {
                foreach($link in @(Get-MFLinkItem -Path $Worktree))
                {
                    #Only the link. On Windows, deleting a junction or link folder without recursing removes the link. On
                    #Linux and macOS, File.Delete is unlink, which removes a link to a folder and never what it points to
                    if($IsWindows){ $link.Item.Delete() }else{ [IO.File]::Delete($link.Item.FullName) }
                }
            }
            $null = git -C $Repository worktree unlock $Worktree 2>&1
            $output = git -C $Repository worktree remove --force $Worktree 2>&1
            if($LASTEXITCODE)
            {
                Write-Warning "Couldn't remove the snapshot at $($Worktree): $(($output | ForEach-Object { "$_" }) -join ' '). Invoke-MFPreFlight -RemoveSnapshots tries again"
                return $false
            }
            Write-Verbose "Removed the snapshot at $Worktree"
            $true
        }
        $comparison = if($IsWindows -or $IsMacOS){ [StringComparison]::OrdinalIgnoreCase }else{ [StringComparison]::Ordinal }
    }
    process{
        if($PSCmdlet.ParameterSetName -eq 'One')
        {
            $null = & $removeWorktree $Snapshot.RepositoryRoot $Snapshot.WorktreePath
            return
        }

        $top = "$(git -C $ProjectRoot rev-parse --show-toplevel 2>$null)".Trim()
        if($LASTEXITCODE -or !$top){ return }
        $folder = [IO.Path]::GetFullPath($SnapshotFolder).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar

        #git worktree list --porcelain: a block for each worktree, a worktree line, then others such as locked <reason>
        $entries = [Collections.Generic.List[hashtable]]::new()
        foreach($line in @(git -C $top worktree list --porcelain 2>$null))
        {
            if($line -match '^worktree (.+)$'){ $entries.Add(@{ Path = [IO.Path]::GetFullPath($Matches[1]).TrimEnd([IO.Path]::DirectorySeparatorChar); Reason = $null }) }
            elseif($line -match '^locked ?(.*)$' -and $entries.Count){ $entries[$entries.Count - 1].Reason = $Matches[1] }
        }
        #Ours by the lock's reason, or by where it is, for one that lost its lock. Where it is can't rest on comparing paths
        #alone, as git gives each worktree's real path: on macOS the temp folder is under /var, a link to /private/var, and on
        #Windows it can be given by a short name. So a folder of the same name in the snapshot folder is the same worktree
        #when its .git file is the same, as that names the worktree's own entry in the repository
        $sameWorktree = {
            param([string]$Path)
            if($Path.StartsWith($folder, $comparison)){ return $true }
            $here = Join-Path -Path $folder -ChildPath (Split-Path -Path $Path -Leaf) -AdditionalChildPath '.git'
            $there = Join-Path -Path $Path -ChildPath '.git'
            if(!(Test-Path -LiteralPath $here -PathType Leaf) -or !(Test-Path -LiteralPath $there -PathType Leaf)){ return $false }
            [IO.File]::ReadAllText($here) -eq [IO.File]::ReadAllText($there)
        }
        foreach($entry in $entries.Where({ "$($_.Reason)".StartsWith('ModuleForge preflight snapshot,') -or (& $sameWorktree $_.Path) }))
        {
            $process = $null
            $running = $false
            if($entry.Reason -match 'process (\d+) started (\d+)')
            {
                $process = [int]$Matches[1]
                $found = Get-Process -Id $process -ErrorAction Ignore
                if($found)
                {
                    #The same process, not a later one given its id. When its start time can't be read, assume it's running
                    $running = try{ $found.StartTime.ToUniversalTime().Ticks -eq [long]$Matches[2] }catch{ $true }
                }
            }
            $status = if($running){ 'Running' }elseif(& $removeWorktree $top $entry.Path){ 'Removed' }else{ 'Failed' }
            [PSCustomObject]@{ Path = $entry.Path; Process = $process; Status = $status }
        }
        $null = git -C $top worktree prune 2>&1
    }
}
