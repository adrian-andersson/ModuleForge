function Get-MFGitChangeLog
{
<#
    .SYNOPSIS
        Generates a markdown changelog from Git commit messages between the latest and previous tags.

    .DESCRIPTION
        This function retrieves Git commit messages between the latest and previous tags, categorizes them based on predefined types, and formats them into a markdown changelog. It ensures the Git environment is correctly set up and handles errors if Git is not recognized or tags are not found.

        Each commit subject is read as <type>(<scope>)!: <description>, where the scope and ! are optional:
          - Breaking Changes come first. A ! after the type, or a BREAKING CHANGE: line in the body, lists the commit there
          - Commits with a scope are listed under a bullet for the scope, such as feat(Get-Thing): adds -Force
          - Only the subject is shown. A skip-changelog: true line in the body leaves the commit out
          - Squash merges keep their prefix: an Azure DevOps "Merged PR 12:" and a GitHub " (#12)" are read past

        With attribution on, through -Attribution or Update-MFProject -ChangelogAttribution $true, each entry ends with
        who wrote it and the pull request it came in through, or its commit, linked to the project's repository.

        feat, fix, perf, refactor and docs are listed. chore, ci and test are known, but left out. A project changes that
        with Update-MFProject -ChangeLogTypes, kept in moduleForgeConfig.xml, so Build and Release and the docs changelog
        both follow it: @{ ci = $true } lists ci, @{ docs = $false } leaves docs out, and @{ security = 'Security Fixes' }
        adds a prefix. -ChangeLogTypes here replaces all of that for one call.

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
        Lists exactly these types, for this call only, in place of the defaults and the project's changeLogTypes. To change
        them for the project, so releases and docs follow, use Update-MFProject -ChangeLogTypes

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
        Get-MFGitChangeLog -FromLastStable

        #### DESCRIPTION
        Everything since the last stable release, as one changelog. Build and Release uses this for a stable release, so
        its notes describe the whole prerelease series, not just what changed since the last prerelease.

        #### OUTPUT
        # Change Log

        ## Breaking Changes

        - Get-Thing
          - Output is now an object, not a string

        ## New Features

        - Get-Thing
          - Adds -Force
          - Adds tab completion for -Name

    .EXAMPLE
        Get-MFGitChangeLog -FromTag v1.4.0 -ToTag v1.5.0

        #### DESCRIPTION
        The changes between any two tags, such as to write the notes for a release again. Either one works on its own:
        -FromTag runs to now, and -ToTag starts at the release before it. With -FromLastStable, -ToTag gives a past
        stable release's notes for its whole series.

        #### OUTPUT
        # Change Log

        ## Version: v1.4.0 --> v1.5.0

        ## New Features

        - Adds New-Thing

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
        #The prefixes to list, each with its heading: Key = git type; Value = Heading. Replaces the defaults and the project's
        #changeLogTypes. When not given: feat, fix, perf, refactor and docs, with the changes in the project's changeLogTypes,
        #which Update-MFProject -ChangeLogTypes sets
        [Parameter(ValueFromPipeline)]
        [hashtable]$ChangeLogTypes,
        #Switch to get a full changelog for ALL tags
        [Parameter(ParameterSetName = 'All', Mandatory)]
        [switch]$All,
        #Switch to get the changelog from the last tag until this point.
        [Parameter(ParameterSetName = 'FromLastTag', Mandatory)]
        [switch]$FromLastTag,
        #Switch to get the changelog since the last stable release, so a stable release describes its whole prerelease
        #series. With -ToTag, the changelog for that release since the stable release before it
        [Parameter(ParameterSetName = 'FromLastStable', Mandatory)]
        [switch]$FromLastStable,
        #The tag to start from. Runs to -ToTag if given, otherwise to now
        [Parameter(ParameterSetName = 'FromTag', Mandatory)]
        [string]$FromTag,
        #The tag to end at. On its own, starts from the release before it by version
        [Parameter(ParameterSetName = 'FromTag')]
        [Parameter(ParameterSetName = 'ToTag', Mandatory)]
        [Parameter(ParameterSetName = 'FromLastStable')]
        [string]$ToTag,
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

        write-verbose 'Reading the project settings for prefixes, attribution and links, unless they were passed in'
        $projectTypes = $null
        if(!$PSBoundParameters.ContainsKey('ChangeLogTypes') -or !$PSBoundParameters.ContainsKey('Attribution') -or !$PSBoundParameters.ContainsKey('ProjectUri'))
        {
            $projectRoot = git rev-parse --show-toplevel
            $configPath = if($projectRoot){ Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml' }
            if($configPath -and (Test-Path -LiteralPath $configPath))
            {
                try{
                    $config = Import-Clixml -LiteralPath $configPath -ErrorAction Stop
                    if(!$PSBoundParameters.ContainsKey('Attribution')){ $Attribution = [bool]($config.changelogAttribution -eq $true) }
                    if(!$PSBoundParameters.ContainsKey('ProjectUri')){ $ProjectUri = "$($config.projectUri)" }
                    $projectTypes = $config.changeLogTypes
                }catch{
                    write-warning "Unable to read $configPath, so the changelog uses the default prefixes, with no attribution: $($_.Exception.Message)"
                }
            }
        }
        if(!$PSBoundParameters.ContainsKey('ChangeLogTypes'))
        {
            #The defaults, with the project's changes. A change that can't be applied is a warning, not a failed release
            $ChangeLogTypes = @{}
            $changeSplat = if($projectTypes -is [hashtable]){ @{ Change = $projectTypes } }else{ @{} }
            if($projectTypes -and $projectTypes -isnot [hashtable]){ write-warning "changeLogTypes in moduleForgeConfig.xml should be a hashtable, so the default prefixes are used. Set it with Update-MFProject -ChangeLogTypes" }
            Get-MFChangeLogPrefix @changeSplat | Where-Object { $_.Included } | ForEach-Object { $ChangeLogTypes[$_.Prefix] = $_.Heading }
            write-verbose "Listing the prefixes: $(($ChangeLogTypes.Keys | Sort-Object) -join ', ')"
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
        #Only tags that are semantic versions exactly are read, as versions are what the changelog is built around.
        #Others, such as v1.5 or a .NET four-part v1.2.3.4, are left out
        $versionTags = @(Get-MFGitVersionTag)
        $tags = @($versionTags | ForEach-Object { $_.Tag })
        $tagCount  = $tags.count
        write-verbose "Got $tagCount total tags; ($($tags -join ','))"

        #A tag given by name must exist, so a mistyped one fails rather than giving an empty changelog
        $assertTag = {
            param([string]$Name)
            $null = git rev-parse --verify --quiet "refs/tags/$Name"
            if($LASTEXITCODE -ne 0){ throw "There's no tag named $Name" }
        }
        #The release before a version: the newest version tag below it, or the newest stable one with -StableOnly
        $releaseBefore = {
            param([semver]$Version,[switch]$StableOnly)
            $versionTags | Where-Object { $_.Version -lt $Version -and (!$StableOnly -or !$_.Version.PreReleaseLabel) } | Select-Object -First 1 | ForEach-Object { $_.Tag }
        }
        $toVersion = $null
        if($ToTag)
        {
            & $assertTag $ToTag
            $toVersion = $versionTags | Where-Object { $_.Tag -eq $ToTag } | Select-Object -First 1 | ForEach-Object { $_.Version }
        }

        if($PSCmdlet.ParameterSetName -in 'FromLastStable','FromTag','ToTag')
        {
            $end = if($ToTag){ $ToTag }else{ 'HEAD' }
            $start = switch($PSCmdlet.ParameterSetName){
                'FromTag' {
                    & $assertTag $FromTag
                    $FromTag
                }
                'ToTag' {
                    if(!$toVersion){ throw "$ToTag isn't a version tag, so there's no release before it to start from. Give -FromTag as well" }
                    & $releaseBefore $toVersion
                }
                'FromLastStable' {
                    if($ToTag -and !$toVersion){ throw "$ToTag isn't a version tag, so there's no stable release before it to start from" }
                    #Everything since the stable release before, which is all of it when there hasn't been one
                    if($toVersion){
                        & $releaseBefore $toVersion -StableOnly
                    }else{
                        $versionTags | Where-Object { !$_.Version.PreReleaseLabel } | Select-Object -First 1 | ForEach-Object { $_.Tag }
                    }
                }
            }
            $range = if($start){ "$start..$end" }else{ $end }
            write-verbose "Getting the changelog for $range"
            #A range that ends at a release says which, as the latest-release changelog does. One that runs to HEAD is the next release's
            if($ToTag){ $markDown.Add("## Version: $(if($start){ $start }else{ 'the first commit' }) --> $ToTag`n") }
            @(ConvertTo-MFChangeLogMarkdown -Commit @(Get-MFGitCommit -Range $range) -HeadingLevel 2 @sectionSplat).ForEach{ $markDown.Add($_) }
        }elseif($All -and $tagCount -gt 1){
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
