---
layout: default
title: Add-MFConventions
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Add-MFConventions

## SYNOPSIS

Adds CONVENTIONS.md, the project's rules and facts for people and AI assistants, and an AGENTS.md pointing to it

## SYNTAX

### All parameter sets

```
Add-MFConventions [[-ModulePath] <string>] [[-ConfigFile] <string>] [-Force] [-WriteNew] [-WhatIf]
 [-Confirm] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Adds a CONVENTIONS.md to the project root: how the module is built, tested and released, with rules, samples and
a definition of done, for contributors and for AI coding assistants to read before they change anything.

The file is yours to change, apart from one block of Project facts between <!-- moduleforge:start --> and
<!-- moduleforge:end -->, which ModuleForge writes from the project's settings: where functions and tests go,
the CI and Project Rules in use, the commit prefixes, and the commands for each step.
Update-MFProjectTemplate
keeps that block up to date, and touches nothing else in the file.

Also adds an AGENTS.md, which many AI tools read first, saying to read and follow CONVENTIONS.md.
An AGENTS.md
the project already has is left alone, with a warning if it doesn't mention CONVENTIONS.md.

A CONVENTIONS.md the project already has keeps its text.
Its block is brought up to date, or added at the end
when it hasn't got one.
-Force replaces the whole file with ModuleForge's.

ModuleForge's own text changes between versions, and an upgrade never changes yours.
-WriteNew writes it beside
yours, as CONVENTIONS.md.new, when the two differ, to bring across what you want and then delete.

## EXAMPLES

### EXAMPLE 1

Add-MFConventions

#### DESCRIPTION
Adds CONVENTIONS.md and AGENTS.md to the project in the current folder.

#### OUTPUT
Path           Action
----           ------
CONVENTIONS.md Added
AGENTS.md      Added

### EXAMPLE 2

Add-MFConventions -WriteNew

#### DESCRIPTION
After an upgrade, writes ModuleForge's current text beside the project's own, to compare.

#### OUTPUT
Path               Action
----               ------
CONVENTIONS.md     Updated
CONVENTIONS.md.new WroteNewBeside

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

### -Confirm

Prompts you for confirmation before running the cmdlet.

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: ''
SupportsWildcards: false
Aliases:
- cf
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

### -Force

Replace an existing CONVENTIONS.md with ModuleForge's, rather than only bringing its block up to date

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

### -ModulePath

Root path of the module.
Uses the current working directory by default

```yaml
Type: System.String
DefaultValue: $(Get-Location).Path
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

### -WhatIf

Runs the command in a mode that only reports what would happen without performing the actions.

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: ''
SupportsWildcards: false
Aliases:
- wi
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

### -WriteNew

Write ModuleForge's current text beside a CONVENTIONS.md that differs from it, as CONVENTIONS.md.new, to compare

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


