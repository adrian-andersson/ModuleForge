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
New-MFFunction [-Name] <string> [-Only <string>] [-SkipDependency] [-Type <string>]
 [-Folder <string>] [-ModulePath <string>] [-Force] [-WhatIf] [-Confirm] [<CommonParameters>]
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

A new function does nothing yet, and no test calls it, so its coverage is 0% until one does.
New-MFFunction
says so when it's done, as an information message, which -InformationAction SilentlyContinue turns off.

Where the test goes comes from preferredTestFileLocation in moduleForgeConfig.xml: SideBySide, the default,
or TestsFolder.
Set it with Update-MFProject -PreferredTestFileLocation.

An exported function goes in source/functions or source/public, from preferredPublicFolder in
moduleForgeConfig.xml.
The build reads both.
Set it with Update-MFProject -PreferredPublicFolder.

A project with a functionPrefix in moduleForgeConfig.xml has it written into each new function's name, public or
private, so with ABC, Get-Thing is made as Get-ABCThing, in Get-ABCThing.ps1.
A name that has it already is left
as it is.
Set it with Update-MFProject -FunctionPrefix.

It won't create a file whose name is already used anywhere under source, as the build and the tests both find
files by name.
Nor one for a name another file already defines, as a function or an alias, or a class or an
enum, as the build would put both in the module and only the last would be used.
A function whose verb isn't an
approved PowerShell verb is refused too, unless you use -Force.
One with the name of one of PowerShell's own
commands is made, with a warning, as it would run instead of PowerShell's.

-Only makes one of the two files.
-Only Test is for code that's already written, such as a module brought
across from another project: it finds the file by name, makes its test, and lists the files it uses in the
test's BeforeAll, from Get-MFDependencyTree, so the test loads what it needs.
-SkipDependency leaves them out.
Pipe files from Get-ChildItem to make a test for each.

## EXAMPLES

### EXAMPLE 1

New-MFFunction -Name Get-Thing

#### DESCRIPTION
Adds a public function, exported by the module, and its test.

#### OUTPUT
source/public/Get-Thing.ps1 and source/public/Get-Thing.Tests.ps1, or in source/functions, when that's the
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

### EXAMPLE 4

New-MFFunction -Name Get-Report -Only Test

#### DESCRIPTION
Makes a test for Get-Report.ps1, which is already under source.
Its BeforeAll loads the files Get-Report
uses, and the files they use, before Get-Report itself.

#### OUTPUT
Get-Report.Tests.ps1, beside Get-Report.ps1, or in the tests folder

### EXAMPLE 5

Get-ChildItem source/public -Recurse -Filter *.ps1 | Where-Object Name -notlike '*.Tests.ps1' | New-MFFunction -Only Test

#### DESCRIPTION
Makes a test for every exported function, after moving a module's functions into source/public.
A function
that already has a test is refused, and the rest carry on.

#### OUTPUT
A test file for each function

### EXAMPLE 6

New-MFFunction -Name Get-Thing -Only Function

#### DESCRIPTION
Makes only the source file, without a test.

#### OUTPUT
source/public/Get-Thing.ps1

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
A function's name is Verb-Noun, such as Get-Thing.
A file name, such as Get-Thing.ps1, is read as its name, so files from Get-ChildItem can be piped in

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

### -Only

Make only one of the two files.
Function makes only the source file, of whatever type.
Test makes only the test,
for a function, class, enum or validation attribute already under source, such as one brought from another
project.
It's found by name, and the test goes beside it, or in the tests folder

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

### -SkipDependency

With -Only Test, load only the file under test, rather than also listing the files it uses, from
Get-MFDependencyTree, in the test's BeforeAll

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

### System.String

{{ Fill in the Description }}

## OUTPUTS

### [System.IO.FileInfo] - The source file and the test file it created

{{ Fill in the Description }}

### System.IO.FileInfo

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


