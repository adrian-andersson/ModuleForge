---
layout: default
title: Get-MFProjectTemplate
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Get-MFProjectTemplate

## SYNOPSIS

Shows whether each workflow, script and Project Rules file ModuleForge gave a project is up to date

## SYNTAX

### All parameter sets

```
Get-MFProjectTemplate [[-ModulePath] <string>] [[-ConfigFile] <string>] [-AsJson]
 [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Checks every file ModuleForge copies into a project, without changing anything: the GitHub workflows and pull
request template, the Azure DevOps pipelines and pull request template, the scripts, Build Test, and the Project
Rules a project has.
Only the platforms the project uses are checked, by whether it has any of their workflows or
pull request templates, and only the rule sets in its PSScriptAnalyzer folder.

Each file has a Status:
  Current      the same as the template this ModuleForge has
  Outdated     the same as a template an earlier ModuleForge had, named in Version, so it can be updated safely.
               Also a releaseModule.yml for another ReleaseBehaviour than the project's setting, as Note says
  Customised   the same as no ModuleForge template, so it's been changed, or came from somewhere else.
Every
               update keeps it as it is, so it can predate a setting.
When a workflow doesn't name a
               setting the project has set, and ModuleForge's template reads, Note names the setting
  Missing      not there, though the project should have it.
A script in a subfolder of scripts/ is one only a
               workflow runs, so it's listed only when it's there, or when one of the project's workflows
               calls it, once that workflow is up to date
  Moved        a script that's now in another folder, named in MovedTo.
Update-MFProjectTemplate moves it
  NotEnabled   an optional workflow the project hasn't turned on.
Add-MFProjectWorkflow turns one on
  Leftover     a file an earlier ModuleForge left, with what to do in Note.
Either a .example file, from before
               optional workflows were turned on by name: delete it if its workflow is on, or turn the workflow
               on with Add-MFProjectWorkflow, which keeps any changes made to it.
Or a script this ModuleForge
               has moved, or doesn't need.
Removable says whether Update-MFProjectTemplate deletes it, as
               it does when it's unchanged and nothing calls it
  Merge        a .new file Update-MFProjectTemplate -WriteNew wrote beside one with your changes, or
               Add-MFConventions -WriteNew beside CONVENTIONS.md.
Bring across what you need from it, then
               delete it

CONVENTIONS.md, from Add-MFConventions, is the project's own, apart from the block of project facts between
its <!-- moduleforge:start --> and <!-- moduleforge:end --> markers.
That block is Current when it matches the
project's settings, and Outdated when they've changed, such as a workflow turned on, or a prefix added.

It also warns when git doesn't ignore build/, which a local build writes.

Line endings and white space at the end of a file are ignored, as git and editors change them.
Update-MFProjectTemplate brings Outdated and Missing files up to date, and sets out the changes for Customised ones.
It moves a Moved script, and deletes a Leftover one only when it's Removable.
It leaves any other Leftover file,
and each Merge one, alone, as deleting it is the project's choice, and warns about each Leftover.
-AsJson returns them as one JSON array, with every field, for a script or an AI assistant.

## EXAMPLES

### EXAMPLE 1

Get-MFProjectTemplate

#### DESCRIPTION
Every file ModuleForge manages in the project in the current folder.

#### OUTPUT
Path                                   Status     Version
----                                   ------     -------
.github/PULL_REQUEST_TEMPLATE.md       Current
.github/workflows/buildandrelease.yml  Customised
.github/workflows/buildTest.yml        NotEnabled
.github/workflows/pesterTest.yml       Outdated   1.4.1
scripts/Invoke-MFPester.ps1            Outdated   1.4.1

### EXAMPLE 2

Get-MFProjectTemplate | Where-Object Status -ne 'Current'

#### DESCRIPTION
Only the files that need attention.

#### OUTPUT
Path                                   Status     Version
----                                   ------     -------
.github/workflows/buildandrelease.yml  Customised
.github/workflows/pesterTest.yml       Outdated   1.4.1

### EXAMPLE 3

Get-MFProjectTemplate -AsJson

#### DESCRIPTION
Every file, as JSON, with its full path and the template an update would write.

#### OUTPUT
[
  {
    "Path": ".github/workflows/pesterTest.yml",
    "Status": "Outdated",
    "Version": "1.4.1",
    ...
  },
  ...
]

## PARAMETERS

### -AsJson

Return JSON, with every field, for a script or an AI assistant to read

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


