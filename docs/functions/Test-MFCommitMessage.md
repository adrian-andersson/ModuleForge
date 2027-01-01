---
layout: default
title: Test-MFCommitMessage
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Test-MFCommitMessage

## SYNOPSIS

Checks a commit message before you commit: will the release notes list it, and under which heading

## SYNTAX

### Message (Default)

```
Test-MFCommitMessage [-Message] <string> [-ModulePath <string>] [-AsJson] [-ConfigFile <string>]
 [<CommonParameters>]
```

### Range

```
Test-MFCommitMessage -Range <string> [-ModulePath <string>] [-AsJson] [-ConfigFile <string>]
 [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Reads a commit message as the changelog will, with the project's own prefixes from changeLogTypes, and says
where it ends up:
  - In the release notes, under its heading, or under Breaking Changes for a ! or a BREAKING CHANGE: line
  - Left out on purpose, for a prefix the project leaves out, such as chore:, or a skip-changelog: true line
  - Left out, perhaps by mistake, for no prefix, or a prefix the project doesn't know, with a suggestion.
    A prefix with no colon after it, and a revert, each get a reason of their own

Valid is $false only for a mistake.
A subject over 120 characters is valid, with a note, as it reads poorly
as a line in the release notes.

A fix: whose scope is a function that didn't exist at the last version tag gets feat: as its suggestion, as
nobody has had the function yet: its fix is part of the feat that adds it.
It's still valid.

The subject is the first line.
Anything after it is the body.
Outside a ModuleForge project, it uses the
default prefixes, as Get-MFGitPrefixHelp does.

-Range checks every commit in a git range at once, such as a branch's commits, leaving out merges, newest
first, each with its short hash as Commit.

-AsJson returns every result as one JSON array, even for one message, for a script or an AI assistant.
Get-MFVersion -Schema Test-MFCommitMessage gives its shape.

## EXAMPLES

### EXAMPLE 1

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

### EXAMPLE 2

Test-MFCommitMessage 'feature: adds -Force'

#### DESCRIPTION
A prefix the project doesn't know, so it would be left out of the release notes.

#### OUTPUT
Valid          : False
Outcome        : UnknownPrefix
Reason         : feature: isn't a prefix this project knows, so it's left out of the release notes
Suggestion     : feat: adds -Force

### EXAMPLE 3

git log -1 --format=%B | Out-String | Test-MFCommitMessage

#### DESCRIPTION
Checks the last commit's message, subject and body.

### EXAMPLE 4

Test-MFCommitMessage -Range main..HEAD | Where-Object { !$_.Valid -or $_.Suggestion }

#### DESCRIPTION
Checks every commit on the current branch, and shows the ones to fix or reconsider before pushing.

### EXAMPLE 5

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

## PARAMETERS

### -AsJson

Return every result as one JSON array, for a script or an AI assistant to read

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

Name of the ModuleForge config file

```yaml
Type: System.String
DefaultValue: moduleForgeConfig.xml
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

### -Message

The commit message: its subject, and optionally a blank line and a body

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: Message
  Position: 0
  IsRequired: true
  ValueFromPipeline: true
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ModulePath

Where to look for the project, for its prefixes.
The current folder by default

```yaml
Type: System.String
DefaultValue: $(Get-Location).Path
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

### -Range

A git range whose commits to check, such as main..HEAD for the current branch's.
Merges are left out

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: Range
  Position: Named
  IsRequired: true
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

### System.String

{{ Fill in the Description }}

## OUTPUTS

### [PSCustomObject] - Valid

{{ Fill in the Description }}

### System.Management.Automation.PSObject

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


