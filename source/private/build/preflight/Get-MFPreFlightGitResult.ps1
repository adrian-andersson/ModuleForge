function Get-MFPreFlightGitResult
{

    <#
        .SYNOPSIS
            Preflight's Git result, for a project whose git history can't be read: what's missing, and what to do.

        .DESCRIPTION
            Said once, before the other checks, rather than by each check that reads the history. Those are skipped when there's
            no repository, and the result names them. A repository with no commits yet still runs them.

        .EXAMPLE
            Get-MFPreFlightGitResult -Git (Get-MFGitReadiness -ModulePath $root) -Skipped 'Commits','NextRelease' -NewResult $newResult

            #### DESCRIPTION
            The warning for a new project that isn't a repository yet.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #What's missing, from Get-MFGitReadiness
        [Parameter(Mandatory)]
        [PSCustomObject]$Git,
        #The checks being run that read the history
        [Parameter()]
        [AllowEmptyCollection()]
        [string[]]$Skipped = @(),
        #The script block that makes a result, from Invoke-MFPreFlight
        [Parameter(Mandatory)]
        [scriptblock]$NewResult
    )
    process{
        write-verbose "git isn't ready: $($Git.State)"
        $named = if($Skipped.Count -gt 1){ "$($Skipped[0..($Skipped.Count - 2)] -join ', ') and $($Skipped[-1]) are" }else{ "$Skipped is" }
        $consequence = if($Git.State -eq 'NoCommits'){ "so there's nothing yet to compare your work with" }
            elseif($Skipped.Count){ "so $named skipped. The other checks don't need git" }
            else{ "which the checks being run don't need" }
        & $NewResult 'Git' 'Warning' "$($Git.Reason), $consequence. $($Git.Fix)" -Suggestion $Git.Fix
    }
}
