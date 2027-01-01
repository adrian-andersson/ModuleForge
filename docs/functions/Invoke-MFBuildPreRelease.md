---
layout: default
title: Invoke-MFBuildPreRelease
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Invoke-MFBuildPreRelease

## SYNOPSIS

Builds the project locally, as a version no release can have, and can import it to try straight away.

## SYNTAX

### All parameter sets

```
Invoke-MFBuildPreRelease [[-ModulePath] <string>] [[-Version] <string>] [[-OutputFolder] <string>]
 [[-ConfigFile] <string>] [-Import] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Builds the project with Build-MFProject, from anywhere inside it, as it finds the project root by walking up to
moduleForgeConfig.xml.

Local builds are version 0.0.0, with a zprev prerelease that counts up with each build: 0.0.0-zprev001, then
0.0.0-zprev002, read from the last build in the build folder.
So a local build is never mistaken for a release:
0.0.0 sorts below every real version, and can't clash with a version Build and Release makes.
-Version builds a
version you choose instead.

-Import removes the module from the session, if it's loaded, and imports the new build, so the session runs
what's in source/.
Anything the build puts in ScriptsToProcess, as it does with a module's validators when an
export switch is used, is loaded into the session that ran this, as a top-level Import-Module would.

PowerShell can't reload classes or enums in a session that has already loaded them, so
importing again, into a session that had the module, warns when the project has classes, enums or validators:
start a new session to use changes to them, or use Invoke-MFPreFlight, which builds in a new process.

Returns the version it built.

Before ModuleForge 1.5.0, this built the next prerelease of the project's own version, such as 1.2.0-prev004.

## EXAMPLES

### EXAMPLE 1

Invoke-MFBuildPreRelease -Import

#### DESCRIPTION
Builds the next local version, and imports it into the session.

#### OUTPUT
Major  Minor  Patch  PreReleaseLabel BuildLabel
-----  -----  -----  --------------- ----------
0      0      0      zprev003

### EXAMPLE 2

Invoke-MFBuildPreRelease -ModulePath 'C:\Projects\MyModule' -Version 0.0.0-zprev001

#### DESCRIPTION
Builds the project in C:\Projects\MyModule as 0.0.0-zprev001, starting the count again.

#### OUTPUT
Major  Minor  Patch  PreReleaseLabel BuildLabel
-----  -----  -----  --------------- ----------
0      0      0      zprev001

## PARAMETERS

### -ConfigFile

Name of the ModuleForge config file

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

### -Import

Remove the module from the session and import the new build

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
Searches upward from the current working directory if not supplied

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases:
- Path
ParameterSets:
- Name: (All)
  Position: 0
  IsRequired: false
  ValueFromPipeline: true
  ValueFromPipelineByPropertyName: true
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
  Position: 2
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Version

The version to build, as a semantic version, in place of the next 0.0.0-zprev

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

### CommonParameters

This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable,
-InformationAction, -InformationVariable, -OutBuffer, -OutVariable, -PipelineVariable,
-ProgressAction, -Verbose, -WarningAction, and -WarningVariable. For more information, see
[about_CommonParameters](https://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

### System.String

{{ Fill in the Description }}

## OUTPUTS

### System.Management.Automation.SemanticVersion

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


