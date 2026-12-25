---
layout: default
title: Get-MFVersion
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Get-MFVersion

## SYNOPSIS

Says which ModuleForge is loaded, what it can do, and the shape of each command's -AsJson output

## SYNTAX

### All parameter sets

```
Get-MFVersion [[-Schema] <string>] [-AsJson] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

For a script or an AI assistant to check what it's working with, rather than guess from a version number:
  Version        the loaded ModuleForge's version, with its prerelease label, such as 1.6.0-prev008, which
                 Get-Module leaves out
  Features       what this ModuleForge can do, such as TestScope.Affected for Invoke-MFPreFlight
                 -TestScope Affected.
Check for a feature, not a version: a feature stays listed while it's
                 there, under the same name
  OutputSchemas  the version of each -AsJson output's shape, such as Get-MFProject's.
It goes up when a field
                 is added, renamed or removed, or changes type

-Schema gives one command's -AsJson shape in full, as JSON Schema, only when asked, so the usual call stays short.

A ModuleForge older than this command has none of it: Get-Command Get-MFVersion failing says as much.

## EXAMPLES

### EXAMPLE 1

Get-MFVersion

#### DESCRIPTION
The loaded ModuleForge.

#### OUTPUT
Name          : ModuleForge
Version       : 1.6.0-prev009
Features      : {Build.PreRelease, Build.PreRelease.Import, CommitMessage.Check, CommitMessage.Range...}
OutputSchemas : @{Find-MFRepeatedCode=1; Find-MFSimilarFunction=2; Get-MFProject=1; Get-MFProjectTemplate=1; Get-MFVersion=1; Invoke-MFPreFlight=1; Test-MFCommitMessage=1}

### EXAMPLE 2

(Get-MFVersion).Features -contains 'PreFlight.Snapshot'

#### DESCRIPTION
Whether this ModuleForge's Invoke-MFPreFlight has -Snapshot.

#### OUTPUT
True

### EXAMPLE 3

Get-MFVersion -Schema Get-MFProject -AsJson

#### DESCRIPTION
The shape of Get-MFProject -AsJson, as JSON Schema.

#### OUTPUT
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "title": "Get-MFProject -AsJson",
  ...
}

## PARAMETERS

### -AsJson

Return JSON, for a script or an AI assistant to read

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

### -Schema

A command whose -AsJson shape to give in full, as JSON Schema
Completers run outside the module, so ask the module's own command for its schemas.
The word typed so far is
the third argument PowerShell passes, read from $args, as the others aren't needed

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 0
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

## OUTPUTS

### System.Management.Automation.PSObject

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


