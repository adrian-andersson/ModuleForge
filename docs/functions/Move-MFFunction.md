---
layout: default
title: Move-MFFunction
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Move-MFFunction

## SYNOPSIS

Moves a function, class, enum or validation attribute to another subfolder, with the tests beside it

## SYNTAX

### All parameter sets

```
Move-MFFunction [-Name] <string> [[-Folder] <string>] [-Type <string>] [-ModulePath <string>]
 [-Force] [-WhatIf] [-Confirm] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Finds the file by the name of what's in it, and moves it with git, so its history follows.
Tests beside it go too.
Tests in the project's tests folder stay, as they find the function by name.
A subfolder left empty is removed.

Subfolders only group files for people: the build, .mfignore and the tests find them by name, so nothing else has to
change.
What a move can break is a path to the file, so each one in the project comes back as a Check, for you to
change.

-Type moves a function between the exported folder and source/private.
That changes what the module exports, so it
needs -Force.

Nothing is committed.
-WhatIf gives the same list, and moves nothing.

## EXAMPLES

### EXAMPLE 1

Move-MFFunction -Name Get-Report -Folder reports

#### DESCRIPTION
Moves Get-Report, and its test, into the reports subfolder of the folder it's in.
Makes reports if it isn't there.

#### OUTPUT
Action File                                     Line Detail
------ ----                                     ---- ------
Move   source/functions/Get-Report.ps1               to source/functions/reports/Get-Report.ps1
Move   source/functions/Get-Report.Tests.ps1         to source/functions/reports/Get-Report.Tests.ps1
Check  README.md                                  12 Has a path to it: See source/functions/Get-Report.ps1

### EXAMPLE 2

Get-ChildItem source/private -File -Filter *Report*.ps1 | Move-MFFunction -Folder reports

#### DESCRIPTION
Moves every file at the top of source/private with Report in its name.
Test files are passed over, as each goes with
its function.

### EXAMPLE 3

Move-MFFunction -Name Get-Report -Type Private -Force

#### DESCRIPTION
Stops exporting Get-Report, and keeps it in the same subfolder.
A breaking change, when a release has had it.

### EXAMPLE 4

Move-MFFunction -Name Get-Report -Folder .

#### DESCRIPTION
Moves it out of its subfolder, to the top of the folder it's in, such as source/functions.

## PARAMETERS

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

### -Folder

The subfolder to move it to, such as reports, under the folder for its type.
A full stop is the top of that folder.
Needed unless -Type is given, which keeps the subfolder it has

```yaml
Type: System.String
DefaultValue: ''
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

### -Force

Change whether the function is exported, with -Type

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
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Name

The function, class, enum or validation attribute.
A file name, such as Get-Thing.ps1, is read as its name, so files
from Get-ChildItem can be piped in

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 0
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: true
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Type

Functions, also called Public, to export the function, or Private to stop exporting it.
Needs -Force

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

### CommonParameters

This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable,
-InformationAction, -InformationVariable, -OutBuffer, -OutVariable, -PipelineVariable,
-ProgressAction, -Verbose, -WarningAction, and -WarningVariable. For more information, see
[about_CommonParameters](https://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

### System.String

{{ Fill in the Description }}

## OUTPUTS

### [PSCustomObject] - One for each thing done or to do: Action

{{ Fill in the Description }}

### System.Management.Automation.PSObject

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


