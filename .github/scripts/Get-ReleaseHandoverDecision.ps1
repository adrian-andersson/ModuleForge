<#
    .SYNOPSIS
        Decides who asked for a release on a merged pull request, and whether each of them counts.

    .DESCRIPTION
        The decision part of the Release Handover workflow, kept apart from the GitHub API so it can be tested
        with any mix of people and signals. The workflow reads the pull request, its timeline, its comments and
        their reactions, and passes them in. This calls nothing itself, apart from -Permission.

        Two signals ask for a release, and both must come after the release comment for the pull request's last
        commit, so neither can be a decision about earlier code:
          - the release label on the pull request, from whoever added it last, as the timeline records, if they
            added it after that comment
          - a rocket reaction on that comment, if it came before the merge

        Every signal is checked, so one that doesn't count can't hide one that does. A signal counts when its
        person has write access or above. Any number of signals still means one release.

    .EXAMPLE
        ./.github/scripts/Get-ReleaseHandoverDecision.ps1 -PullRequest $pr -LabelEvents $events -Comments $comments -Permission { param($Login) 'write' }

        Decides for one pull request, treating everyone as having write access.

        #### OUTPUT
        An object with Release, Requested, Signals and Notes.

    .OUTPUTS
        [PSCustomObject] - Release (true when at least one signal counts), Asked (true when anyone asked, even too
        early or too late),
        Requested (who asked, grouped by person, for messages), Signals (each with Via, Login, Permission and
        Counted) and Notes (why anything was left out)
#>
[CmdletBinding()]
PARAM(
    #The merged pull request: Number, HeadSha, MergedAt and Labels, the label names it has now
    [Parameter(Mandatory)]
    [PSCustomObject]$PullRequest,
    #The pull request's labeled events, oldest first: Label, Login and CreatedAt
    [Parameter()]
    [AllowEmptyCollection()]
    [PSCustomObject[]]$LabelEvents = @(),
    #The pull request's comments: Id, Author, Body, CreatedAt, and Reactions, each with Content, Login and CreatedAt
    [Parameter()]
    [AllowEmptyCollection()]
    [PSCustomObject[]]$Comments = @(),
    #Given a login, returns its access to the repository: admin, write, read or none
    [Parameter(Mandatory)]
    [scriptblock]$Permission,
    #The label that asks for a release. Matched without regard to case, as GitHub matches label names
    [Parameter()]
    [string]$LabelName = 'release',
    #The account that posts the release comment. A comment from anyone else isn't the release comment, whatever it says
    [Parameter()]
    [string]$CommentAuthor = 'github-actions[bot]'
)

$signals = [Collections.Generic.List[object]]::new()
$notes = [Collections.Generic.List[string]]::new()
#Someone asked, but too early or too late to count. Still worth saying so on the pull request
$askedOutOfTime = $false
$labelVia = "the $LabelName label"
$rocketVia = "a $([char]::ConvertFromUtf32(0x1F680))"

#The release comment for the pull request's last commit. The workflow replaces it on each new commit, so any other
#is left over from a replacement that failed, and only this one shows a signal came after the last commit
$marker = '<!-- moduleforge:release-handover sha=([0-9a-f]{40}) -->'
$comment = @($Comments | Where-Object { $_.Author -eq $CommentAuthor -and $_.Body -match $marker }) | Select-Object -Last 1
$current = $null
if($comment)
{
    $commentSha = [regex]::Match($comment.Body, $marker).Groups[1].Value
    if($commentSha -ne $PullRequest.HeadSha)
    {
        $notes.Add("The release comment is for $commentSha, not the pull request's last commit, $($PullRequest.HeadSha), so neither its reactions nor the label count")
    }else{
        $current = $comment
    }
}

if(@($PullRequest.Labels) -contains $LabelName)
{
    #Whoever added it last. A label removed and added again counts as the later
    $added = @($LabelEvents | Where-Object { $_.Label -ieq $LabelName }) | Select-Object -Last 1
    $who = if($added.Login){ $added.Login }else{ 'an unknown account' }
    if(!$current)
    {
        $askedOutOfTime = $true
        $notes.Add("Not counted: $labelVia from $who, as there's no release comment for the last commit to show it came after it")
    }elseif($added -and [datetime]$added.CreatedAt -le [datetime]$current.CreatedAt){
        #The workflow removes the label when it posts the comment, so this only happens if removing it failed
        $askedOutOfTime = $true
        $notes.Add("Not counted: $labelVia from $who, added before the release comment for the last commit")
    }else{
        $signals.Add([PSCustomObject]@{ Via = $labelVia; Login = $added.Login })
    }
}

if($current)
{
    foreach($reaction in @($current.Reactions | Where-Object { $_.Content -eq 'rocket' }))
    {
        if([datetime]$reaction.CreatedAt -gt [datetime]$PullRequest.MergedAt)
        {
            $askedOutOfTime = $true
            $notes.Add("Not counted: $rocketVia from $($reaction.Login), added after the merge")
            continue
        }
        $signals.Add([PSCustomObject]@{ Via = $rocketVia; Login = $reaction.Login })
    }
}

#Each person's access is looked up once, however many signals they gave
$access = @{}
foreach($signal in $signals)
{
    if(!$signal.Login){ $signal | Add-Member -NotePropertyName Permission -NotePropertyValue 'none'; $signal | Add-Member -NotePropertyName Counted -NotePropertyValue $false; continue }
    if(!$access.ContainsKey($signal.Login)){ $access[$signal.Login] = "$(& $Permission $signal.Login)".Trim() }
    #Anything but a known level, such as nothing or an error, is none, so a failed lookup never counts
    $level = if($access[$signal.Login] -in 'admin','maintain','write','triage','read'){ $access[$signal.Login].ToLower() }else{ 'none' }
    $signal | Add-Member -NotePropertyName Permission -NotePropertyValue $level
    #The permission API reports maintain as write, and triage as read, but a level above write counts either way
    $signal | Add-Member -NotePropertyName Counted -NotePropertyValue ($level -in 'admin','maintain','write')
}
foreach($signal in @($signals | Where-Object { !$_.Counted }))
{
    $notes.Add("Not counted: $($signal.Via) from $(if($signal.Login){ $signal.Login }else{ 'an unknown account' }), who $(if($signal.Permission -eq 'none'){ 'doesn''t have write access' }else{ "has $($signal.Permission) access, not write" })")
}

#Grouped by person, in the order they first appear, such as: alice (the release label and a rocket emoji) and bob (a rocket emoji)
$counted = @($signals | Where-Object { $_.Counted })
$people = foreach($group in ($counted | Group-Object -Property Login | Sort-Object -Property { $counted.Login.IndexOf($_.Name) }))
{
    $ways = @($group.Group.Via | Select-Object -Unique)
    $joined = if($ways.Count -gt 1){ "$(($ways | Select-Object -SkipLast 1) -join ', ') and $($ways[-1])" }else{ $ways[0] }
    "$($group.Name) ($joined)"
}
$people = @($people)
$requested = if($people.Count -gt 1){ "$(($people | Select-Object -SkipLast 1) -join ', ') and $($people[-1])" }elseif($people.Count){ $people[0] }else{ '' }

[PSCustomObject]@{
    Release   = [bool]$counted.Count
    Asked     = [bool]$signals.Count -or $askedOutOfTime
    Requested = $requested
    Signals   = @($signals)
    Notes     = @($notes)
}
