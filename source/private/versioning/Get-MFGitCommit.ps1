function Get-MFGitCommit
{
    <#
        .SYNOPSIS
            Reads the commits in a range of git history, with their author, message and the pull request each came in through.

        .DESCRIPTION
            Returns one object per commit, newest first, leaving out merge commits. The pull request is worked out from:
              - a GitHub merge, 'Merge pull request #12 from ...', for every commit it brought in
              - an Azure DevOps merge or squash, 'Merged PR 12: ...'
              - a GitHub squash, whose subject ends with ' (#12)'
            A squash's own marker is taken off the subject, so the subject starts with its prefix again.

            Get-MFGitChangeLog uses it to build each section of the changelog.

        .EXAMPLE
            Get-MFGitCommit -Range 'v1.0.0..v1.1.0'

            Hash        : 95a23ed0c1f6...
            ShortHash   : 95a23ed
            Author      : Adrian Andersson
            Subject     : feat: CrossPlatform Project Rules
            Body        :
            PullRequest : 100
            PullRequestSource : GitHub

        .OUTPUTS
            [PSCustomObject] - Hash, ShortHash, Author, Subject, Body, PullRequest and PullRequestSource for each commit

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #A git revision range, such as v1.0.0..v1.1.0 or v1.1.0..HEAD. Everything reachable from HEAD when not given
        [Parameter()]
        [string]$Range
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        #Fields and records are split with unit and record separators, which don't appear in commit messages.
        #Git writes them from its %x1f and %x1e escapes, so the command line itself stays plain text
        $fieldSeparator = [char]0x1f
        $recordSeparator = [char]0x1e
        $rangeArgument = if($Range){ $Range }else{ 'HEAD' }
    }
    process{
        #A repository with no commits yet has no HEAD to read from, and git log would write its own error for each call.
        #Read from git's output, not $LASTEXITCODE, which a git stood in for by a function in tests never sets
        if(!$Range -and @(git rev-parse --verify HEAD 2>&1 | Where-Object { $_ -is [Management.Automation.ErrorRecord] -and "$_" -match '^fatal:' }).Count)
        {
            write-verbose 'There are no commits to read yet'
            return
        }
        #Git writes UTF-8. Read it as UTF-8, so names and messages outside ASCII come through intact on every platform
        $previousEncoding = [Console]::OutputEncoding
        try{
            [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

            write-verbose "Reading the commits and merges in $rangeArgument"
            $log = (@(git log $rangeArgument --format=%H%x1f%P%x1f%h%x1f%an%x1f%s%x1f%b%x1e) -join "`n")
            $records = @($log -split $recordSeparator | ForEach-Object { $_.Trim("`r","`n") } | Where-Object { $_ })

            write-verbose 'Reading the merges, to find the pull request each commit came in through'
            $pullRequestByCommit = @{}
            $parentsOf = @{}
            foreach($record in $records){ $hash, $parents, $null = $record -split $fieldSeparator, 3; $parentsOf[$hash] = @($parents -split ' ' | Where-Object { $_ }) }
            #Every commit in the range reachable from one, and not in -Except. Worked out here, as asking git takes a process
            #for each merge. A commit outside the range has none inside it behind it, so the walk stops there
            $getReachable = {
                param([string]$From, [System.Collections.Generic.HashSet[string]]$Except)
                $found = [System.Collections.Generic.HashSet[string]]::new()
                $waiting = [System.Collections.Generic.Stack[string]]::new()
                $waiting.Push($From)
                while($waiting.Count)
                {
                    $commit = $waiting.Pop()
                    if(!$parentsOf.ContainsKey($commit) -or $Except.Contains($commit) -or !$found.Add($commit)){ continue }
                    foreach($parent in $parentsOf[$commit]){ $waiting.Push($parent) }
                }
                , $found
            }
            #What the branch already had before the merge being read, and the commit that was read up to. Oldest first, so it
            #only grows from one merge to the next, and a long history isn't walked again for each. The newest merge to bring
            #a commit in is the one that counts, and is read last
            $already = [System.Collections.Generic.HashSet[string]]::new()
            $readTo = ''
            for($at = $records.Count - 1; $at -ge 0; $at--)
            {
                $merge = $records[$at]
                $hash, $parents, $null, $null, $subject, $null = $merge -split $fieldSeparator, 6
                #A merge is a commit with more than one parent
                if($parents -notmatch ' '){ continue }
                Write-Verbose "Reading merge commit $hash"
                $pullRequest = $null
                if($subject -match '^Merge pull request #(?<number>\d+) '){
                    $pullRequest = [PSCustomObject]@{ Number = [int]$Matches.number; Source = 'GitHub' }
                }elseif($subject -match '^Merged PR (?<number>\d+):'){
                    $pullRequest = [PSCustomObject]@{ Number = [int]$Matches.number; Source = 'AzureDevOps' }
                }
                $parentList = @($parents -split ' ' | Where-Object { $_ })
                if(!$pullRequest -or $parentList.Count -lt 2){ continue }
                #The commits the pull request brought in: reachable from the branch it merged, but not from where it merged into
                $onto = $parentList[0]
                $new = & $getReachable $onto $already
                $followsOn = $onto -eq $readTo -or @($new).Where({ $parentsOf[$_] -contains $readTo }, 'First').Count
                if($followsOn){ $already.UnionWith($new) }else{ $already = & $getReachable $onto ([System.Collections.Generic.HashSet[string]]::new()) }
                $readTo = $onto
                foreach($brought in (& $getReachable $parentList[1] $already)){ $pullRequestByCommit[$brought] = $pullRequest }
            }
        }finally{
            [Console]::OutputEncoding = $previousEncoding
        }

        foreach($record in $records)
        {
            $hash, $parents, $shortHash, $author, $subject, $body = $record -split $fieldSeparator, 6
            if($parents -match ' '){ continue }
            $pullRequest = $pullRequestByCommit[$hash]
            if($subject -match '^Merged PR (?<number>\d+):\s*(?<rest>.*)$'){
                #An Azure DevOps squash
                $pullRequest = [PSCustomObject]@{ Number = [int]$Matches.number; Source = 'AzureDevOps' }
                $subject = $Matches.rest
            }elseif($subject -match '^(?<rest>.*\S)\s+\(#(?<number>\d+)\)$'){
                #A GitHub squash
                $pullRequest = [PSCustomObject]@{ Number = [int]$Matches.number; Source = 'GitHub' }
                $subject = $Matches.rest
            }
            [PSCustomObject]@{
                Hash              = $hash
                ShortHash         = $shortHash
                Author            = $author
                Subject           = $subject
                Body              = "$body".Trim()
                PullRequest       = if($pullRequest){ $pullRequest.Number }
                PullRequestSource = if($pullRequest){ $pullRequest.Source }
            }
        }
    }
}
