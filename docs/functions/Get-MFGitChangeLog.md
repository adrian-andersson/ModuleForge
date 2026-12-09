---
layout: default
title: Get-MFGitChangeLog
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Get-MFGitChangeLog

## SYNOPSIS

Generates a markdown changelog from Git commit messages between the latest and previous tags.

## SYNTAX

### Default (Default)

```
Get-MFGitChangeLog [-ChangeLogTypes <hashtable>] [-Attribution] [-ProjectUri <string>]
 [<CommonParameters>]
```

### All

```
Get-MFGitChangeLog -All [-ChangeLogTypes <hashtable>] [-Attribution] [-ProjectUri <string>]
 [<CommonParameters>]
```

### FromLastTag

```
Get-MFGitChangeLog -FromLastTag [-ChangeLogTypes <hashtable>] [-Attribution] [-ProjectUri <string>]
 [<CommonParameters>]
```

### FromLastStable

```
Get-MFGitChangeLog -FromLastStable [-ChangeLogTypes <hashtable>] [-ToTag <string>] [-Attribution]
 [-ProjectUri <string>] [<CommonParameters>]
```

### FromTag

```
Get-MFGitChangeLog -FromTag <string> [-ChangeLogTypes <hashtable>] [-ToTag <string>] [-Attribution]
 [-ProjectUri <string>] [<CommonParameters>]
```

### ToTag

```
Get-MFGitChangeLog -ToTag <string> [-ChangeLogTypes <hashtable>] [-Attribution]
 [-ProjectUri <string>] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

This function retrieves Git commit messages between the latest and previous tags, categorizes them based on predefined types, and formats them into a markdown changelog.
It ensures the Git environment is correctly set up and handles errors if Git is not recognized or tags are not found.

Each commit subject is read as <type>(<scope>)!: <description>, where the scope and ! are optional:
  - Breaking Changes come first.
A ! after the type, or a BREAKING CHANGE: line in the body, lists the commit there
  - Commits with a scope are listed under a bullet for the scope, such as feat(Get-Thing): adds -Force
  - Only the subject is shown.
A skip-changelog: true line in the body leaves the commit out
  - Squash merges keep their prefix: an Azure DevOps "Merged PR 12:" and a GitHub " (#12)" are read past

With attribution on, through -Attribution or Update-MFProject -ChangelogAttribution $true, each entry ends with
who wrote it and the pull request it came in through, or its commit, linked to the project's repository.

feat, fix, perf, refactor and docs are listed.
chore, ci and test are known, but left out.
A project changes that
with Update-MFProject -ChangeLogTypes, kept in moduleForgeConfig.xml, so Build and Release and the docs changelog
both follow it: @{ ci = $true } lists ci, @{ docs = $false } leaves docs out, and @{ security = 'Security Fixes' }
adds a prefix.
-ChangeLogTypes here replaces all of that for one call.

## EXAMPLES

### EXAMPLE 1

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

### EXAMPLE 2

Get-MFGitChangeLog

#### DESCRIPTION
Call the `Get-MFGitChangeLog` function with default change Log Types.
The function will generate a markdown changelog that can be sent to release or artifact notes.

#### OUTPUT
# Change Log
Version: v1.0.0 --> v1.1.0
## New Features
- Added new authentication module
## Bug Fixes
- Fixed issue with user login

### EXAMPLE 3

Get-MFGitChangeLog -ChangeLogTypes @{
'feat' = 'New Features'
'fix' = 'Bug Fixes'
'chore' = 'Chore and Pipeline work'
'test' = 'Test Changes'
}

#### DESCRIPTION
Lists exactly these types, for this call only, in place of the defaults and the project's changeLogTypes.
To change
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

### EXAMPLE 4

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

### EXAMPLE 5

Get-MFGitChangeLog -FromLastStable

#### DESCRIPTION
Everything since the last stable release, as one changelog.
Build and Release uses this for a stable release, so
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

### EXAMPLE 6

Get-MFGitChangeLog -FromTag v1.4.0 -ToTag v1.5.0

#### DESCRIPTION
The changes between any two tags, such as to write the notes for a release again.
Either one works on its own:
-FromTag runs to now, and -ToTag starts at the release before it.
With -FromLastStable, -ToTag gives a past
stable release's notes for its whole series.

#### OUTPUT
# Change Log

## Version: v1.4.0 --> v1.5.0

## New Features

- Adds New-Thing

### EXAMPLE 7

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

## PARAMETERS

### -All

Switch to get a full changelog for ALL tags

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: All
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Attribution

End each entry with who wrote it and the pull request or commit it came in through.
Uses changelogAttribution
in moduleForgeConfig.xml when not given, which Update-MFProject -ChangelogAttribution sets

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

### -ChangeLogTypes

The prefixes to list, each with its heading: Key = git type; Value = Heading.
Replaces the defaults and the project's
changeLogTypes.
When not given: feat, fix, perf, refactor and docs, with the changes in the project's changeLogTypes,
which Update-MFProject -ChangeLogTypes sets

```yaml
Type: System.Collections.Hashtable
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: Named
  IsRequired: false
  ValueFromPipeline: true
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -FromLastStable

Switch to get the changelog since the last stable release, so a stable release describes its whole prerelease
series.
With -ToTag, the changelog for that release since the stable release before it

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: FromLastStable
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -FromLastTag

Switch to get the changelog from the last tag until this point.

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: FromLastTag
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -FromTag

The tag to start from.
Runs to -ToTag if given, otherwise to now

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: FromTag
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ProjectUri

The repository to link pull requests and commits to.
Uses projectUri in moduleForgeConfig.xml when not given

```yaml
Type: System.String
DefaultValue: ''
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

### -ToTag

The tag to end at.
On its own, starts from the release before it by version

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: FromLastStable
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
- Name: ToTag
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
- Name: FromTag
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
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

### [hashtable] - Accepts changeLogTypes hashtable via parameter or pipeline

{{ Fill in the Description }}

### System.Collections.Hashtable

{{ Fill in the Description }}

## OUTPUTS

### [STRING] - Returns a Markdown Compatible string output that can be redirected to a file

{{ Fill in the Description }}

### System.String

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


