function Test-MFCommitMessage
{
    <#
        .SYNOPSIS
            Checks a commit message before you commit: will the release notes list it, and under which heading

        .DESCRIPTION
            Reads a commit message as the changelog will, with the project's own prefixes from changeLogTypes, and says
            where it ends up:
              - In the release notes, under its heading, or under Breaking Changes for a ! or a BREAKING CHANGE: line
              - Left out on purpose, for a prefix the project leaves out, such as chore:, or a skip-changelog: true line
              - Left out, perhaps by mistake, for no prefix, or a prefix the project doesn't know, with a suggestion.
                A prefix with no colon after it, and a revert, each get a reason of their own

            Valid is $false only for a mistake. A subject over 120 characters is valid, with a note, as it reads poorly
            as a line in the release notes.

            A fix: whose scope is a function that didn't exist at the last version tag gets feat: as its suggestion, as
            nobody has had the function yet: its fix is part of the feat that adds it. It's still valid.

            The subject is the first line. Anything after it is the body. Outside a ModuleForge project, it uses the
            default prefixes, as Get-MFGitPrefixHelp does.

            -Range checks every commit in a git range at once, such as a branch's commits, leaving out merges, newest
            first, each with its short hash as Commit.

            -AsJson returns every result as one JSON array, even for one message, for a script or an AI assistant.
            Get-MFVersion -Schema Test-MFCommitMessage gives its shape.

        .EXAMPLE
            Test-MFCommitMessage 'feat(Get-Thing): adds -Force'

            #### DESCRIPTION
            Checks a subject before committing it.

            #### OUTPUT
            Valid          : True
            Subject        : feat(Get-Thing): adds -Force
            Outcome        : Listed
            Heading        : New Features
            Prefix         : feat
            Scope          : Get-Thing
            Breaking       : False
            Reason         : Listed under New Features, in a Get-Thing bullet
            Suggestion     :
            Notes          : {}

        .EXAMPLE
            Test-MFCommitMessage 'feature: adds -Force'

            #### DESCRIPTION
            A prefix the project doesn't know, so it would be left out of the release notes.

            #### OUTPUT
            Valid          : False
            Outcome        : UnknownPrefix
            Reason         : feature: isn't a prefix this project knows, so it's left out of the release notes
            Suggestion     : feat: adds -Force

        .EXAMPLE
            git log -1 --format=%B | Out-String | Test-MFCommitMessage

            #### DESCRIPTION
            Checks the last commit's message, subject and body.

        .EXAMPLE
            Test-MFCommitMessage -Range main..HEAD | Where-Object { !$_.Valid -or $_.Suggestion }

            #### DESCRIPTION
            Checks every commit on the current branch, and shows the ones to fix or reconsider before pushing.

        .EXAMPLE
            Test-MFCommitMessage 'feat(Get-Thing): adds -Force' -AsJson

            #### DESCRIPTION
            The same check, as JSON: an array with one result for each message or commit.

            #### OUTPUT
            [
              {
                "Valid": true,
                "Subject": "feat(Get-Thing): adds -Force",
                "Outcome": "Listed",
                "Heading": "New Features",
                ...
              }
            ]

        .OUTPUTS
            [PSCustomObject] - Valid, Subject, Outcome (Listed, Breaking, LeftOut, Skipped, NoPrefix or UnknownPrefix),
            Heading, Prefix, Scope, Breaking, Reason, Suggestion, Notes and Commit (the short hash, with -Range)
            [string] - with -AsJson, a JSON array of the same

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(DefaultParameterSetName = 'Message')]
    [OutputType([PSCustomObject])]
    PARAM(
        #The commit message: its subject, and optionally a blank line and a body
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ParameterSetName = 'Message')]
        [AllowEmptyString()]
        [string]$Message,
        #A git range whose commits to check, such as main..HEAD for the current branch's. Merges are left out
        [Parameter(Mandatory, ParameterSetName = 'Range')]
        [ValidateNotNullOrEmpty()]
        [string]$Range,
        #Where to look for the project, for its prefixes. The current folder by default
        [Parameter()]
        [string]$ModulePath = $(Get-Location).Path,
        #Return every result as one JSON array, for a script or an AI assistant to read
        [Parameter()]
        [switch]$AsJson,
        #Name of the ModuleForge config file
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="

        #The project's prefixes, or the defaults outside a project, as Get-MFGitPrefixHelp does
        $projectTypes = $null
        $projectRoot = $null
        try{
            $projectRoot = Get-MFProjectRoot -ModulePath $ModulePath -ConfigFile $ConfigFile -ErrorAction Stop
            $configPath = Join-Path -Path $projectRoot -ChildPath $ConfigFile
            $projectTypes = (Read-MFProjectConfig -Path $configPath -ErrorAction Stop).changeLogTypes
        }catch{
            write-verbose "Not in a ModuleForge project, or its config can't be read, so using the default prefixes: $($_.Exception.Message)"
        }
        #Git runs from the project, or from ModulePath outside one
        $gitFolder = if($projectRoot){ $projectRoot }else{ $ModulePath }
        #The function files at the last version tag, read once, the first time a fix: with a scope needs them
        $releasedFunctions = $null
        $releasedState = $null #Read, or Unavailable outside git
        $lastTag = $null
        $changeSplat = if($projectTypes -is [hashtable] -and $projectTypes.Count){ @{ Change = $projectTypes } }else{ @{} }
        $prefixes = @(Get-MFChangeLogPrefix @changeSplat -WarningAction SilentlyContinue)

        #Prefixes people often write for the ones ModuleForge knows
        $alias = @{
            feature = 'feat'; features = 'feat'; add = 'feat'; new = 'feat'
            bug = 'fix'; bugfix = 'fix'; hotfix = 'fix'; fixes = 'fix'; fixed = 'fix'
            doc = 'docs'; documentation = 'docs'; readme = 'docs'
            tests = 'test'; testing = 'test'
            performance = 'perf'; refactoring = 'refactor'
            build = 'ci'; pipeline = 'ci'; chores = 'chore'; tidy = 'chore'
        }
        $revertReason = 'A revert has no heading of its own, so it''s left out of the release notes, and the commit it undoes is still listed. If people had that change, say what they get now instead, under fix:, or fix!: when that breaks what they do'
        #With -AsJson, every message from the pipeline goes in one array, written at the end
        $results = [Collections.Generic.List[psobject]]::new()
    }
    process{
        #One message, or every commit in the range, read the same way
        $items = if($PSCmdlet.ParameterSetName -eq 'Range')
        {
            Push-Location -LiteralPath $gitFolder
            try{
                #A range git can't read would otherwise look like one with no commits
                $null = git rev-list --max-count=1 $Range 2>&1
                if($LASTEXITCODE -ne 0){ throw "Unable to read the git range '$Range' in $gitFolder" }
                @(Get-MFGitCommit -Range $Range | ForEach-Object { [PSCustomObject]@{ Subject = $_.Subject; Body = $_.Body; Commit = $_.ShortHash } })
            }finally{
                Pop-Location
            }
        }else{
            $lines = $Message.Trim() -split '\r?\n', 2
            [PSCustomObject]@{ Subject = $lines[0].Trim(); Body = $(if($lines.Count -gt 1){ $lines[1] }); Commit = $null }
        }
        if($PSCmdlet.ParameterSetName -eq 'Range' -and !$items){ write-verbose "No commits in $Range, apart from any merges" }

        foreach($item in $items)
        {
            $subject = "$($item.Subject)".Trim()
            $read = ConvertFrom-MFCommitMessage -Subject $subject -Body $item.Body
            $known = if($read.HasPrefix){ $prefixes.Where({ $_.Prefix -eq $read.Prefix }, 'First')[0] }
            $scopeText = if($read.Scope){ ", in $(if($read.Scope -match '^[aeiou]'){ 'an' }else{ 'a' }) $($read.Scope) bullet" }

            $outcome, $heading, $reason, $suggestion = $null, $null, $null, $null
            if($read.Skipped)
            {
                $outcome = 'Skipped'
                $reason = 'skip-changelog: true, so it''s left out of the release notes on purpose'
            }elseif(!$read.HasPrefix){
                $outcome = 'NoPrefix'
                $reason = 'No prefix, so it''s left out of the release notes. Start it with one, such as feat: or fix:. Get-MFGitPrefixHelp lists them'
                if(!$subject){ $reason = 'The subject is empty' }
                elseif($subject -match '^revert\b'){ $reason = $revertReason }
                #A known prefix that isn't read as one: no colon, or a space before the scope's brackets
                elseif($subject -match '^(?<type>[A-Za-z]+)(?<space>\s*)(?<scope>\([^()]*\))?(?<breaking>!?)(?<colon>\s*:)?\s*(?<message>\S.*)$' -and $prefixes.Where({ $_.Prefix -eq $Matches.type }) -and ($Matches.scope -or $Matches.space))
                {
                    $wrong = if($Matches.colon){ "a space between $($Matches.type) and its scope" }else{ "no colon after $($Matches.type)$($Matches.scope)" }
                    $reason = "There's $wrong, so it isn't read as a prefix, and it's left out of the release notes"
                    $suggestion = "$($Matches.type)$($Matches.scope)$($Matches.breaking): $($Matches.message)"
                }
            }elseif($read.Breaking){
                $outcome = 'Breaking'
                $heading = 'Breaking Changes'
                $reason = "Listed under Breaking Changes, at the top$scopeText"
            }elseif(!$known){
                $outcome = 'UnknownPrefix'
                $reason = if($read.Prefix -eq 'revert'){ $revertReason }else{ "$($read.Prefix): isn't a prefix this project knows, so it's left out of the release notes" }
                $guess = if($alias.ContainsKey($read.Prefix)){ $alias[$read.Prefix] }else{ $prefixes.Where({ $_.Prefix.StartsWith($read.Prefix) -or $read.Prefix.StartsWith($_.Prefix) }, 'First')[0].Prefix }
                if($guess -and $prefixes.Where({ $_.Prefix -eq $guess })){
                    $suggestion = $subject -replace '^[A-Za-z]+', $guess
                }
            }elseif($known.Included){
                $outcome = 'Listed'
                $heading = $known.Heading
                $reason = "Listed under $heading$scopeText"
            }else{
                $outcome = 'LeftOut'
                $reason = "$($read.Prefix): is left out of the release notes on purpose"
            }

            $notes = [Collections.Generic.List[string]]::new()
            if($subject.Length -gt 120){ $notes.Add("The subject is $($subject.Length) characters. 120 or fewer reads better as a line in the release notes, with the detail in the body") }

            #A fix to a function nobody has had yet reads as repairing something no release had. It's part of the feat that adds it.
            #Only for a scope that's a function in source/ now, so a scope such as a workflow's name is left alone
            if($outcome -eq 'Listed' -and $read.Prefix -eq 'fix' -and $read.Scope -match '^[A-Za-z]+-[A-Za-z0-9]+$' -and $projectRoot -and $releasedState -ne 'Unavailable')
            {
                $sourceFile = Get-ChildItem -LiteralPath (Join-Path -Path $projectRoot -ChildPath 'source') -Recurse -File -Filter "$($read.Scope).ps1" -ErrorAction SilentlyContinue | Select-Object -First 1
                if($sourceFile -and !$releasedState)
                {
                    #Read once, for the first fix: that needs it
                    try{
                        $released = Get-MFReleasedFunctionName -ProjectRoot $projectRoot -ErrorAction Stop
                        $lastTag = $released.Tag
                        $releasedFunctions = $released.Names
                        $releasedState = 'Read'
                    }catch{
                        write-verbose "Unable to read what the last release had, so fix: isn't checked against it: $($_.Exception.Message)"
                        $releasedState = 'Unavailable'
                    }
                }
                if($sourceFile -and $releasedState -eq 'Read' -and !$releasedFunctions.Contains($read.Scope))
                {
                    $suggestion = $subject -replace '^fix', 'feat'
                    $since = if($lastTag){ "didn't exist at $lastTag, the last release" }else{ 'has never been released, as there''s no version tag yet' }
                    $notes.Add("$($read.Scope) $since, so nobody has had it to need a fix: this is part of the feat that adds it")
                }
            }

            $checked = [PSCustomObject]@{
                Valid      = $outcome -notin 'NoPrefix','UnknownPrefix'
                Subject    = $subject
                Outcome    = $outcome
                Heading    = $heading
                Prefix     = $read.Prefix
                Scope      = $read.Scope
                Breaking   = $read.Breaking
                Reason     = $reason
                Suggestion = $suggestion
                Notes      = $notes.ToArray()
                Commit     = $item.Commit
            }
            if($AsJson){ $results.Add($checked) }else{ $checked }
        }
    }
    end{
        if($AsJson)
        {
            write-verbose "$($results.Count) results as JSON"
            ConvertTo-MFJson -InputObject $results.ToArray()
        }
    }
}
