<#
    .SYNOPSIS
        Summarise a branch's commits as the release notes will read them, for a pull request comment.

    .DESCRIPTION
        Reads the commits since the branch left -Base, and sorts each one the way ModuleForge's changelog does:
          - a ! after the prefix, or a BREAKING CHANGE: line in the body, is a breaking change, whatever its prefix
          - a prefix the project lists, such as feat: or fix:, goes under its heading
          - a prefix the project knows but leaves out, such as chore:, is left out on purpose
          - a skip-changelog: true line in the body leaves the commit out on purpose
          - no prefix, or a prefix the project doesn't know, leaves the commit out, which may be a mistake, so it's named to check

        The report has a table of how many commits went each way, names the commits to check, says
        what kind of release the branch needs, and previews its release notes.

        Standalone, so CI can run it without installing ModuleForge. It reads the project's changeLogTypes from
        moduleForgeConfig.xml, and keeps its own copy of ModuleForge's default prefixes, from Get-MFChangeLogPrefix.
        Merge commits are left out, and a squash's ' (#12)' or 'Merged PR 12:' is read past, as the changelog does.

        Advisory only. It never throws for what it finds, only when git or the project can't be read.

    .EXAMPLE
        .\scripts\Get-MFCommitSummary.ps1 -Base origin/main

        Summarise the commits on this branch since it left main.

    .EXAMPLE
        (.\scripts\Get-MFCommitSummary.ps1 -Base origin/main).Report

        Show the same markdown report CI posts to a pull request.

    .OUTPUTS
        [PSCustomObject] - Commits, Counts, LeftOut, Release (major, minor, patch or none) and Report (markdown)

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
PARAM(
    #The branch the pull request goes into, such as origin/main. The commits counted are those since HEAD left it
    [Parameter(Mandatory)]
    [string]$Base,
    #Root path of the project. Walks up from this script's directory to moduleForgeConfig.xml by default
    [Parameter()]
    [string]$ProjectPath,
    #Where to save the markdown report. Nothing is saved if this is omitted
    [Parameter()]
    [string]$ReportPath,
    #Most commits named in each list of the report
    [Parameter()]
    [ValidateRange(1,100)]
    [int]$Top = 20
)

if(!$ProjectPath)
{
    #Walk up from this script's directory to find moduleForgeConfig.xml
    $searchPath = $PSScriptRoot
    while($searchPath)
    {
        if(Get-ChildItem -LiteralPath $searchPath -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq 'moduleForgeConfig.xml' })
        {
            $ProjectPath = $searchPath
            break
        }
        $parent = Split-Path $searchPath -Parent
        if($parent -eq $searchPath){ break }
        $searchPath = $parent
    }
    if(!$ProjectPath)
    {
        throw "Unable to locate 'moduleForgeConfig.xml' in '$PSScriptRoot' or any parent directory. Is this a ModuleForge project?"
    }
}
$ProjectPath = (Resolve-Path -LiteralPath $ProjectPath -ErrorAction Stop).Path
Write-Verbose "Project root: $ProjectPath"

#ModuleForge's default prefixes, as Get-MFChangeLogPrefix has them. A test checks the two agree
$prefixes = [ordered]@{
    feat     = @{ Heading = 'New Features'; Included = $true }
    fix      = @{ Heading = 'Bug Fixes'; Included = $true }
    perf     = @{ Heading = 'Performance Improvements'; Included = $true }
    refactor = @{ Heading = 'Code Rewrite/Refactor'; Included = $true }
    docs     = @{ Heading = 'Documentation Changes'; Included = $true }
    chore    = @{ Heading = 'Chores'; Included = $false }
    ci       = @{ Heading = 'CI and Pipeline Changes'; Included = $false }
    test     = @{ Heading = 'Testing'; Included = $false }
}

#The project's changes to the defaults: prefix = $true, $false or a heading. Anything else is skipped, as Get-MFChangeLogPrefix does
$configFile = Get-ChildItem -LiteralPath $ProjectPath -File | Where-Object { $_.Name -ieq 'moduleForgeConfig.xml' } | Select-Object -First 1
$change = if($configFile){ (Import-Clixml -LiteralPath $configFile.FullName).changeLogTypes }
if($change -is [hashtable])
{
    foreach($key in @($change.Keys | Sort-Object))
    {
        $prefix = "$key"
        $value = $change[$key]
        if($prefix -cnotmatch '^[a-z][a-z0-9-]*$'){ continue }
        if($value -is [bool])
        {
            if($prefixes.Contains($prefix)){ $prefixes[$prefix].Included = $value }
        }elseif($value -is [string] -and $value.Trim()){
            $prefixes[$prefix] = @{ Heading = $value.Trim(); Included = $true }
        }
    }
}

#Git writes UTF-8. Read it as UTF-8, so names and messages outside ASCII come through intact on every platform
$previousEncoding = [Console]::OutputEncoding
try
{
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    Push-Location -LiteralPath $ProjectPath
    $mergeBase = "$(git merge-base HEAD $Base 2>$null)".Trim()
    if(!$mergeBase)
    {
        throw "Couldn't find where this branch left $Base. Is it fetched, with the full history, such as fetch-depth: 0?"
    }
    $log = (@(git log "$mergeBase..HEAD" --no-merges --format=%h%x1f%s%x1f%b%x1e) -join "`n")
}
finally
{
    Pop-Location
    [Console]::OutputEncoding = $previousEncoding
}

$subjectPattern = '^(?<type>[A-Za-z]+)(?:\((?<scope>[^()]*)\))?(?<breaking>!)?\s*:\s*(?<message>\S.*?)\s*$'
$commits = foreach($record in ($log -split [char]0x1e))
{
    $record = $record.Trim("`r","`n")
    if(!$record){ continue }
    $shortHash, $subject, $body = $record -split [char]0x1f, 3
    #A squash's own marker, as the changelog reads past it
    if($subject -match '^Merged PR \d+:\s*(?<rest>.*)$'){ $subject = $Matches.rest }
    elseif($subject -match '^(?<rest>.*\S)\s+\(#\d+\)$'){ $subject = $Matches.rest }

    $item = [ordered]@{ ShortHash = $shortHash; Subject = $subject; Prefix = $null; Scope = $null; Message = $null; Outcome = $null; Heading = $null }
    if("$body" -match '(?im)^skip-changelog:\s*true\s*$')
    {
        $item.Outcome = 'Skipped'
    }elseif($subject -notmatch $subjectPattern){
        $item.Outcome = 'NoPrefix'
    }else{
        $item.Prefix = $Matches.type.ToLowerInvariant()
        $item.Scope = "$($Matches.scope)".Trim()
        $item.Message = $Matches.message
        if($Matches.breaking -or "$body" -match '(?m)^BREAKING[ -]CHANGE:\s*\S'){
            $item.Outcome = 'Breaking'
            $item.Heading = 'Breaking Changes'
        }elseif(!$prefixes.Contains($item.Prefix)){
            $item.Outcome = 'UnknownPrefix'
        }elseif($prefixes[$item.Prefix].Included){
            $item.Outcome = 'Listed'
            $item.Heading = $prefixes[$item.Prefix].Heading
        }else{
            $item.Outcome = 'LeftOut'
        }
    }
    [PSCustomObject]$item
}
$commits = @($commits)

#Commit text was written in the pull request, so it can't add HTML, break a table or mention anyone
$escape = {
    param([string]$Text, [switch]$Cell)
    $Text = $Text -replace '<','&lt;' -replace '>','&gt;' -replace '@',"@$([char]0x200B)"
    if($Cell){ $Text = $Text -replace '\\','\\' -replace '\|','\|' -replace '`',"'" }
    $Text
}
$plural = { param([int]$Count, [string]$Word) "$Count $Word$(if($Count -ne 1){ 's' })" }

$mistakes = @($commits.Where({ $_.Outcome -in 'NoPrefix','UnknownPrefix' }))
$breaking = @($commits.Where({ $_.Outcome -eq 'Breaking' })).Count
$features = @($commits.Where({ $_.Outcome -ne 'Breaking' -and $_.Prefix -eq 'feat' -and $_.Outcome -ne 'Skipped' })).Count
$inNotes = $breaking + @($commits.Where({ $_.Outcome -eq 'Listed' })).Count
$onPurpose = @($commits.Where({ $_.Outcome -in 'LeftOut','Skipped' })).Count
#A branch with nothing for the release notes, and nothing to check, needs no release of its own
$release = if(!$commits -or (!$inNotes -and !$mistakes -and !$features)){ 'none' }elseif($breaking){ 'major' }elseif($features){ 'minor' }else{ 'patch' }

#One row per prefix used, in the order changelog sections come, then the commits that aren't under a prefix
$rows = [Collections.Generic.List[string]]::new()
if($breaking){ $rows.Add("| ⚠️ Breaking changes | $breaking | Yes, at the top |") }
foreach($prefix in $prefixes.Keys)
{
    $count = @($commits.Where({ $_.Prefix -eq $prefix -and $_.Outcome -in 'Listed','LeftOut' })).Count
    if(!$count){ continue }
    $listed = if($prefixes[$prefix].Included){ "Yes, under $(& $escape $prefixes[$prefix].Heading -Cell)" }else{ 'No, on purpose' }
    $rows.Add("| ``$prefix`` | $count | $listed |")
}
$unknown = @($commits.Where({ $_.Outcome -eq 'UnknownPrefix' })).Count
$noPrefix = @($commits.Where({ $_.Outcome -eq 'NoPrefix' })).Count
$skipped = @($commits.Where({ $_.Outcome -eq 'Skipped' })).Count
if($unknown){ $rows.Add("| ⚠️ A prefix this project doesn't know | $unknown | No, check it |") }
if($noPrefix){ $rows.Add("| ⚠️ No prefix | $noPrefix | No, check it |") }
if($skipped){ $rows.Add("| ``skip-changelog: true`` | $skipped | No, on purpose |") }

$status = if(!$commits){
    "✅ **No commits** since this branch left ``$(& $escape $Base -Cell)``"
}elseif($mistakes){
    "⚠️ **$(& $plural $mistakes.Count 'commit') of $($commits.Count) would be left out of the release notes, with no prefix this project knows**"
}else{
    $where = if(!$onPurpose){ if($commits.Count -eq 1){ 'in the release notes' }else{ 'each in the release notes' } }
        elseif(!$inNotes){ 'left out of the release notes on purpose' }
        else{ "$inNotes in the release notes, $onPurpose left out on purpose" }
    "✅ **$(& $plural $commits.Count 'commit')**, $where"
}
#Commits with no prefix it knows can't be counted, so the release line says so, rather than claim more than it can tell
$known = $commits.Count - $mistakes.Count
$uncounted = if($mistakes){ ". Not counted: $(& $plural $mistakes.Count 'commit') with no prefix this project knows, so check $(if($mistakes.Count -eq 1){ 'it' }else{ 'them' }) before choosing the release" }
$releaseLine = switch($release)
{
    'major' { "**Release:** $(& $plural $breaking 'breaking change'), so the next release starts a new major version$uncounted" }
    'minor' { "**Release:** $(& $plural $features 'new feature'), so the next release is at least a new minor version$uncounted" }
    'patch' {
        if(!$mistakes){ '**Release:** no new features or breaking changes, so a patch is recommended' }
        elseif($known){ "**Release:** no new features or breaking changes in the $(& $plural $known 'commit') with a prefix this project knows, so a patch is recommended$uncounted" }
        else{ "**Release:** none of the commits has a prefix this project knows, so it can't recommend one$uncounted" }
    }
    'none'  { if($commits){ '**Release:** nothing here for the release notes, so it needs no release of its own' } }
}

#The release notes as the changelog lays them out: breaking changes, then each heading, commits with no scope first, then each scope
$notes = [Collections.Generic.List[string]]::new()
$sections = @('Breaking Changes') + @($prefixes.Keys | Where-Object { $prefixes[$_].Included } | ForEach-Object { $prefixes[$_].Heading })
foreach($heading in ($sections | Select-Object -Unique))
{
    $inSection = @($commits.Where({ $_.Heading -eq $heading }))
    if(!$inSection){ continue }
    $notes.Add('')
    $notes.Add("#### $(& $escape $heading)")
    $notes.Add('')
    $inSection.Where({ !$_.Scope }).ForEach({ $notes.Add("- $(& $escape $_.Message)") })
    foreach($scopeGroup in ($inSection.Where({ $_.Scope }) | Group-Object -Property { $_.Scope.ToLowerInvariant() } | Sort-Object -Property Name))
    {
        $notes.Add("- $(& $escape $scopeGroup.Group[0].Scope)")
        $scopeGroup.Group.ForEach({ $notes.Add("  - $(& $escape $_.Message)") })
    }
}

$report = [Collections.Generic.List[string]]::new()
$report.Add('### 📝 Commit Summary')
$report.Add('')
$report.Add($status)
if($commits)
{
    $report.Add('')
    $report.Add('| Commits | Count | In the release notes |')
    $report.Add('|-|-|-|')
    foreach($row in $rows){ $report.Add($row) }
    $report.Add('')
    $report.Add($releaseLine)
}
if($mistakes)
{
    $report.Add('')
    $report.Add('#### ⚠️ Not in the release notes: check these')
    $report.Add('')
    $report.Add('| Commit | Subject |')
    $report.Add('|-|-|')
    $mistakes | Select-Object -First $Top | ForEach-Object { $report.Add("| $(& $escape $_.ShortHash -Cell) | $(& $escape $_.Subject -Cell) |") }
    if($mistakes.Count -gt $Top){ $report.Add(''); $report.Add("_And $($mistakes.Count - $Top) more._") }
    $report.Add('')
    $report.Add("_If one belongs in the release notes, reword it with a prefix this project knows, such as ``feat:`` or ``fix:``. ``Get-MFGitPrefixHelp`` lists them. If it's meant to be left out, ``chore:`` or a ``skip-changelog: true`` line says so._")
}
if($notes.Count)
{
    $report.Add('')
    $report.Add('<details><summary>📄 Release notes preview</summary>')
    foreach($line in $notes){ $report.Add($line) }
    $report.Add('')
    $report.Add('</details>')
}elseif($commits){
    $report.Add('')
    $report.Add('_Nothing from this branch will be in the release notes._')
}
$report.Add('')
$report.Add('_Advisory only. Merge with a merge commit, not a squash, so each commit reaches the release notes as it reads here._')
$reportText = ($report -join "`n") + "`n"

if($ReportPath)
{
    $reportText | Out-File -FilePath $ReportPath -Encoding utf8
}

[PSCustomObject]@{
    Commits = $commits.Count
    Counts  = [PSCustomObject]@{
        Breaking      = $breaking
        Listed        = @($commits.Where({ $_.Outcome -eq 'Listed' })).Count
        LeftOut       = @($commits.Where({ $_.Outcome -eq 'LeftOut' })).Count
        Skipped       = $skipped
        NoPrefix      = $noPrefix
        UnknownPrefix = $unknown
    }
    LeftOut = @($mistakes | ForEach-Object { "$($_.ShortHash) $($_.Subject)" })
    Release = $release
    Report  = $reportText
}
