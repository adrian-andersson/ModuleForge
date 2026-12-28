---
layout: default
title: Add-MFProjectWorkflow
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Add-MFProjectWorkflow

## SYNOPSIS

Turns on one of ModuleForge's optional workflows in a project, by name

## SYNTAX

### All parameter sets

```
Add-MFProjectWorkflow [-Name] <string[]> [[-Platform] <string[]>] [[-ModulePath] <string>]
 [[-ConfigFile] <string>] [-Force] [-WhatIf] [-Confirm] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Adds an optional workflow, or pipeline on Azure DevOps, for each platform the project uses:
  BuildTest                     installs the module just published, and checks it exports what the source declares
  DocsUpdate                    updates the docs site from the module's help, on GitHub
  PSGalleryRelease              publishes a release to PSGallery, on GitHub
  ProjectRules                  runs the project's own PSScriptAnalyzer rules on pull requests.
See Add-MFProjectRules
  ReleaseHandover               releases when a pull request merges, if someone with write access asked
                                for it on the pull request.
See the workflow's header.
A new project's
                                scaffold already has it, so this is for a project made before that, or one
                                that deleted it
  SimpleSigning                 signs a copy of a release with the organisation's code signing certificate, from
                                a .pfx file.
It needs that as secrets first.
See the workflow's header.
Most
                                projects don't need it
  DetailedPullRequestTemplate   the longer pull request template, with a fuller checklist, in place of the short one
  PullRequestTemplate           the short pull request template, the default, to switch back from the detailed one

A project that still has a workflow's .example file, from an earlier ModuleForge, has it renamed, keeping any
changes made to it.
A workflow that's already there is left alone, unless it's an unchanged ModuleForge template
being swapped, such as the short pull request template for the detailed one.
-Force replaces it anyway.

Any of ModuleForge's scripts the workflow calls that the project hasn't got are added with it, such as the
signing scripts for SimpleSigning, which no other workflow needs.
To put back one that's been deleted, run it again.

On Azure DevOps, create a pipeline for each new file, as Azure DevOps doesn't pick them up by itself.
Turning on DocsUpdate also pins Microsoft.PowerShell.PlatyPS, which only it needs, in BuildDependencies.psd1,
unless the file already lists it.
Get-MFProjectTemplate shows which are turned on.
CONVENTIONS.md's Project facts, which list them, are
brought up to date.

## EXAMPLES

### EXAMPLE 1

Add-MFProjectWorkflow -Name BuildTest

#### DESCRIPTION
Turns on Build Test, for GitHub, Azure DevOps or both, as the project uses.

#### OUTPUT
Path                                  Action
----                                  ------
.github/workflows/buildTest.yml       Added

### EXAMPLE 2

Add-MFProjectWorkflow -Name PSGalleryRelease,DocsUpdate -Platform GitHub

#### DESCRIPTION
Turns on publishing to PSGallery and the docs update, for GitHub.

#### OUTPUT
Path                                    Action
----                                    ------
.github/workflows/psgalleryRelease.yml  Added
.github/workflows/docsUpdate.yml        Added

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
  Position: 3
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

Replace the workflow even if it's there and changed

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
  Position: 2
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Name

The workflows to turn on

```yaml
Type: System.String[]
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

### -Platform

The platforms to add them for.
By default, each platform the project already has ModuleForge's workflows for

```yaml
Type: System.String[]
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

### System.Management.Automation.PSObject

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


