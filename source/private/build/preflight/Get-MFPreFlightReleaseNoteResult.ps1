function Get-MFPreFlightReleaseNoteResult
{

    <#
        .SYNOPSIS
            Preflight's ReleaseNotes check: the release notes a prerelease, or a stable release, would have now.

        .DESCRIPTION
            One of Invoke-MFPreFlight's checks, run in its own function so each can be read and tested alone. Returns the
            check's result, made with the context's NewResult. The context is the run's shared state, which
            Invoke-MFPreFlight builds once. This check reads:
                - Root, the project root, or the snapshot being checked
                - NewResult, the script block that makes a result
                - ReleaseNotes, Prerelease or Stable

        .EXAMPLE
            Get-MFPreFlightReleaseNoteResult -Context $context

            #### DESCRIPTION
            Run the ReleaseNotes check with the run's shared state, and return its result.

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
        $step = 'ReleaseNotes'
        $root = $Context.Root
        $newResult = $Context.NewResult
        $ReleaseNotes = $Context.ReleaseNotes
        Write-Verbose "Writing the $ReleaseNotes release notes for $root"
        try{
            Push-Location -LiteralPath $root
            $tags = @(Get-MFGitVersionTag -ErrorAction Stop)
            if($ReleaseNotes -eq 'Stable')
            {
                $since = $tags.Where({ !$_.Version.PreReleaseLabel }, 'First')[0].Tag
                $title = '# Complete Series Change Log'
                $range = if($since){ "_Everything since $since, the last stable release._" }else{ '_Everything so far, as there has been no stable release._' }
                $changeLog = Get-MFGitChangeLog -FromLastStable -ErrorAction Stop
            }else{
                $since = $tags[0].Tag
                $title = '# Prerelease Change Log'
                $range = if($since){ "_Changes since $since._" }else{ '_Everything so far, as there has been no release._' }
                $changeLog = Get-MFGitChangeLog -FromLastTag -ErrorAction Stop
            }
            $body = (($changeLog -join "`n") -replace '^# Change Log\s*', '' -replace '^# No relevant commit messages to convert to changelog', '_No conventional commits in this range._')
            $entries = @($body -split "`n" | Where-Object { $_ -match '^\s*- ' -and $_ -notmatch '^- \S+$' }).Count
            $notes = "$title`n$range`n`n$body"
            & $newResult $step 'Passed' "$($title.TrimStart('# ')) since $(if($since){ $since }else{ 'the first commit' }): $entries entries" $notes
        }catch{
            & $newResult $step 'Skipped' "No release notes, as git couldn't read the history: $($_.Exception.Message)"
        }finally{
            Pop-Location
        }
    }
}
