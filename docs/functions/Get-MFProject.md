---
layout: default
title: Get-MFProject
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Get-MFProject

## SYNOPSIS

Shows where a ModuleForge project stands, in one fast call: its settings, versions, next release and templates

## SYNTAX

### All parameter sets

```
Get-MFProject [[-ModulePath] <string>] [[-ConfigFile] <string>] [-AsJson] [-AllTags] [-Audit]
 [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Everything a person or an AI assistant needs at the start of a session, without running anything slow:
  the project's facts      its name, where functions and tests go, the CI and optional workflows in use,
                           its Project Rules, its commit prefixes, and the ModuleForge version CI builds with,
                           with defaults filled in for settings an older config doesn't have
  its versions             the latest release, and the last stable one, from the version tags.
VersionTags
                           lists the tags since the last stable release, and that release, each read as a
                           version, newest first: the ones that decide the next version.
VersionTagCount says
                           how many there are in all, and -AllTags lists every one
  the next release         the Release choice the changes since the last stable release need, as
                           Invoke-MFPreFlight works it out, with the commits that decided it
  its templates            how many of the files ModuleForge manages are current, outdated, missing or changed,
                           in Templates, and in TemplateDetail each one that isn't current, with its path in
                           the project.
Get-MFProjectTemplate lists every file, current ones too
  its git state            in Git: the branch, the default branch and whether it's on it, how far ahead of
                           and behind its upstream it is, as of the last fetch, and how many files are
                           staged, changed but not staged, and new.
Empty when the project isn't a repository
  its agent files          in AgentFiles: whether AGENTS.md is there, and CONVENTIONS.md's status: Current or
                           Outdated when its Project facts block is ModuleForge's, Own when it has none, as the
                           file is all the project's own, or Missing
  its command prefix       in CommandPrefix: the prefix callers see, and its Kind: Static, written into each
                           function's name, or Dynamic, added when the module is imported by the
                           DefaultCommandPrefix setting, in Setting.
Then the prefix the exported functions
                           share in their names, and how many exported functions there are
  the ModuleForge CI uses  in ModuleForgePinStatus: whether CI builds with the ModuleForge running this, from
                           BuildDependencies.psd1's pin, as Invoke-MFPreFlight's ModuleForge step says, without
                           asking PSGallery for the newest.
Unknown when not run from the ModuleForge module
  its ignored outputs      in IgnoredOutputs: whether git ignores build/ and coverage.xml, which builds and test
                           runs write at the project's root.
Empty when the project isn't a repository
  its repositories         in Repositories: the repository policy, Default or Strict, whether
                           BuildRepositories.psd1 sets it, the repositories a build may take modules from,
                           and anything in BuildRepositories.psd1 or BuildDependencies.psd1 that breaks the
                           policy's rules, from ModuleForge's own copy of scripts/Get-MFBuildRepository.ps1
  its dependencies         in Dependencies: each module BuildDependencies.psd1 lists, with its pin, the
                           repository it comes from, whether it's a build tool, and whether this machine has
                           it: Installed, at a version the pin allows, OutsideRange, Missing, or Unknown when
                           the pin can't be read.
Install-MFProjectDependency saves the ones that aren't
                           build tools
  its older defaults       in DefaultDifferences: each setting that checks less than a new project's defaults do,
                           such as coverage that doesn't have to pass, with both values, whether the project
                           has saved it, and the Update-MFProject call that changes it.
An upgrade never
                           changes a project's settings, so this is how an older project hears of them.
Empty
                           for a new project
  its audit, with -Audit   in Audit: files under source the build leaves out, and why, files with no test,
                           private functions nothing calls, commands the code calls that nothing
                           provides, names that clash, and, as hints, tests at least 5 times as long as the code they
                           test, and code repeated across functions, from ModuleForge's own copy of
                           scripts/Invoke-MFModuleAudit.ps1.
Empty without -Audit, so an ordinary call
                           stays fast

Run from anywhere inside the project.
It reads files and git, and runs no tests or builds, so it takes about a
second.
Invoke-MFPreFlight runs the checks.
-AsJson returns it all as JSON, for a script or an AI assistant.

## EXAMPLES

### EXAMPLE 1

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
NextRelease               : Next Prerelease, carrying on v1.2.0-prev003, then Promote to Stable once it's tested and nothing else is coming for the series.
2 new features since v1.1.0
Templates                 : 14 current, 1 changed by you

### EXAMPLE 2

(Get-MFProject).ChangeLogPrefixes | Where-Object Included

#### DESCRIPTION
The commit prefixes this project lists in its release notes, with their headings.

#### OUTPUT
Prefix   Heading                  Included Type
------   -------                  -------- ----
feat     New Features                 True Feature
fix      Bug Fixes                    True Fix

### EXAMPLE 3

Get-MFProject -AsJson

#### DESCRIPTION
Every field as JSON, including the commits behind the next Release choice, the recent version tags, the git
state and the agent files, for a script or an AI assistant to read without a table cutting anything off.
One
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

### EXAMPLE 4

(Get-MFProject -AllTags).VersionTags.Count

#### DESCRIPTION
Every version tag, not only those since the last stable release.

#### OUTPUT
24

### EXAMPLE 5

(Get-MFProject -Audit).Audit.Findings

#### DESCRIPTION
What the audit finds: files the build leaves out, files with no test, private functions nothing calls,
commands the code calls that nothing provides, and names that clash.

#### OUTPUT
Path                            Name          Reason
----                            ----          ------
source/private/Get-Thing.txt    Get-Thing.txt Not a .ps1 file, so the build leaves it out
source/functions/Get-Report.ps1 Get-Report    No Get-Report.Tests.ps1 in source or tests
source/functions/Get-Report.ps1 Get-Helper    Called at line 12, but nothing provides it: ...

## PARAMETERS

### -AllTags

List every version tag, not only those since the last stable release and that release

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -AsJson

Return JSON, with every field and versions as text, for a script or an AI assistant to read

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Audit

Audit the source: files the build leaves out, files with no test, private functions nothing calls, commands
the code calls that nothing provides, and names that clash

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ConfigFile

Module Config reference

```yaml
Type: System.String
DefaultValue: moduleForgeConfig.xml
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 1
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ModulePath

Root path of the module.
Searches upward from the current working directory if not supplied

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases:
- Path
ParameterSets:
- Name: (All)
  Position: 0
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: true
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### CommonParameters

This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable,
-InformationAction, -InformationVariable, -OutBuffer, -OutVariable, -PipelineVariable,
-ProgressAction, -Verbose, -WarningAction, and -WarningVariable. For more information, see
[about_CommonParameters](https://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

### System.String

{{ Fill in the Description }}

## OUTPUTS

### System.Management.Automation.PSObject

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


