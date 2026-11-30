function Get-MFGitChangeLog
{
<#
    .SYNOPSIS
        Generates a markdown changelog from Git commit messages between the latest and previous tags.

    .DESCRIPTION
        This function retrieves Git commit messages between the latest and previous tags, categorizes them based on predefined types, and formats them into a markdown changelog. It ensures the Git environment is correctly set up and handles errors if Git is not recognized or tags are not found.

        Each commit subject is read as <type>(<scope>)!: <description>, where the scope and ! are optional:
          - Breaking Changes come first. A ! after the type, or a BREAKING CHANGE: line in the body, lists the commit there
          - Commits with a scope are listed under a bullet for the scope, such as feat(Get-Thing): add -Force
          - Only the subject is shown. A skip-changelog: true line in the body leaves the commit out
          - Squash merges keep their prefix: an Azure DevOps "Merged PR 12:" and a GitHub " (#12)" are read past

        With attribution on, through -Attribution or Update-MFProject -ChangelogAttribution $true, each entry ends with
        who wrote it and the pull request it came in through, or its commit, linked to the project's repository.

    .EXAMPLE
        Get-MFGitChangeLog -FromLastTag -Attribution

        #### DESCRIPTION
        The changes since the last release, ending each entry with who wrote it and where it came in, linked to the
        repository in the project's projectUri.

        #### OUTPUT
        # Change Log

        ## Breaking Changes

        - Get-TheThing
          - Output is now an object, not a string _[by: Ada Lovelace in: [#12](https://github.com/owner/repo/pull/12)]_

        ## New Features

        - Get-OtherThing
          - Y now has tab completion _[by: Grace Hopper in: [#14](https://github.com/owner/repo/pull/14)]_

    .EXAMPLE
        Get-MFGitChangeLog
    
        #### DESCRIPTION
        Call the `Get-MFGitChangeLog` function with default change Log Types. The function will generate a markdown changelog that can be sent to release or artifact notes.
        
        #### OUTPUT
        # Change Log
        Version: v1.0.0 --> v1.1.0
        ## New Features
        - Added new authentication module
        ## Bug Fixes
        - Fixed issue with user login

    .EXAMPLE
        Get-MFGitChangeLog -ChangeLogTypes @{
        'feat' = 'New Features'
        'fix' = 'Bug Fixes'
        'chore' = 'Chore and Pipeline work'
        'test' = 'Test Changes'
        }
        
        #### DESCRIPTION
        This example demonstrates how to call the `Get-MFGitChangeLog` function with a custom set of changelog types, in case you want to control your own

        #### OUTPUT
        # Change Log
        Version: v1.0.0 --> v1.1.0
        ## New Features
        - Added new authentication module
        ## Bug Fixes
        - Fixed issue with user login
        ## Chore and Pipeline work
        - Updated GH Pipeline AutoBuildv3
        ## Test Changes
        - Added test to user login function

    .EXAMPLE
        Get-MFGitChangeLog -All

        #### DESCRIPTION
        Generates a full markdown changelog with all versions.

        #### OUTPUT
        # Change Log
        ## Version: v1.0.0 --> v1.1.0
        ### New Features
        - Added new authentication module
        ### Bug Fixes
        - Fixed issue with user login
        ### Chore and Pipeline work
        - Updated GH Pipeline AutoBuildv3
        ### Test Changes
        - Added test to user login function
        ## Version: v1.0.0-prev001 --> v1.1.0
        ### New Features
        - Added function

    .EXAMPLE
        get-mfGitChangeLog -fromLastTag

        #### DESCRIPTION
        Generates markdown changelog from commit messages from the last tag until now (Head)

        #### OUTPUT
        # Change Log

        ### New Features
        - Added new authentication module
        ### Bug Fixes
        - Fixed issue with user login
        ### Chore and Pipeline work
        - Updated GH Pipeline AutoBuildv3
        ### Test Changes
        - Added test to user login function

    .INPUTS
        [hashtable] - Accepts changeLogTypes hashtable via parameter or pipeline

    .OUTPUTS
        [STRING] - Returns a Markdown Compatible string output that can be redirected to a file

    .NOTES
        Author: Adrian Andersson
    #>

    [CmdletBinding(DefaultParameterSetName = 'Default')]
    [OutputType([string])]
    PARAM(
        #Change Logs Types and corresponding Heading. Hashtable/Key Value Pair expected. Key = git type; Value = Heading
        [Parameter(ValueFromPipeline, ParameterSetName = 'Default')]
        [Parameter(ValueFromPipeline, ParameterSetName = 'All')]
        [Parameter(ValueFromPipeline, ParameterSetName = 'FromLastTag')]
        [hashtable]$ChangeLogTypes = @{
            'feat' = 'New Features'
            'fix' = 'Bug Fixes'
            'docs' = 'Documentation Changes'
            'refactor' = 'Code Rewrite/Refactor'
            'perf' = 'Performance Improvements'
            #'chore' = 'Chore and Pipeline work'
            #'test' = 'Testing'
        },
        #Switch to get a full changelog for ALL tags
        [Parameter(ParameterSetName = 'All', Mandatory)]
        [switch]$All,
        #Switch to get the changelog from the last tag until this point.
        [Parameter(ParameterSetName = 'FromLastTag', Mandatory)]
        [switch]$FromLastTag,
        #End each entry with who wrote it and the pull request or commit it came in through. Uses changelogAttribution
        #in moduleForgeConfig.xml when not given, which Update-MFProject -ChangelogAttribution sets
        [Parameter()]
        [switch]$Attribution,
        #The repository to link pull requests and commits to. Uses projectUri in moduleForgeConfig.xml when not given
        [Parameter()]
        [string]$ProjectUri
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
        $markDown = [System.Collections.Generic.List[string]]::new()
        $markDown.add("# Change Log`n")
    }
    
    process{
        write-verbose 'Check git commandline and directory is going to work the way we expect it to. Throw if it does not'
        try{
            $gitVer = git --version
            $gitFolder = git rev-parse --is-inside-work-tree
            $gitFolder = $gitFolder.trim()
            
        }catch{
            throw 'Error getting Git Version or working directory.'
        }

        if(!$gitVer)
        {
            throw 'Git Version undetermined'
        }
        if(!$gitFolder -or $gitFolder -notlike '*true*')
        {
            throw 'Git not recognised as inside work tree'
        }

        write-verbose 'Reading the project settings for attribution and links, unless they were passed in'
        if(!$PSBoundParameters.ContainsKey('Attribution') -or !$PSBoundParameters.ContainsKey('ProjectUri'))
        {
            $projectRoot = git rev-parse --show-toplevel
            $configPath = if($projectRoot){ Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml' }
            if($configPath -and (Test-Path -LiteralPath $configPath))
            {
                try{
                    $config = Import-Clixml -LiteralPath $configPath
                    if(!$PSBoundParameters.ContainsKey('Attribution')){ $Attribution = [bool]($config.changelogAttribution -eq $true) }
                    if(!$PSBoundParameters.ContainsKey('ProjectUri')){ $ProjectUri = "$($config.projectUri)" }
                }catch{
                    write-warning "Unable to read $configPath, so the changelog has no attribution: $($_.Exception.Message)"
                }
            }
        }
        $sectionSplat = @{
            ChangeLogTypes = $ChangeLogTypes
            Attribution    = $Attribution
            ProjectUri     = $ProjectUri
        }

        write-verbose 'Get the Git Tags. Use the count of tags to determine if we are bundling for a release'
        #If you run this after tests and build, then creating a new release w/ tag, then you will KNOW that the tag is the new version
        #Newest version first, as Get-MFGitLatestVersion orders them. Not by date: a lightweight tag takes its commit's date,
        #so releases that tag the same commit, such as a rerun to test a new ModuleForge version, would tie.
        #Tags that aren't versions are left out, as versions are what the changelog is built around
        $tags = @(git tag --list | ForEach-Object {
            $version = $null
            if([semver]::TryParse(($_ -replace '^v',''), [ref]$version)){ [PSCustomObject]@{ Tag = $_; Version = $version } }
        } | Sort-Object -Property Version -Descending | ForEach-Object { $_.Tag })
        $tagCount  = $tags.count
        write-verbose "Got $tagCount total tags; ($($tags -join ','))"
        if($All -and $tagCount -gt 1)
        {
            write-verbose 'AllFlag set. Getting complete Change Log'
            for($tagRef = 0; $tagRef -lt $tagCount; $tagRef++)
            {
                $thisTag = $tags[$tagRef]
                #The oldest tag holds everything before it
                $range = if($tagRef -eq $tagCount - 1){ $thisTag }else{ "$($tags[$tagRef + 1])..$thisTag" }
                write-verbose "Getting contents for $thisTag from $range"
                $markDown.Add("## Version: $thisTag`n")
                $sections = @(ConvertTo-MFChangeLogMarkdown -Commit @(Get-MFGitCommit -Range $range) -HeadingLevel 3 @sectionSplat)
                $sections.ForEach{ $markDown.Add($_) }
                if($sections.Count -gt 0){ $markDown.Add("`n") }
            }
        }else{
            $range = $null
            if($FromLastTag -and $tagCount -gt 0)
            {
                write-verbose 'fromLastTag set. Getting changelog from the last tagging event until now'
                $range = "$($tags[0])..HEAD"
            }elseif(!$FromLastTag -and $tagCount -gt 1){
                write-verbose 'Getting the changelog between the latest and previous release, by tag'
                $range = "$($tags[1])..$($tags[0])"
                $markDown.Add("## Version: $($tags[1]) --> $($tags[0])`n")
            }else{
                write-verbose 'Either Single Tag found or no tags found. Get all Commit messages to this point'
            }
            @(ConvertTo-MFChangeLogMarkdown -Commit @(Get-MFGitCommit -Range $range) -HeadingLevel 2 @sectionSplat).ForEach{ $markDown.Add($_) }
        }

        write-verbose 'Converting to Markdown String'
        $markDownText = $markDown -join "`n"
        write-verbose "markDownLines = $($markDown.count)"
        #Check there are entries to return. The first line is always the # Change Log heading, and -All adds a heading per version
        if($markDown.Where{ $_ -match '^\s*- ' }.Count -gt 0){
            return $markDownText
        }else{
            return "# No relevant commit messages to convert to changelog"
        }
    }
}
