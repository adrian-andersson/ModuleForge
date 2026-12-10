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
              - Left out, perhaps by mistake, for no prefix, or a prefix the project doesn't know, with a suggestion

            Valid is $false only for a mistake. A subject over 120 characters is valid, with a note, as it reads poorly
            as a line in the release notes.

            The subject is the first line. Anything after it is the body. Outside a ModuleForge project, it uses the
            default prefixes, as Get-MFGitPrefixHelp does.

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

        .OUTPUTS
            [PSCustomObject] - Valid, Subject, Outcome (Listed, Breaking, LeftOut, Skipped, NoPrefix or UnknownPrefix),
            Heading, Prefix, Scope, Breaking, Reason, Suggestion and Notes

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The commit message: its subject, and optionally a blank line and a body
        [Parameter(Mandatory, Position = 0, ValueFromPipeline)]
        [AllowEmptyString()]
        [string]$Message,
        #Where to look for the project, for its prefixes. The current folder by default
        [Parameter()]
        [string]$ModulePath = $(Get-Location).Path,
        #Name of the ModuleForge config file
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        #The project's prefixes, or the defaults outside a project, as Get-MFGitPrefixHelp does
        $projectTypes = $null
        try{
            $configPath = Join-Path -Path (Get-MFProjectRoot -ModulePath $ModulePath -ConfigFile $ConfigFile -ErrorAction Stop) -ChildPath $ConfigFile
            $projectTypes = (Import-Clixml -LiteralPath $configPath -ErrorAction Stop).changeLogTypes
        }catch{
            write-verbose "Not in a ModuleForge project, or its config can't be read, so using the default prefixes: $($_.Exception.Message)"
        }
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
    }
    process{
        $lines = $Message.Trim() -split '\r?\n', 2
        $subject = $lines[0].Trim()
        $body = if($lines.Count -gt 1){ $lines[1] }
        $read = ConvertFrom-MFCommitMessage -Subject $subject -Body $body
        $known = if($read.HasPrefix){ $prefixes.Where({ $_.Prefix -eq $read.Prefix }, 'First')[0] }
        $scopeText = if($read.Scope){ ", in a $($read.Scope) bullet" }

        $outcome, $heading, $reason, $suggestion = $null, $null, $null, $null
        if($read.Skipped)
        {
            $outcome = 'Skipped'
            $reason = 'skip-changelog: true, so it''s left out of the release notes on purpose'
        }elseif(!$read.HasPrefix){
            $outcome = 'NoPrefix'
            $reason = 'No prefix, so it''s left out of the release notes. Start it with one, such as feat: or fix:. Get-MFGitPrefixHelp lists them'
            if(!$subject){ $reason = 'The subject is empty' }
        }elseif($read.Breaking){
            $outcome = 'Breaking'
            $heading = 'Breaking Changes'
            $reason = "Listed under Breaking Changes, at the top$scopeText"
        }elseif(!$known){
            $outcome = 'UnknownPrefix'
            $reason = "$($read.Prefix): isn't a prefix this project knows, so it's left out of the release notes"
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

        [PSCustomObject]@{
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
        }
    }
}
