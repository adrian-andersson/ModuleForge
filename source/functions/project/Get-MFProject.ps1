function Get-MFProject
{
    <#
        .SYNOPSIS
            Shows where a ModuleForge project stands, in one fast call: its settings, versions, next release and templates

        .DESCRIPTION
            Everything a person or an AI assistant needs at the start of a session, without running anything slow:
              the project's facts      its name, where functions and tests go, the CI and optional workflows in use,
                                       its Project Rules, its commit prefixes, and the ModuleForge version CI builds with,
                                       with defaults filled in for settings an older config doesn't have
              its versions             the latest release, and the last stable one, from the version tags, with every tag
                                       read as a version, in VersionTags
              the next release         the Release choice the changes since the last stable release need, as
                                       Invoke-MFPreFlight works it out, with the commits that decided it
              its templates            how many of the files ModuleForge manages are current, outdated, missing or changed,
                                       in Templates, and in TemplateDetail each one that isn't current, with its path in
                                       the project. Get-MFProjectTemplate lists every file, current ones too

            Run from anywhere inside the project. It reads files and git, and runs no tests or builds, so it takes about a
            second. Invoke-MFPreFlight runs the checks. -AsJson returns it all as JSON, for a script or an AI assistant.

        .EXAMPLE
            Get-MFProject

            #### DESCRIPTION
            Where the project in the current folder stands.

            #### OUTPUT
            ModuleName                : MyModule
            ExportFolders             : {functions}
            PreferredPublicFolder     : Public
            PreferredTestFileLocation : SideBySide
            Platforms                 : {GitHub}
            OptionalWorkflows         : {BuildTest}
            RuleSets                  : {CLM, CrossPlatform, HelpExamples}
            ModuleForgePin            : [1.5.0, 2.0.0)
            LatestRelease             : v1.2.0-prev003
            LastStableRelease         : v1.1.0
            NextRelease               : Next Prerelease, carrying on v1.2.0-prev003, then Promote to Stable once it's tested and nothing else is coming for the series. 2 new features since v1.1.0
            Templates                 : 14 current, 1 changed by you

        .EXAMPLE
            (Get-MFProject).ChangeLogPrefixes | Where-Object Included

            #### DESCRIPTION
            The commit prefixes this project lists in its release notes, with their headings.

            #### OUTPUT
            Prefix   Heading                  Included Type
            ------   -------                  -------- ----
            feat     New Features                 True Feature
            fix      Bug Fixes                    True Fix

        .EXAMPLE
            Get-MFProject -AsJson

            #### DESCRIPTION
            Every field as JSON, including the commits behind the next Release choice and the version tags, for a script
            or an AI assistant to read without a table cutting anything off.

            #### OUTPUT
            {
              "ModuleName": "MyModule",
              ...
              "NextReleaseDetail": {
                "Choice": "Next Prerelease",
                "Features": [ "3f2a1b9 feat(Get-Thing): adds -Force", "8c1d2e4 feat: Get-Other" ],
                ...
              },
              "VersionTags": [ { "Tag": "v1.2.0-prev003", "Version": "1.2.0-prev003" }, ... ],
              ...
            }

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #Root path of the module. Searches upward from the current working directory if not supplied
        [Parameter(ValueFromPipelineByPropertyName)]
        [alias('Path')]
        [string]$ModulePath,
        #Return JSON, with every field and versions as text, for a script or an AI assistant to read
        [Parameter()]
        [switch]$AsJson,
        #Module Config reference
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        if($mockPsScriptRoot)
        {
            #Assume we are in pester test, and use the $mockPsScriptRoot param
            write-verbose 'Assuming PSScriptRoot from $mockPsScriptRoot. This should only be done for testing'
            $resourceFolder = Join-Path -Path $mockPsScriptRoot -ChildPath 'resource'
        }else{
            $resourceFolder = Join-Path -Path $PSScriptRoot -ChildPath 'resource'
        }
    }
    process{
        $getRootSplat = @{ ConfigFile = $ConfigFile }
        if($ModulePath){ $getRootSplat.ModulePath = $ModulePath }
        $root = Get-MFProjectRoot @getRootSplat
        $facts = Get-MFProjectFacts -ModulePath $root -Catalog @(Get-MFTemplateCatalog -ResourceFolder $resourceFolder) -ConfigFile $ConfigFile

        #Versions and the next release need git. A project that isn't a repository yet still gets its facts
        $next = $null
        $gitNote = $null
        $versionTags = @()
        try{
            $next = Get-MFNextRelease -ModulePath $root -ErrorAction Stop
            #The tags read as versions, newest first, so what decides the next version can be seen
            Push-Location -LiteralPath $root
            try{ $versionTags = @(Get-MFGitVersionTag -ErrorAction Stop) }finally{ Pop-Location }
        }catch{
            $gitNote = "git couldn't read the history: $($_.Exception.Message)"
            write-verbose $gitNote
        }

        $templates = @(Get-MFProjectTemplate -ModulePath $root -ConfigFile $ConfigFile)
        $count = @{}
        foreach($group in $templates | Group-Object -Property Status){ $count[$group.Name] = $group.Count }
        $templateSummary = @(
            if($count['Current']){ "$($count['Current']) current" }
            if($count['Outdated']){ "$($count['Outdated']) outdated" }
            if($count['Missing']){ "$($count['Missing']) missing" }
            if($count['Customised']){ "$($count['Customised']) changed by you" }
            if($count['Leftover']){ "$($count['Leftover']) .example left from an earlier ModuleForge" }
        ) -join ', '
        if($count['Outdated'] -or $count['Missing']){ $templateSummary += '. Update-MFProjectTemplate updates them' }
        if($count['Leftover']){ $templateSummary += '. Get-MFProjectTemplate says what to do with each .example' }

        $result = [ordered]@{}
        foreach($property in $facts.PSObject.Properties){ $result[$property.Name] = $property.Value }
        $result.LatestRelease = $next.Latest
        $result.LastStableRelease = $next.LastStable
        $result.NextRelease = $(if($next){ $next.Summary }else{ "Unknown, as $gitNote" })
        $result.NextReleaseDetail = $next
        $result.VersionTags = $versionTags
        $result.Templates = $templateSummary
        #Only the files that need a look, with their paths in the project. The summary counts the rest, and Get-MFProjectTemplate
        #lists every file, with its full path and source. Every project pays for this on each call, so it stays short
        $result.TemplateDetail = @($templates | Where-Object { $_.Status -notin 'Current', 'NotEnabled' } | Select-Object -Property Path, Status, Version, Platform, Kind, Name, Note)
        if($AsJson){ [PSCustomObject]$result | ConvertTo-MFJson }else{ [PSCustomObject]$result }
    }
}
