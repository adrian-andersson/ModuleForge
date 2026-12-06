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
Get-MFProject [[-ModulePath] <string>] [[-ConfigFile] <string>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Everything a person or an AI assistant needs at the start of a session, without running anything slow:
  the project's facts      its name, where functions and tests go, the CI and optional workflows in use,
                           its Project Rules, its commit prefixes, and the ModuleForge version CI builds with,
                           with defaults filled in for settings an older config doesn't have
  its versions             the latest release, and the last stable one, from the version tags
  the next release         the Release choice the changes since the last stable release need, as
                           Invoke-MFPreFlight works it out, with the commits that decided it
  its templates            how many of the files ModuleForge manages are current, outdated, missing or changed

Run from anywhere inside the project.
It reads files and git, and runs no tests or builds, so it takes about a
second.
Invoke-MFPreFlight runs the checks.

## EXAMPLES

### EXAMPLE 1

Get-MFProject

#### DESCRIPTION
Where the project in the current folder stands.

#### OUTPUT
ModuleName                : MyModule
ExportFolders             : {functions}
PreferredPublicFolder     : Functions
PreferredTestFileLocation : SideBySide
Platforms                 : {GitHub}
OptionalWorkflows         : {BuildTest}
RuleSets                  : {CLM, CrossPlatform, HelpExamples}
ModuleForgePin            : [1.5.0, 2.0.0)
LatestRelease             : v1.2.0-prev003
LastStableRelease         : v1.1.0
NextRelease               : Next Prerelease, carrying on v1.2.0-prev003, or Promote to Stable once it's tested.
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

## PARAMETERS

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


