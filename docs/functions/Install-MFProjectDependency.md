---
layout: default
title: Install-MFProjectDependency
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Install-MFProjectDependency

## SYNOPSIS

Saves the modules a project depends on, as its pipelines do, and checks each came from the repository the project names

## SYNTAX

### All parameter sets

```
Install-MFProjectDependency [[-ModulePath] <string>] [[-SavePath] <string>] [[-Name] <string[]>]
 [[-ConfigFile] <string>] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Runs the script the pipelines run, ModuleForge's own copy of scripts/Install-MFBuildDependencies.ps1, on this
machine.
It saves every module BuildDependencies.psd1 lists, apart from the build tools, at the version it
pins and from the repository it names, into a folder of the project's own.
Then it:
  - checks where each module came from.
One that came from another repository than its entry names, or a
    dependency of a module that came from another repository than that module, stops it, naming the module
  - writes the build setup file, mfBuildSetup.json, in the folder: each module's version, repository and
    hashes, and what it depends on, with the build tools and the PowerShell and OS used
  - puts the folder first on this session's PSModulePath, so tests and the build test import what the
    project pins, not whatever else is installed

It uses the repositories already registered on this machine.
Nothing is registered or unregistered, as a
pipeline's runner does under the SemiStrict and Strict policies, but the project's BuildRepositories.psd1 and
BuildDependencies.psd1 are still checked against the policy's rules, and breaking one stops it.

The build tools, ModuleForge, Pester, PSScriptAnalyzer and the others Get-MFProject's Dependencies marks, are
left as they are installed.
scripts/Install-MFBuildDependencies.ps1 -Bootstrap installs those.

Without -SavePath, the folder is the project's own under ModuleForge/dependencies in the temporary folder, and
it's emptied first, so it only ever holds what the project lists now.
A folder given with -SavePath is never
emptied: a module in it that the project doesn't list, and nothing needs, stops the check.

## EXAMPLES

### EXAMPLE 1

Install-MFProjectDependency

#### DESCRIPTION
Saves the dependencies of the project in the current folder, and puts them first on PSModulePath.

#### OUTPUT
SavePath              : C:\Users\me\AppData\Local\Temp\ModuleForge\dependencies\MyModule-3f2a1b9c
SetupFile             : C:\Users\me\AppData\Local\Temp\ModuleForge\dependencies\MyModule-3f2a1b9c\mfBuildSetup.json
Policy                : Default
Modules               : {@{Name=ImportExcel; Version=7.8.10; ...}}
Dependencies          : {@{Name=ImportExcel; Version=7.8.10; Repository=PSGallery; ...}}
BuildToolDependencies : {@{Name=Pester; Version=6.3.0; ...}}
Environment           : @{PSVersion=7.6.0; PSEdition=Core; ...}

### EXAMPLE 2

(Install-MFProjectDependency -SavePath ./dependencies).Dependencies | Select-Object Name, Version, Repository, ContentSHA256

#### DESCRIPTION
Saves into a folder of your choice, and shows what the module was built against.

#### OUTPUT
Name        Version Repository ContentSHA256
----        ------- ---------- -------------
ImportExcel 7.8.10  PSGallery  5d6b66ca...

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
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: true
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Name

Only save these modules, of the ones BuildDependencies.psd1 lists.
Every one but the build tools by default

```yaml
Type: System.String[]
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

### -SavePath

The folder to save the modules in.
The project's own folder under ModuleForge/dependencies in the temporary folder by default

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

### [PSCustomObject] - SavePath

{{ Fill in the Description }}

### System.Management.Automation.PSObject

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


