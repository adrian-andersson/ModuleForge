function Get-MFPreFlightNextReleaseResult
{
    <#
        .SYNOPSIS
            Preflight's NextRelease check: the Release choice the changes need, and whether the tags it's from are up to date.

        .DESCRIPTION
            One of Invoke-MFPreFlight's checks, run in its own function so each can be read and tested alone. Returns the
            check's result, made with the context's NewResult. The context is the run's shared state, which
            Invoke-MFPreFlight builds once. This check reads:
                - Root, the project root, or the snapshot being checked
                - NewResult, the script block that makes a result
            The choice comes from the version tags here. A release makes its tag on the server, so it isn't here until the next
            fetch, and the choice can be from the release before. So the remote is asked for its tags, and a newer one makes the
            check a Warning. Build and Release fetches every tag itself, so it's never wrong there. A remote that can't be
            reached isn't mentioned, as being offline isn't a fault.

        .EXAMPLE
            Get-MFPreFlightNextReleaseResult -Context $context

            #### DESCRIPTION
            Run the NextRelease check with the run's shared state, and return its result.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The run's shared state, from Invoke-MFPreFlight
        [Parameter(Mandatory)]
        [hashtable]$Context
    )
    process{
        $step = 'NextRelease'
        $root = $Context.Root
        $newResult = $Context.NewResult
        Write-Verbose "Working out the next release for $root"
        try{
            $next = Get-MFNextRelease -ModulePath $root -ErrorAction Stop
        }catch{
            & $newResult $step 'Skipped' "Couldn't work it out, as git couldn't read the history: $($_.Exception.Message)"
            return
        }
        $latest = if($next.Latest){ ConvertTo-MFSemver -InputObject $next.Latest }
        $newer = @(Get-MFRemoteVersionTag -ModulePath $root).Where({ $_ -and (!$latest -or $_.Version -gt $latest) })
        if(!$newer)
        {
            & $newResult $step 'Passed' $next.Summary $next
            return
        }
        $here = if($next.Latest){ "the newest here is $($next.Latest)" }else{ 'there are none here' }
        & $newResult $step 'Warning' "The version tags here are behind: the remote has $($newer[0].Tag), and $here. Run git fetch --tags, then preflight again. From the tags here: $($next.Summary)" $next -Suggestion 'git fetch --tags'
    }
}
