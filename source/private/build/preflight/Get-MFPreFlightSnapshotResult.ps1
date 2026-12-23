function Get-MFPreFlightSnapshotResult
{

    <#
        .SYNOPSIS
            Preflight's Snapshot step: makes the copy -Snapshot checks, or removes the copies earlier runs left.

        .DESCRIPTION
            With -RemoveSnapshots, removes the snapshots of runs that ended without removing them, and leaves those whose
            run is still going. Otherwise makes a snapshot of the project, a git worktree with the uncommitted work copied in.

            Returns the step's result, made with NewResult, and the snapshot made, if one was. Invoke-MFPreFlight checks the
            snapshot when there is one, and runs no checks when there isn't: -RemoveSnapshots never checks, and -Snapshot
            never checks the project itself instead.

        .EXAMPLE
            Get-MFPreFlightSnapshotResult -Root C:\Projects\MyModule -NewResult $newResult

            #### DESCRIPTION
            Make a snapshot of MyModule, and return the Snapshot result and the snapshot.

        .EXAMPLE
            Get-MFPreFlightSnapshotResult -Root C:\Projects\MyModule -NewResult $newResult -RemoveSnapshots

            #### DESCRIPTION
            Remove the snapshots earlier runs left, and return the Snapshot result, with no snapshot.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's root
        [Parameter(Mandatory)]
        [string]$Root,
        #Invoke-MFPreFlight's script block that makes a result
        [Parameter(Mandatory)]
        [scriptblock]$NewResult,
        #Remove the snapshots earlier runs left, rather than make one
        [switch]$RemoveSnapshots
    )
    process{
        if($RemoveSnapshots)
        {
            Write-Verbose "Removing the snapshots earlier runs left in $Root"
            $found = @(Remove-MFPreFlightSnapshot -ProjectRoot $Root -Stale -Confirm:$false)
            $removed = $found.Where({ $_.Status -eq 'Removed' }).Count
            $running = $found.Where({ $_.Status -eq 'Running' }).Count
            $notRemoved = $found.Where({ $_.Status -eq 'Failed' }).Count
            $summary = "Removed $removed snapshot$(if($removed -ne 1){ 's' }) left by a run that ended, and left $running whose run is still going$(if($notRemoved){ ". $notRemoved couldn't be removed" })"
            $result = & $NewResult 'Snapshot' $(if($notRemoved){ 'Warning' }else{ 'Passed' }) $summary @($found | ForEach-Object { "$($_.Status): $($_.Path)" })
            return [PSCustomObject]@{ Result = $result; Snapshot = $null }
        }

        Write-Verbose "Making a snapshot of $Root"
        $made = $null
        try{
            $made = New-MFPreFlightSnapshot -ProjectRoot $Root -Confirm:$false -ErrorAction Stop
        }catch{
            $why = $_.Exception.Message
        }
        if(!$made)
        {
            #A new project, with no repository or no commits yet, is the usual reason, so it's told what to do
            $git = Get-MFGitReadiness -ModulePath $Root
            $fix = if($git.State -ne 'Ready'){ " $($git.Fix), or run without -Snapshot." }
            $result = & $NewResult 'Snapshot' 'Failed' "Snapshots aren't available for this project: $why.$fix Nothing was checked, as -Snapshot never checks the project itself instead"
            return [PSCustomObject]@{ Result = $result; Snapshot = $null }
        }
        #What was checked, so a result can be matched to the work it came from
        $detail = @(
            $made.Copied | ForEach-Object { "Copied: $_" }
            $made.Removed | ForEach-Object { "Removed: $_" }
            $made.Links | ForEach-Object { "Linked: $_" }
            $made.Refused | ForEach-Object { "Not linked: $_" }
        )
        $onBranch = if($made.Branch){ " on $($made.Branch)" }
        $summary = "Checking a snapshot of $($made.ShortCommit)$onBranch, with $(@($made.Copied).Count) uncommitted files copied and $(@($made.Removed).Count) removed. The project can be changed while the checks run"
        $status = 'Passed'
        if($made.Refused)
        {
            $status = 'Warning'
            $summary += ". $(@($made.Refused).Count) links point outside the repository, so they aren't in the snapshot, and checks that need them may skip"
        }
        [PSCustomObject]@{ Result = (& $NewResult 'Snapshot' $status $summary $detail); Snapshot = $made }
    }
}
