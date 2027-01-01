---
layout: default
title: Test-MFReleaseChecksum
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Test-MFReleaseChecksum

## SYNOPSIS

Checks an installed module against the SHA256 checksums in its release notes, before it's published to PSGallery.

## SYNTAX

### All parameter sets

```
Test-MFReleaseChecksum [-ModuleName] <string> [-Version] <string> [-ReleaseNotes] <string>
 [[-ModulePath] <string[]>] [-FailOnProblem] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Build and Release writes the SHA256 of the module's .psd1, .psm1 and any other script beside them, as they are
inside the package, at the end of each GitHub release's notes, under SHA256 Checksums.
The PSGallery Release
workflow installs that release from GitHub Packages, then runs this before Publish-PSResource.
A publish to
PSGallery can only be unlisted, never taken back, so it stops when the installed module isn't the one the
release recorded.

It finds the installed module by its exact version, prerelease label included, as a runner can have other
copies of it, and gives the folder to publish.
Each of these is a problem:
  - no installed copy at that version, or more than one
  - the release notes have no checksum for the .psd1, the .psm1, or the .Types.ps1 and .Main.ps1 that the .psm1
    of a module with validators loads, or two different ones for any file
  - an installed file whose SHA256 isn't the one in the release notes, or that is missing

Manifests are read as data, so nothing in them runs.

## EXAMPLES

### EXAMPLE 1

$notes = gh release view v1.2.0 --json body --jq .body
$check = Test-MFReleaseChecksum -ModuleName MyModule -Version v1.2.0 -ReleaseNotes ($notes -join "`n") -FailOnProblem
Publish-PSResource -Repository PSGallery -Path $check.ModuleBase -ApiKey $env:PSGALLERY_KEY

Publishes MyModule 1.2.0 only when the installed copy is the one release v1.2.0 recorded.

## PARAMETERS

### -FailOnProblem

Throw when there are problems, naming each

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

### -ModuleName

The module's name, as moduleForgeConfig.xml has it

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

### -ModulePath

The folders to look for the module in, each holding module folders.
Defaults to PSModulePath

```yaml
Type: System.String[]
DefaultValue: '@($env:PSModulePath -split [IO.Path]::PathSeparator | Where-Object { $_ })'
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

### -ReleaseNotes

The release's notes, as gh release view gives them

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 2
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Version

The version to check, such as 1.2.0-prev003, with or without the tag's leading v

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

### [PSCustomObject] - Passed

{{ Fill in the Description }}

### System.Management.Automation.PSObject

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


