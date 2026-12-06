---
layout: default
title: New-MFFunction
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# New-MFFunction

## SYNOPSIS

Adds a function, class, enum or validation attribute to a ModuleForge project, with its Pester test, ready to work on.

## SYNTAX

### All parameter sets

```
New-MFFunction [-Name] <string> [-Type <string>] [-Folder <string>] [-ModulePath <string>] [-Force]
 [-WhatIf] [-Confirm]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Creates the source file in the folder its type belongs in, from a template with the project's conventions built
in, and its test file beside it or in the project's tests folder.

For a function, the source file has comment-based help with an .EXAMPLE, which the docs are generated from,
[CmdletBinding()], and the verbose and debug lines.
Classes, enums and validation attributes get a starting
shape to fill in.

The test finds the project root, loads the file under test from source by name with
scripts/Get-MFTestDependency.ps1, and checks it was loaded from there.
That's all it tests: what the code does
is yours to test.
It loads the file by name, so it works whether it's beside the source or in the tests folder.

Where the test goes comes from preferredTestFileLocation in moduleForgeConfig.xml: SideBySide, the default,
or TestsFolder.
Set it with Update-MFProject -PreferredTestFileLocation.

An exported function goes in source/functions or source/public, from preferredPublicFolder in
moduleForgeConfig.xml.
The build reads both.
Set it with Update-MFProject -PreferredPublicFolder.

It won't create a file whose name is already used anywhere under source, as the build and the tests both find
files by name.
A function whose verb isn't an approved PowerShell verb is refused too, unless you use -Force.

## EXAMPLES

### EXAMPLE 1

New-MFFunction -Name Get-Thing

#### DESCRIPTION
Adds a public function, exported by the module, and its test.

#### OUTPUT
source/functions/Get-Thing.ps1 and source/functions/Get-Thing.Tests.ps1, or in source/public, when that's the
project's preferredPublicFolder

### EXAMPLE 2

New-MFFunction -Name Format-ThingSize -Type Private -Folder reports

#### DESCRIPTION
Adds a helper function, in an area subfolder.
Private functions are built into the module but not exported.

#### OUTPUT
source/private/reports/Format-ThingSize.ps1 and its test

### EXAMPLE 3

New-MFFunction -Name ValidateThingName -Type ValidationClasses

#### DESCRIPTION
Adds a validation attribute.
The name gets Attribute added to the end, so it's used on a parameter as
[ValidateThingName()].

#### OUTPUT
source/validationClasses/ValidateThingNameAttribute.ps1 and its test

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

A subfolder to group it in, such as reports, under the type's folder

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

### -Force

Create a function even if its verb isn't an approved PowerShell verb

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
DefaultValue: $(Get-Location).path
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

The name of the function, class, enum or validation attribute.
A function's name is Verb-Noun, such as Get-Thing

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

### -Type

What to add, which decides the source folder: Functions, the default, which are exported, and also called Public;
Private helper functions; Classes; Enums; or ValidationClasses, for validation attributes

```yaml
Type: System.String
DefaultValue: Functions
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

### [System.IO.FileInfo] - The source file and the test file it created

{{ Fill in the Description }}

### System.IO.FileInfo

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


