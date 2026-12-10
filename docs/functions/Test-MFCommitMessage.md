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

### All parameter sets

```
Test-MFCommitMessage [-Message] <string> [-ModulePath <string>] [-ConfigFile <string>]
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
  - Left out, perhaps by mistake, for no prefix, or a prefix the project doesn't know, with a suggestion

Valid is $false only for a mistake.
A subject over 120 characters is valid, with a note, as it reads poorly
as a line in the release notes.

The subject is the first line.
Anything after it is the body.
Outside a ModuleForge project, it uses the
default prefixes, as Get-MFGitPrefixHelp does.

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

## PARAMETERS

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
- Name: (All)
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


