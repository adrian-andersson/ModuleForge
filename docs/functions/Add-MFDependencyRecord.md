---
layout: default
title: Add-MFDependencyRecord
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Add-MFDependencyRecord

## SYNOPSIS

Writes what a module was built against into the manifest inside its package: its dependencies, the build tools and the environment

## SYNTAX

### All parameter sets

```
Add-MFDependencyRecord [-NugetPackagePath] <string> [-SetupFile] <string> [[-BuildPath] <string>]
 [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Install-MFProjectDependency, or scripts/Install-MFBuildDependencies.ps1 -SavePath, saves the modules
BuildDependencies.psd1 lists and writes a build setup file, mfBuildSetup.json, saying what it saved.
This
writes that into PrivateData.ModuleForge, in the manifest inside a .nupkg, beside the ModuleForge version
and hashes Build-MFProject put there:

  Dependencies           what the module needs when it runs, and everything those need
  BuildToolDependencies  what built and tested it, such as Pester, and anything else that was saved
  Environment            the PowerShell version and edition, the OS and the runner image

Each list is flat, with one entry for each module at each version: Name, Version, Author and LicenseUri where
its manifest has them, Repository, RepositoryUri for PSGallery and the Microsoft Artifact Registry only, Psd1SHA256, Psm1SHA256, ContentSHA256 over every
file in the module, DependsOn, as 'Name@Version', Direct for a module the project names itself, and
Installed.
A list with nothing in it is written as @().

It's a record of what the module was built and tested against, not a lock: installing the module still
resolves RequiredModules as PowerShell does.

Only the manifest changes, and only by gaining those three keys.
Before anything is written, the manifest
is read as data with the record in it, and must hold exactly what it held before, plus the record.
With
-BuildPath, the package is first checked against the build: every file the build made must be in the
package unchanged, the manifest included, and the package must hold nothing else but the files a .nupkg
has of its own.
A difference stops it, naming the files, and nothing is written.

The manifest's hash changes with the record, so take the hashes of a release from this command's output,
or from the package afterwards, not from the build folder.

A module built with Build-MFProject -NoBuildProvenance has no ModuleForge section, so no record is
written, with a warning.

------------

## EXAMPLES

### EXAMPLE 1

Add-MFDependencyRecord -NugetPackagePath ./repo/MyModule.1.2.0.nupkg -SetupFile $dependencies.SetupFile -BuildPath ./build/MyModule

#### DESCRIPTION
Checks the package holds what is in ./build/MyModule, then writes the record from the build setup file Install-MFProjectDependency made into the package's manifest

#### OUTPUT
Package               : C:\repo\MyModule.1.2.0.nupkg
Module                : MyModule
Recorded              : True
ComparedWithBuild     : True
Dependencies          : 3
BuildToolDependencies : 4
Psd1SHA256            : 5f0c...
Psm1SHA256            : 9a41...
PackageSHA256         : c2d7...

## PARAMETERS

### -BuildPath

The folder the module was built into, such as build/MyModule.
When given, the package is checked against it first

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

### -NugetPackagePath

The package to write the record into, such as the one Publish-PSResource made in a local repository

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

### -SetupFile

The build setup file, mfBuildSetup.json, that Install-MFProjectDependency or scripts/Install-MFBuildDependencies.ps1 -SavePath wrote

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

### CommonParameters

This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable,
-InformationAction, -InformationVariable, -OutBuffer, -OutVariable, -PipelineVariable,
-ProgressAction, -Verbose, -WarningAction, and -WarningVariable. For more information, see
[about_CommonParameters](https://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

## OUTPUTS

### [PSCustomObject] - The package

{{ Fill in the Description }}

### System.Management.Automation.PSObject

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


