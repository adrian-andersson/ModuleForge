function ConvertTo-MFChangeLogMarkdown
{
    <#
        .SYNOPSIS
            Turns commits into the Markdown sections of a changelog: Breaking Changes first, then one section per changelog type.

        .DESCRIPTION
            Reads each commit's subject as <type>(<scope>)!: <message>, where the scope and ! are optional.

              - A ! after the type, or a BREAKING CHANGE: line in the body, puts the commit in Breaking Changes, at the top,
                whatever its type. It isn't listed again under its type
              - Otherwise the commit goes under its type's heading, if the type is one of ChangeLogTypes, and is left out if not
              - A skip-changelog: true line in the body leaves the commit out
              - Commits with no scope are listed as they are. Commits with a scope are listed under a bullet for the scope,
                one sub-bullet each
              - Only the subject is shown. The body is only read for the lines above
              - A subject's < and > are written as &lt; and &gt;, and an @ can't mention anyone, so it reads as it was typed
                and adds no HTML. Text in a `code span` is left as it is

            With -Attribution, each commit's lowest bullet ends with who wrote it and the pull request it came in through,
            or its commit when there isn't one, linked when ProjectUri is a GitHub or Azure DevOps repository.

        .EXAMPLE
            ConvertTo-MFChangeLogMarkdown -Commit (Get-MFGitCommit -Range 'v1.0.0..HEAD') -ChangeLogTypes @{ feat = 'New Features'; fix = 'Bug Fixes' }

            ## Breaking Changes
            - Get-TheThing
              - Output is now an object, not a string

            ## New Features
            - Adds a -Force switch to New-Thing

        .OUTPUTS
            [String[]] - The lines of the sections, ready to join with newlines. Nothing when no commit belongs in the changelog

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #Commits, as Get-MFGitCommit returns them
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Commit,
        #Changelog types and their headings. Key = commit type; Value = heading
        [Parameter(Mandatory)]
        [hashtable]$ChangeLogTypes,
        #The heading level of each section, such as 2 for ## or 3 for ### under a version heading
        [Parameter()]
        [ValidateRange(1,6)]
        [int]$HeadingLevel = 2,
        #End each commit with who wrote it and the pull request or commit it came in through
        [Parameter()]
        [switch]$Attribution,
        #The project's repository, used to link the pull request or commit
        [Parameter()]
        [string]$ProjectUri
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        $breakingKey = '!breaking'
        #Sections in reading order: what breaks, then what's new, then the rest. Custom types follow, by name
        $preferredOrder = 'feat','fix','perf','refactor','docs'
        $sectionOrder = [System.Collections.Generic.List[string]]::new()
        $sectionOrder.Add($breakingKey)
        $preferredOrder.Where{ $ChangeLogTypes.ContainsKey($_) }.ForEach{ $sectionOrder.Add($_) }
        ($ChangeLogTypes.Keys | Where-Object { $_ -notin $preferredOrder } | Sort-Object).ForEach{ $sectionOrder.Add($_) }
        $headings = @{ $breakingKey = 'Breaking Changes' }
        foreach($key in $ChangeLogTypes.Keys){ $headings[$key] = $ChangeLogTypes[$key] }

        #Links need a repository address in a known shape. Anything else, or none, shows the reference without a link
        $linkBase = $null
        $linkStyle = $null
        if($ProjectUri -match '^https://github\.com/[\w.-]+/[\w.-]+/?$')
        {
            $linkBase = ($ProjectUri.TrimEnd('/') -replace '\.git$','')
            $linkStyle = 'GitHub'
        }elseif($ProjectUri -match '^https://(dev\.azure\.com/[^/\s?#]+/[^/\s?#]+|[\w-]+\.visualstudio\.com/[^/\s?#]+)/_git/[^/\s?#]+/?$'){
            $linkBase = $ProjectUri.TrimEnd('/')
            $linkStyle = 'AzureDevOps'
        }elseif($Attribution -and $ProjectUri){
            write-verbose "ProjectUri $ProjectUri isn't a GitHub or Azure DevOps repository address, so references won't be linked"
        }

        #A commit's words are shown as text: they can't add HTML or mention anyone. Without this, GitHub drops what it reads
        #as a tag, so 'returns List<string>' loses '<string>'. A code span is left as written, as Markdown shows what's in it
        #as it is: one opened by a single backtick that nothing escapes, so text can't pass as a span Markdown doesn't see.
        #The one change inside a span is a zero-width space in an HTML comment's opening, which reads the same. Tools find
        #their own section of the notes by a comment, such as Build Test's <!-- buildtest:start -->, so a commit that
        #quotes one must not put a second copy of it in the notes.
        #scripts/pull-request/Get-MFCommitSummary.ps1 escapes its release notes preview the same way, and a test checks the two agree
        $escapeText = {
            param([string]$Text)
            (($Text -split '((?<![`\\])`[^`]+`(?!`))') | ForEach-Object {
                if($_ -match '^`[^`]+`$'){ $_.Replace('<!--', "<$([char]0x200B)!--") }else{ $_ -replace '<','&lt;' -replace '>','&gt;' -replace '@',"@$([char]0x200B)" }
            }) -join ''
        }

        $attributionFor = {
            param($item)
            #Plain text, as names can hold Markdown characters
            $author = "$($item.Author)" -replace '([\\`*_\[\]<>|])','\$1'
            if($item.PullRequest)
            {
                $source = if($linkStyle){ $linkStyle }else{ $item.PullRequestSource }
                #Azure DevOps writes pull requests as !12, GitHub as #12
                $label = if($source -eq 'AzureDevOps'){ "!$([int]$item.PullRequest)" }else{ "#$([int]$item.PullRequest)" }
                $url = switch($linkStyle){ 'GitHub' { "$linkBase/pull/$([int]$item.PullRequest)" } 'AzureDevOps' { "$linkBase/pullrequest/$([int]$item.PullRequest)" } }
            }else{
                $label = "$($item.ShortHash)" -replace '[^0-9a-fA-F]',''
                $url = if($linkBase -and "$($item.Hash)" -match '^[0-9a-fA-F]+$'){ "$linkBase/commit/$($item.Hash)" }
            }
            $reference = if($url){ "[$label]($url)" }else{ $label }
            " _[by: $author in: $reference]_"
        }
    }
    process{
        write-verbose "Sorting $($Commit.Count) commits into sections"
        $entries = foreach($item in $Commit)
        {
            $read = ConvertFrom-MFCommitMessage -Subject "$($item.Subject)" -Body "$($item.Body)"
            if(!$read.HasPrefix)
            {
                write-verbose "Not a prefixed commit, so not in the changelog: $($item.Subject)"
                continue
            }
            $type = $read.Prefix
            $scope = $read.Scope
            $message = $read.Message
            $isBreaking = $read.Breaking
            if($read.Skipped)
            {
                write-verbose "skip-changelog: true, so not in the changelog: $($item.Subject)"
                continue
            }
            $section = if($isBreaking){ $breakingKey }elseif($ChangeLogTypes.ContainsKey($type)){ ($ChangeLogTypes.Keys | Where-Object { $_ -eq $type } | Select-Object -First 1) }
            if(!$section)
            {
                write-verbose "Type $type isn't in the changelog: $($item.Subject)"
                continue
            }
            [PSCustomObject]@{
                Section = $section
                Scope   = $scope
                Text    = (& $escapeText $message) + $(if($Attribution){ & $attributionFor $item })
            }
        }

        $headingMarker = '#' * $HeadingLevel
        foreach($section in $sectionOrder)
        {
            $inSection = @($entries | Where-Object { $_.Section -eq $section })
            if($inSection.Count -eq 0){ continue }
            Write-Verbose "Writing section '$section' with $($inSection.Count) entries"
            "`n$headingMarker $($headings[$section])`n"
            #Commits with no scope first, as they are. Then each scope, by name, with its commits under it
            $inSection.Where{ !$_.Scope }.ForEach{ "- $($_.Text)" }
            foreach($scopeGroup in ($inSection.Where{ $_.Scope } | Group-Object -Property { $_.Scope.ToLowerInvariant() } | Sort-Object -Property Name))
            {
                "- $(& $escapeText $scopeGroup.Group[0].Scope)"
                $scopeGroup.Group.ForEach{ "  - $($_.Text)" }
            }
        }
    }
}
