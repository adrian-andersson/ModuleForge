function Get-MFPreFlightCommitResult
{

    <#
        .SYNOPSIS
            Preflight's Commits check: whether each commit since the work began has a prefix the release notes list.

        .DESCRIPTION
            One of Invoke-MFPreFlight's checks, run in its own function so each can be read and tested alone. Returns the
            check's result, made with the context's NewResult. The context is the run's shared state, which
            Invoke-MFPreFlight builds once. This check reads:
                - Root, the project root, or the snapshot being checked
                - NewResult, the script block that makes a result
                - GetSince, the script block that finds where the work began
                - KnownPrefixes, the prefixes the project's release notes list

        .EXAMPLE
            Get-MFPreFlightCommitResult -Context $context

            #### DESCRIPTION
            Run the Commits check with the run's shared state, and return its result.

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
        $step = 'Commits'
        $root = $Context.Root
        $newResult = $Context.NewResult
        $getSince = $Context.GetSince
        $knownPrefixes = $Context.KnownPrefixes
        Write-Verbose "Checking the commits in $root"
        try{
            Push-Location -LiteralPath $root
            $since = & $getSince
            $range = if($since.Base){ "$($since.Base)..HEAD" }
            $from = $since.From
            $commits = @(Get-MFGitCommit -Range $range -ErrorAction Stop)
            #Problems lose a commit from the release notes, so they're a Warning. Notes are only advice: a long
            #subject reads poorly as a line in the notes, but nothing is lost, so it doesn't change the status
            $problems = [Collections.Generic.List[string]]::new()
            $notes = [Collections.Generic.List[string]]::new()
            foreach($commit in $commits)
            {
                $subject = "$($commit.Subject)"
                Write-Verbose "Checking commit $($commit.ShortHash): $subject"
                $body = "$($commit.Body)"
                $read = ConvertFrom-MFCommitMessage -Subject $subject -Body $body -ErrorAction Stop
                #Left out on purpose, as the changelog does, so not a problem
                if($read.Skipped){ continue }
                if(!$read.HasPrefix){ $problems.Add("$($commit.ShortHash) '$subject': no prefix, so it's left out of the release notes"); continue }
                #A breaking change is listed under Breaking Changes whatever its prefix, as the changelog does
                if(!$read.Breaking -and $read.Prefix -notin $knownPrefixes){ $problems.Add("$($commit.ShortHash) '$subject': $($read.Prefix): isn't a prefix this project knows, so it's left out of the release notes. Get-MFGitPrefixHelp lists them"); continue }
                if($subject.Length -gt 120){ $notes.Add("$($commit.ShortHash) '$subject': $($subject.Length) characters. 120 or fewer reads better as a line in the release notes, with the detail in the commit's body") }
            }
            $noteSummary = if($notes.Count){ ", and $($notes.Count) with a long subject" }
            if(!$commits)
            {
                & $newResult $step 'Passed' "No commits $from"
            }elseif($problems.Count){
                & $newResult $step 'Warning' "$($problems.Count) of $($commits.Count) commits $from would be left out of the release notes, with no prefix this project knows$noteSummary" @($problems + $notes)
            }else{
                #Not 'each in the release notes', as known prefixes such as chore: are left out on purpose
                & $newResult $step 'Passed' "$($commits.Count) commits $from, each with a prefix this project knows$noteSummary" @($notes)
            }
        }catch{
            & $newResult $step 'Skipped' "Couldn't read the commits, as git couldn't read the history: $($_.Exception.Message)"
        }finally{
            Pop-Location
        }
    }
}
