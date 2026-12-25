---
layout: default
title: Update-MFProjectTemplate
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Update-MFProjectTemplate

## SYNOPSIS

Brings the workflows, scripts and Project Rules ModuleForge gave a project up to date, keeping your changes

## SYNTAX

### All parameter sets

```
Update-MFProjectTemplate [[-ModulePath] <string>] [[-ConfigFile] <string>] [-WriteNew] [-WhatIf]
 [-Confirm] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Updates each file Get-MFProjectTemplate reports, by its Status:
  Outdated     replaced with this ModuleForge's template, as it's unchanged from an earlier one
  Missing      added
  Customised   kept as it is, as it's yours.
With -WriteNew, this ModuleForge's template is written beside
               it as a .new file, such as buildandrelease.yml.new, to compare and bring across what you
               need.
Then delete the .new file
  Moved        a script that's now in another folder under scripts/, moved there and brought up to date.
One
               with your changes is moved as it is
  Leftover     a file from an earlier ModuleForge.
A script nothing calls any more is deleted if it's unchanged.
               Anything else is left alone, with a warning saying what to do.
That includes a script that one of
               your changed workflows, or a script of your own, still uses at its old path, so it keeps working
  Merge        a .new file -WriteNew wrote, left alone until you've brought across what you need and deleted it
  Current and NotEnabled files are left alone.
Add-MFProjectWorkflow turns on an optional workflow.

In CONVENTIONS.md, only the block of project facts between ModuleForge's markers is updated, so it matches the
project's settings again.
The rest of the file is yours, and isn't touched.

BuildDependencies.psd1 is never changed, the ModuleForge pin's lower bound included, so CI keeps building with
the version the pin allows.
Move the pin yourself, in a pull request of its own, to build with a newer one.

So an update needs a review only where you've changed a file.
A project that kept the detailed pull request
template gets the detailed one's update.

-WhatIf shows what it would do.
Returns what it changed.

## EXAMPLES

### EXAMPLE 1

Update-MFProjectTemplate -WhatIf

#### DESCRIPTION
What an update would change, without changing anything.

#### OUTPUT
What if: Performing the operation "Update to ModuleForge's template" on target ".github/workflows/pesterTest.yml".
What if: Performing the operation "Add ModuleForge's template" on target "scripts/Get-MFTestDependency.ps1".

### EXAMPLE 2

Update-MFProjectTemplate

#### DESCRIPTION
Updates the project in the current folder, keeping the workflow that has your changes as it is.

#### OUTPUT
Path                                    Action  Was
----                                    ------  ---
.github/workflows/buildandrelease.yml   Kept    Customised
.github/workflows/pesterTest.yml        Updated Outdated (1.5.2)
scripts/Get-MFTestDependency.ps1        Added   Missing

### EXAMPLE 3

Update-MFProjectTemplate -WriteNew

#### DESCRIPTION
Also writes ModuleForge's template beside each file that has your changes, to compare with yours.
Bring
across what you need, then delete the .new files.

#### OUTPUT
Path                                    Action         Was
----                                    ------         ---
.github/workflows/buildandrelease.yml   WroteNewBeside Customised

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

Write ModuleForge's template beside each file that has your changes, as a .new file, to compare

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


