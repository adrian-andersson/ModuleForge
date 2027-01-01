---
layout: default
title: Build-MFProject
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Build-MFProject

## SYNOPSIS

Grab all the files from source, compile them into a single PowerShell module file, create a new module manifest.

## SYNTAX

### All parameter sets

```
Build-MFProject [-Version] <semver> [[-ModulePath] <string>] [[-ConfigFile] <string>]
 [[-ReleaseNotes] <string>] [[-OutputFolder] <string>] [-ExportClasses] [-ExportEnums]
 [-NoExternalFiles] [-IncludeReleaseNotesInDescription] [-NoBuildProvenance] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Grab the content, functions, classes, validators etc from the .\source\ directory
For all functions found in files in the .\source\functions directory, export them in the module manifest
Add the contents of all scripts to a PSM1 file
Put validators, and everything that uses them, in files of their own that the PSM1 loads: see below
Create a new module manifest from the parameters saved with new-mfProject
Tag as a pre-release if a semverPreRelease label is found

A module with validators in source/validationClasses is built as three code files, as PowerShell can't use a
validator on a class property in the file that defines it.
{ModuleName}.psm1 loads {ModuleName}.Types.ps1, with
the enums and validators, then {ModuleName}.Main.ps1, with everything else.
The validators work in the module's
own functions and classes, and aren't loaded into the session that imports it.
Before ModuleForge 1.7, they were,
through ScriptsToProcess, which stops a module importing under Constrained Language Mode, signed or not.
-ExportEnums still builds it that way, for a module whose callers use its validators.

Classes and enums stay inside the module unless a comment directly ahead of one exports it, as a type accelerator.
It's a block comment, holding ModuleForgeTypeHelper: ExportAsTypeAccelerator=true; and is left out of the built
module.
The name then works for whoever imports the module, wherever they import it from.
It's shared by the whole
PowerShell process, so start it with the module's prefix.
When something else already has the name, importing the
module warns, and leaves it alone.

Records build provenance in the header of each code file and a ModuleForge section in the manifest PrivateData: the ModuleForge version and
SHA256 hashes, and the build date.
When the build runs in GitHub Actions or Azure Pipelines, it also
records the commit, run ID and run attempt in a Source group, so an installed module can be traced back
to the exact source and run that built it.
The repository, branch and run URL are added for a public
GitHub repository, as they'd name a private one.
The project's sourceProvenance setting changes this:
see New-MFProject.
Local builds leave these out.
-NoBuildProvenance turns all of it off.

## EXAMPLES

### EXAMPLE 1

Build-MFProject -Version '0.12.2-prerelease.1'

#### DESCRIPTION
Make a PowerShell module from the current folder, and mark it as a pre-release version

## PARAMETERS

### -ConfigFile

Path to the ModuleForge config file.
Defaults to 'moduleForgeConfig.xml' in the module root

```yaml
Type: System.String
DefaultValue: moduleForgeConfig.xml
SupportsWildcards: false
Aliases: []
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

### -ExportClasses

Use this flag to put any classes in ScriptsToProcess, for the importing session to use, and any validators with them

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

### -ExportEnums

Use this flag to put any enums in ScriptsToProcess, for the importing session to use, and any validators with them,
even when there are no enums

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

### -IncludeReleaseNotesInDescription

If set, appends the release notes to the module description in the manifest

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
DefaultValue: $(get-location).path
SupportsWildcards: false
Aliases:
- Path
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

### -NoBuildProvenance

If set, omits the ModuleForge build provenance (the psm1 header marker and the ModuleForge section in
the manifest PrivateData, including the CI source and run).
Provenance is on by default - the SHA256 hashes it records match the checksums
published on the ModuleForge release, so impacted builds can be traced if a vulnerability is found in the tooling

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

### -NoExternalFiles

Use this to keep everything in a single module file, validators and exported classes and enums included.
A module
with a validator on a class property won't import this way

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

### -OutputFolder

The folder to put the module's folder in, instead of the project's build folder.
Invoke-MFPreFlight gives a temporary one

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 4
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ReleaseNotes

Release notes to include in the module manifest and GitHub release output

```yaml
Type: System.String
DefaultValue: ''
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

### -Version

What version are we building?

```yaml
Type: System.Management.Automation.SemanticVersion
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 0
  IsRequired: true
  ValueFromPipeline: true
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

### System.Management.Automation.SemanticVersion

{{ Fill in the Description }}

## OUTPUTS

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


