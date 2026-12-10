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
Update-MFProjectTemplate [[-ModulePath] <string>] [[-ConfigFile] <string>] [-WhatIf] [-Confirm]
 [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Updates each file Get-MFProjectTemplate reports, by its Status:
  Outdated     replaced with this ModuleForge's template, as it's unchanged from an earlier one
  Missing      added
  Customised   left as it is, with this ModuleForge's template written beside it as a .new file, such as
               buildandrelease.yml.new, to compare and bring across what you need.
Then delete the .new file
  Leftover     a .example file from an earlier ModuleForge, left alone with a warning saying whether to
               delete it, or turn its workflow on with Add-MFProjectWorkflow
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
What if: Performing the operation "Write ModuleForge's template beside it, as a .new file" on target ".github/workflows/buildandrelease.yml".

### EXAMPLE 2

Update-MFProjectTemplate

#### DESCRIPTION
Updates the project in the current folder.

#### OUTPUT
WARNING: .github/workflows/buildandrelease.yml has your changes, so ModuleForge's template is beside it as buildandrelease.yml.new.

Path                                    Action
----                                    ------
.github/workflows/buildandrelease.yml   WroteNew
.github/workflows/pesterTest.yml        Updated
scripts/Get-MFTestDependency.ps1        Added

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


