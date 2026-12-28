---
layout: default
title: New-MFReleaseIdentity
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# New-MFReleaseIdentity

## SYNOPSIS

Writes release.json: the exact identity of a release, for the workflows that run after it.

## SYNTAX

### All parameter sets

```
New-MFReleaseIdentity [-Path] <string> [-ModuleName] <string> [-Version] <string> [-Commit] <string>
 [-PackageName] <string> [-PackageSHA256] <string> [-Psd1SHA256] <string> [-Psm1SHA256] <string>
 [[-ChangeLogSHA256] <string>] [-Repository] <string> [-RunId] <string> [-RunAttempt] <string>
 [[-PackagePath] <string>] [[-SbomPath] <string>] [[-SigningThumbprint] <string>]
 [[-SignedFrom] <string>] [[-SignedFromRunId] <string>] [[-UnsignedPackageSHA256] <string>]
 [-Signed] [-WhatIf] [-Confirm] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Build and Release's build job runs this as it hands over the package, and puts the file beside it.
The
release job checks it against what the build job reported, and once the release exists, uploads it as the
release-identity artifact of its run.
The workflows that run after a release, such as Build Test, Docs
Update and the PSGallery release, read it from the run that started them, with Test-MFReleaseIdentity.ps1,
rather than picking the newest release from the list, which can be another release when two runs are close
together.

It holds the release's tag and version, the commit built, the package's name and SHA256, the SHA256 of the
module's .psd1 and .psm1 inside the package and of the change log, whether the release is signed, and the
repository, run and attempt that made it.
Azure DevOps hands over no change log, so its ChangeLogSHA256 is
empty.
Any user name or password in the repository's address is left out.
Nothing in it is secret.

With -PackagePath, it reads the package itself, and ties release.json to it: the package, .psd1 and .psm1 have
to have the SHA256 given for each, and it records the SHA256 of every file in the module, resource/ included,
in Files.
ContentSHA256 is one hash over all of them, worked out as Get-MFDependencyRecord.ps1 does for a
dependency, so it's also what another project's build records for this module.
The files a .nupkg has of its
own, such as its .nuspec, are left out, as they aren't the module's.

With -SbomPath, it names the release's SBOM, from New-MFReleaseSbom.ps1, with its SHA256.

Simple Signing writes one for the signed copy it makes, whose tag ends +signed, such as v1.2.1+signed.
Signature then
holds the signing certificate's thumbprint, and what it's a copy of: the release's tag, the run that made it, and
the SHA256 of its package.
RunId is Simple Signing's own run, and Commit is the one that was built.

Each value is checked before anything is written, so a malformed value fails the release job rather than
a later workflow.
Simple Signing runs the same code as a script, scripts/signing/New-MFReleaseIdentity.ps1, so
nothing has to be installed beside the signing key.

## EXAMPLES

### EXAMPLE 1

New-MFReleaseIdentity -Path $env:RUNNER_TEMP/release-identity/release.json -ModuleName MyModule -Version 1.2.0-prev003 -Commit $env:COMMIT -PackageName MyModule.1.2.0-prev003.nupkg -PackageSHA256 $env:PACKAGE_SHA256 -Psd1SHA256 $env:PSD1_SHA256 -Psm1SHA256 $env:PSM1_SHA256 -ChangeLogSHA256 $env:CHANGELOG_SHA256 -Repository https://github.com/owner/MyModule -RunId $env:GITHUB_RUN_ID -RunAttempt $env:GITHUB_RUN_ATTEMPT

Writes the identity of release v1.2.0-prev003, and returns it.

## PARAMETERS

### -ChangeLogSHA256

SHA256 of the change log released with it, when there is one

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 8
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Commit

The commit built and tagged, as a full 40-character SHA

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 3
  IsRequired: true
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

### -ModuleName

The module's name, as moduleForgeConfig.xml has it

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

### -PackageName

The package's file name

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 4
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -PackagePath

The package itself, to check against the hashes given, and to record every file in it

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 12
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -PackageSHA256

SHA256 of the package

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 5
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Path

Where to write release.json.
Its folder is made if it's missing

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

### -Psd1SHA256

SHA256 of the module's .psd1 inside the package

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 6
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Psm1SHA256

SHA256 of the module's .psm1 inside the package

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 7
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Repository

The repository's address, such as https://github.com/owner/MyModule, as the build's provenance records it

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 9
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -RunAttempt

The attempt of that run

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 11
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -RunId

The run that made the release

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 10
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -SbomPath

The release's SBOM, bom.json, to name with its hash

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 13
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Signed

The package is a signed copy.
Needs SigningThumbprint, SignedFrom, SignedFromRunId and UnsignedPackageSHA256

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

### -SignedFrom

The tag of the release it's a copy of

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 15
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -SignedFromRunId

The Build and Release run that made that release

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 16
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -SigningThumbprint

SHA256 thumbprint of the signing certificate

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 14
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -UnsignedPackageSHA256

SHA256 of that release's package

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 17
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Version

The version released, such as 1.2.0-prev003, with or without the tag's leading v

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

### [PSCustomObject] - the identity written

{{ Fill in the Description }}

### System.Management.Automation.PSObject

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


