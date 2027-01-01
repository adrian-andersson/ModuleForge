---
layout: default
title: Rename-MFFunction
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Rename-MFFunction

## SYNOPSIS

Renames a function everywhere the project uses it, and keeps the old name working as an alias

## SYNTAX

### All parameter sets

```
Rename-MFFunction [-Name] <string> [-NewName] <string> [-NoAlias] [-ModulePath <string>] [-Force]
 [-WhatIf] [-Confirm] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Changes the function, its file, its tests' files, and its name wherever a .ps1 file under source, tests or buildTest
has it: calls, mocks, help, comments and the lists of files the tests load.
The README and about topics are changed
too, as they describe the module as it is now.
Files are renamed with git, so their history follows.

An exported function that a release has had keeps its old name as an alias, so the rename doesn't break anyone.
-NoAlias leaves it out, which is a breaking change.
A function no release has had doesn't need one.

What it can't be sure of comes back as a Check, for you to read, and is left as it is:
  - the name anywhere else, such as a changelog, a workflow or a .psd1
  - a name built at runtime that could be this one, such as & "Get-$Kind"
  - another module's command with the same name
  - a name without a hyphen, where it's in text and could be any word

Nothing is committed.
-WhatIf gives the same list, and changes nothing.
Run Invoke-MFPreFlight afterwards.

## EXAMPLES

### EXAMPLE 1

Rename-MFFunction -Name Get-Report -NewName Get-Summary

#### DESCRIPTION
Renames Get-Report.
The project's function prefix is written into the new name when it has one, as New-MFFunction
does.

#### OUTPUT
Action File                                      Line Detail
------ ----                                      ---- ------
Move   source/functions/Get-Report.ps1                to source/functions/Get-Summary.ps1
Move   source/functions/Get-Report.Tests.ps1          to source/functions/Get-Summary.Tests.ps1
Change source/functions/Get-Summary.ps1             1 function Get-Summary
Change source/functions/Get-Summary.ps1            20 [Alias('Get-Report')]
Change source/functions/Send-Mail.ps1              31 $report = Get-Summary -Since $date
Change README.md                                   12 Run Get-Summary to start
Check  CHANGELOG.md                                 8 Has the old name: Get-Report reads the archive too

### EXAMPLE 2

Rename-MFFunction -Name Get-Report -NewName Get-Summary -WhatIf | Where-Object Action -eq Check

#### DESCRIPTION
What would be left to look at by hand, before renaming anything.

### EXAMPLE 3

Rename-MFFunction -Name printTree -NewName Show-Tree

#### DESCRIPTION
Gives a function from an older script a Verb-Noun name.
printTree is changed where it's called, and stays as an alias
if a release has had it.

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

### -Force

Use the new name even if its verb isn't an approved PowerShell verb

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

The function's name now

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
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -NewName

Its new name, which is Verb-Noun, such as Get-Thing

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 1
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -NoAlias

Don't keep the old name as an alias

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

## OUTPUTS

### [PSCustomObject] - One for each thing done or to do: Action

{{ Fill in the Description }}

### System.Management.Automation.PSObject

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


