---
layout: default
title: Get-MFNextSemver
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Get-MFNextSemver

## SYNOPSIS

Increments the version of a Semantic Version (SemVer) object.

## SYNTAX

### default (Default)

```
Get-MFNextSemver -Version <string> [-Increment <string>] [-StableRelease] [<CommonParameters>]
```

### preRelease

```
Get-MFNextSemver -Version <string> [-Increment <string>] [-PreRelease] [-PreReleaseLabel <string>]
 [<CommonParameters>]
```

### Initial

```
Get-MFNextSemver [-PreReleaseLabel <string>] [-InitialPreRelease] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

The `Get-MFNextSemver` function takes a Semantic Version (SemVer) object as input and increments the version based on the 'increment' parameter.

It can handle major, minor, and patch increments.

The function also handles pre-release versions and allows the user to optionally override the pre-release label.

## EXAMPLES

### EXAMPLE 1

$Version = [SemVer]::new('1.0.0')
Get-MFNextSemver -Version $Version -Increment 'Minor' -PreRelease

#### DESCRIPTION
This example takes a SemVer object with version '1.0.0', increments the minor version, and adds a pre-release tag.
With no -PreReleaseLabel supplied it uses the default 'pre' label and a zero-padded counter, so the output will be '1.1.0-prev001'.

#### OUTPUT
'1.1.0-prev001'

### EXAMPLE 2

$Version = [SemVer]::new('2.0.0-prerelease.1')
Get-MFNextSemver -Version $Version -Increment 'Major'

#### DESCRIPTION
This example takes a SemVer object with version '2.0.0-prerelease.1', increments the major version, and removes the pre-release tag because the 'prerelease' switch is not set.
The output will be '3.0.0'.

#### OUTPUT
'3.0.0'

### EXAMPLE 3

Get-MFNextSemver -Version '1.2.3' -Increment 'Minor' -StableRelease

#### DESCRIPTION
Releases a new stable version directly, without a prerelease series first.
Without -Increment, -StableRelease only promotes a prerelease, so it throws for a version that is already stable.

#### OUTPUT
'1.3.0'

## PARAMETERS

### -Increment

What are we incrementing

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: preRelease
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
- Name: default
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -InitialPreRelease

Is this the initial prerelease

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: Initial
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -PreRelease

Is this a prerelease

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: preRelease
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -PreReleaseLabel

Optional override the prerelease label.
If not supplied will use 'pre', giving prev001, prev002 and so on

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: Initial
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
- Name: preRelease
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -StableRelease

Is this a stable release.
With -Increment, returns the incremented stable version.
Without, drops the prerelease tag from a prerelease version

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: default
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Version

The version to work from, as a semver or text: a semantic version exactly, such as 1.4.0 or v1.5.0-prev008.
Not 1.5, which [semver] would read as 1.5.0, or a .NET version such as 1.2.3.4.
Text, so what was given can be checked before PowerShell converts it

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: preRelease
  Position: Named
  IsRequired: true
  ValueFromPipeline: true
  ValueFromPipelineByPropertyName: true
  ValueFromRemainingArguments: false
- Name: default
  Position: Named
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

### [semver] or [string] - Will accept a Semver

{{ Fill in the Description }}

### System.String

{{ Fill in the Description }}

## OUTPUTS

### [semver] - Returns a Semantic Version object incremented from the input semver

{{ Fill in the Description }}

### System.Management.Automation.SemanticVersion

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


