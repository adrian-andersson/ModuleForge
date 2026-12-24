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
              its versions             the latest release, and the last stable one, from the version tags. VersionTags
                                       lists the tags since the last stable release, and that release, each read as a
                                       version, newest first: the ones that decide the next version. VersionTagCount says
                                       how many there are in all, and -AllTags lists every one
              the next release         the Release choice the changes since the last stable release need, as
                                       Invoke-MFPreFlight works it out, with the commits that decided it
              its templates            how many of the files ModuleForge manages are current, outdated, missing or changed,
                                       in Templates, and in TemplateDetail each one that isn't current, with its path in
                                       the project. Get-MFProjectTemplate lists every file, current ones too
              its git state            in Git: the branch, the default branch and whether it's on it, how far ahead of
                                       and behind its upstream it is, as of the last fetch, and how many files are
                                       staged, changed but not staged, and new. Empty when the project isn't a repository
              its agent files          in AgentFiles: whether AGENTS.md is there, and CONVENTIONS.md's status: Current or
                                       Outdated when its Project facts block is ModuleForge's, Own when it has none, as the
                                       file is all the project's own, or Missing
              its command prefix       in CommandPrefix: the prefix callers see, and its Kind: Static, written into each
                                       function's name, or Dynamic, added when the module is imported by the
                                       DefaultCommandPrefix setting, in Setting. Then the prefix the exported functions
                                       share in their names, and how many exported functions there are
              the ModuleForge CI uses  in ModuleForgePinStatus: whether CI builds with the ModuleForge running this, from
                                       BuildDependencies.psd1's pin, as Invoke-MFPreFlight's ModuleForge step says, without
                                       asking PSGallery for the newest. Unknown when not run from the ModuleForge module
              its ignored outputs      in IgnoredOutputs: whether git ignores build/ and coverage.xml, which builds and test
                                       runs write at the project's root. Empty when the project isn't a repository
              its repositories         in Repositories: the repository policy, Default, SemiStrict or Strict, whether
                                       BuildRepositories.psd1 sets it, the repositories a build may take modules from,
                                       and anything in BuildRepositories.psd1 or BuildDependencies.psd1 that breaks the
                                       policy's rules, from ModuleForge's own copy of scripts/Get-MFBuildRepository.ps1
              its dependencies         in Dependencies: each module BuildDependencies.psd1 lists, with its pin, the
                                       repository it comes from, whether it's a build tool, and whether this machine has
                                       it: Installed, at a version the pin allows, OutsideRange, Missing, or Unknown when
                                       the pin can't be read. Install-MFProjectDependency saves the ones that aren't
                                       build tools
              its older defaults       in DefaultDifferences: each setting that checks less than a new project's defaults do,
                                       such as coverage that doesn't have to pass, with both values, whether the project
                                       has saved it, and the Update-MFProject call that changes it. An upgrade never
                                       changes a project's settings, so this is how an older project hears of them. Empty
                                       for a new project
              its audit, with -Audit   in Audit: files under source the build leaves out, and why, files with no test,
                                       private functions nothing calls, commands the code calls that nothing
                                       provides, and, as hints, tests at least 5 times as long as the code they
                                       test, and code repeated across functions, from ModuleForge's own copy of
                                       scripts/Invoke-MFModuleAudit.ps1. Empty without -Audit, so an ordinary call
                                       stays fast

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
            Every field as JSON, including the commits behind the next Release choice, the recent version tags, the git
            state and the agent files, for a script or an AI assistant to read without a table cutting anything off. One
            call starts a session.

            #### OUTPUT
            {
              "ModuleName": "MyModule",
              ...
              "NextReleaseDetail": {
                "Choice": "Next Prerelease",
                "Features": [ "3f2a1b9 feat(Get-Thing): adds -Force", "8c1d2e4 feat: Get-Other" ],
                ...
              },
              "VersionTags": [ { "Tag": "v1.2.0-prev003", "Version": "1.2.0-prev003" }, ..., { "Tag": "v1.1.0", "Version": "1.1.0" } ],
              "VersionTagCount": 24,
              ...
              "Git": { "Branch": "feat/thing", "DefaultBranch": "main", "OnDefaultBranch": false, "Upstream": "origin/feat/thing", "Ahead": 1, "Behind": 0, "Staged": 0, "Unstaged": 1, "Untracked": 1 },
              "AgentFiles": { "AgentsMd": true, "Conventions": "Current" },
              "CommandPrefix": { "Prefix": "ABC", "Kind": "Static", "Setting": null, "Shared": "ABC", "Functions": 12 },
              "ModuleForgePinStatus": { "Loaded": "1.6.0", "Status": "Passed", "Summary": "1.6.0, in BuildDependencies.psd1's [1.6.0, 2.0.0) pin for CI" },
              "IgnoredOutputs": { "Build": true, "Coverage": true }
            }

        .EXAMPLE
            (Get-MFProject -AllTags).VersionTags.Count

            #### DESCRIPTION
            Every version tag, not only those since the last stable release.

            #### OUTPUT
            24

        .EXAMPLE
            (Get-MFProject -Audit).Audit.Findings

            #### DESCRIPTION
            What the audit finds: files the build leaves out, files with no test, private functions nothing calls, and
            commands the code calls that nothing provides.

            #### OUTPUT
            Path                            Name          Reason
            ----                            ----          ------
            source/private/Get-Thing.txt    Get-Thing.txt Not a .ps1 file, so the build leaves it out
            source/functions/Get-Report.ps1 Get-Report    No Get-Report.Tests.ps1 in source or tests
            source/functions/Get-Report.ps1 Get-Helper    Called at line 12, but nothing provides it: ...

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFDynamicCodePath', '', Justification = "Runs ModuleForge's own resource/scripts/Invoke-MFModuleAudit.ps1 and Get-MFBuildRepository.ps1, which ship with the module")]
    [OutputType([PSCustomObject])]
    PARAM(
        #Root path of the module. Searches upward from the current working directory if not supplied
        [Parameter(ValueFromPipelineByPropertyName)]
        [alias('Path')]
        [string]$ModulePath,
        #Return JSON, with every field and versions as text, for a script or an AI assistant to read
        [Parameter()]
        [switch]$AsJson,
        #List every version tag, not only those since the last stable release and that release
        [Parameter()]
        [switch]$AllTags,
        #Audit the source: files the build leaves out, files with no test, private functions nothing calls, and commands
        #the code calls that nothing provides
        [Parameter()]
        [switch]$Audit,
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
        $versionTagCount = $versionTags.Count
        #The tags that decide the next version: those since the last stable release, and that release. Older ones were
        #most of a long-lived project's output, read at the start of every session for nothing
        if(!$AllTags)
        {
            $lastStable = [Array]::FindIndex([object[]]$versionTags, [Predicate[object]]{ param($Tag) !$Tag.Version.PreReleaseLabel })
            if($lastStable -ge 0){ $versionTags = @($versionTags[0..$lastStable]) }
        }
        $gitState = try{ Get-MFGitState -ModulePath $root -ErrorAction Stop }catch{ write-verbose "No git state: $($_.Exception.Message)" }
        $ignoredOutputs = try{ Get-MFIgnoredOutput -ModulePath $root -ErrorAction Stop }catch{ write-verbose "Can't say what git ignores: $($_.Exception.Message)" }

        #Whether CI builds with this ModuleForge, as preflight's ModuleForge step says, without its PSGallery check, which
        #needs the network. The pin is rebuilt from the facts, as Get-MFDependencyPinStatus reads it from the file
        $moduleForge = $MyInvocation.MyCommand.Module
        $pinStatus = if($moduleForge)
        {
            $prerelease = $moduleForge.PrivateData.PSData.Prerelease
            $loaded = "$($moduleForge.Version)$(if($prerelease){ "-$prerelease" })"
            $pin = if($facts.ModuleForgePin -or $facts.ModuleForgePinPrerelease){ @{ version = $facts.ModuleForgePin; prerelease = "$($facts.ModuleForgePinPrerelease)".ToLower() } }
            $status = Get-MFDependencyPinStatus -Version $loaded -Pin $pin
            [PSCustomObject][ordered]@{ Loaded = $loaded; Status = $status.Status; Summary = $status.Summary }
        }else{
            [PSCustomObject][ordered]@{ Loaded = $null; Status = 'Unknown'; Summary = 'Not run from the ModuleForge module, so its version is unknown' }
        }

        #IgnoredOutputs says what its warning about .gitignore does
        $templates = @(Get-MFProjectTemplate -ModulePath $root -ConfigFile $ConfigFile -WarningAction SilentlyContinue)
        $count = @{}
        foreach($group in $templates | Group-Object -Property Status){ $count[$group.Name] = $group.Count }
        $templateSummary = @(
            if($count['Current']){ "$($count['Current']) current" }
            if($count['Outdated']){ "$($count['Outdated']) outdated" }
            if($count['Missing']){ "$($count['Missing']) missing" }
            if($count['Moved']){ "$($count['Moved']) to move" }
            if($count['Customised']){ "$($count['Customised']) changed by you" }
            if($count['Leftover']){ "$($count['Leftover']) left from an earlier ModuleForge" }
            if($count['Merge']){ "$($count['Merge']) .new to bring across and delete" }
        ) -join ', '
        if($count['Outdated'] -or $count['Missing'] -or $count['Moved']){ $templateSummary += '. Update-MFProjectTemplate updates them' }
        if($count['Leftover']){ $templateSummary += '. Get-MFProjectTemplate says what to do with each one left' }

        $result = [ordered]@{}
        foreach($property in $facts.PSObject.Properties){ $result[$property.Name] = $property.Value }
        $result.LatestRelease = $next.Latest
        $result.LastStableRelease = $next.LastStable
        $result.NextRelease = $(if($next){ $next.Summary }else{ "Unknown, as $gitNote" })
        $result.NextReleaseDetail = $next
        $result.VersionTags = $versionTags
        $result.VersionTagCount = $versionTagCount
        $result.Templates = $templateSummary
        #Only the files that need a look, with their paths in the project. The summary counts the rest, and Get-MFProjectTemplate
        #lists every file, with its full path and source. Every project pays for this on each call, so it stays short
        $result.TemplateDetail = @($templates | Where-Object { $_.Status -notin 'Current', 'NotEnabled' } | Select-Object -Property Path, Status, Version, Platform, Kind, Name, Note)
        $result.Git = $gitState
        #CONVENTIONS.md's status from its Project facts block, which only a file from Add-MFConventions has
        $conventions = $templates.Where({ $_.Kind -eq 'Conventions' }, 'First')[0]
        $result.AgentFiles = [PSCustomObject][ordered]@{
            AgentsMd = Test-Path -LiteralPath (Join-Path -Path $root -ChildPath 'AGENTS.md') -PathType Leaf
            Conventions = if($conventions -and $conventions.Status -in 'Current', 'Outdated'){ $conventions.Status }
                          elseif(Test-Path -LiteralPath (Join-Path -Path $root -ChildPath 'CONVENTIONS.md') -PathType Leaf){ 'Own' }
                          else{ 'Missing' }
        }
        $result.CommandPrefix = Get-MFCommandPrefix -ModulePath $root -ConfigFile $ConfigFile
        $result.ModuleForgePinStatus = $pinStatus
        $result.IgnoredOutputs = $ignoredOutputs
        #The repository policy, and whether the project's files keep to it. ModuleForge's own copy of the script the
        #pipelines run, so it works before the project's templates are updated. It reads two data files, so it stays fast
        $repositoryScript = Join-Path -Path $resourceFolder -ChildPath 'scripts' -AdditionalChildPath 'Get-MFBuildRepository.ps1'
        $repositories = & $repositoryScript -ProjectPath $root
        $result.Repositories = [PSCustomObject][ordered]@{
            Policy = $repositories.Policy
            Declared = [bool]$repositories.File
            Feeds = @($repositories.Feeds)
            Problems = @($repositories.Problems)
            Warnings = @($repositories.Warnings)
        }
        #Whether each module BuildDependencies.psd1 lists is on this machine at a version its pin allows: on PSModulePath,
        #or in the folder Install-MFProjectDependency saves this project's in, which a new session hasn't on its path
        $searchPath = @(Get-MFProjectDependencyPath -ModulePath $root) + @($env:PSModulePath -split [IO.Path]::PathSeparator)
        $result.Dependencies = @(Get-MFDependencyStatus -Dependency @($repositories.Dependencies) -SearchPath $searchPath)
        $result.DefaultDifferences = @(Compare-MFProjectDefault -Facts $facts -ConfigPath (Join-Path -Path $root -ChildPath $ConfigFile) -DefaultBranch "$($gitState.DefaultBranch)")
        #ModuleForge's own copy, so it works before the project's templates are updated. Behind a switch, as it parses the source
        $result.Audit = if($Audit)
        {
            $auditScript = Join-Path -Path $resourceFolder -ChildPath 'scripts' -AdditionalChildPath 'Invoke-MFModuleAudit.ps1'
            @((& $auditScript -ProjectPath $root).Checks)
        }
        if($AsJson){ [PSCustomObject]$result | ConvertTo-MFJson }else{ [PSCustomObject]$result }
    }
}
