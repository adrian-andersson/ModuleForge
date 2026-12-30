---
layout: default
title: New-MFReleaseSbom
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# New-MFReleaseSbom

## SYNOPSIS

Writes a release's SBOM, a list of what's in the module and what built it, as CycloneDX JSON.

## SYNTAX

### Release (Default)

```
New-MFReleaseSbom -PackagePath <string> -ModuleName <string> -Path <string> [-WhatIf] [-Confirm]
 [<CommonParameters>]
```

### Signed

```
New-MFReleaseSbom -PackagePath <string> -ModuleName <string> -Path <string> -SignedFrom <string>
 -UnsignedPackageSHA256 <string> [-WhatIf] [-Confirm] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

An SBOM, a software bill of materials, is a file other tools read, such as a vulnerability scanner or an
inventory.
This one is a conversion, not a scan: everything about the module comes from the package itself.
ModuleForge
records what each release was built with in the manifest, and this writes that record in the CycloneDX 1.6
format.

It holds:
  - the module: its name, version and author, the package's SHA256, and, as a property, ContentSHA256, the
    one hash over every file that release.json and the release notes give
  - what the module needs when it runs, with the scope 'required', and which module needs which
  - what only built and tested it, such as Pester and ModuleForge, with the scope 'excluded', which is CycloneDX's word for a
    component that isn't there at runtime.
A scanner can leave them out by it
  - each file under bin/, inside the module, with its SHA256.
For a .NET assembly, its name and version, and
    who its signature names, too.
Nothing records where a binary came from, so its origin is 'unknown'
  - for a signed copy, the release it's a copy of, as its ancestor in CycloneDX's pedigree, with the SHA256 of
    that release's package

A module from PSGallery has a package URL, which is how a scanner looks it up.
One from another feed has only
the feed's name, as its address can name an organisation.
The released module has none either: a NuGet package
URL without an address means nuget.org, where another package could have the same name.

The hash of a dependency is of its files as they were installed, not of a package, so it's a property,
moduleforge:contentSHA256, not one of CycloneDX's own hashes, which a tool would compare with a download.

Nothing in the package runs or is loaded: the manifest and any assembly are read as data.
Build and
Release runs this.
Simple Signing runs the same code as a script, scripts/signing/New-MFReleaseSbom.ps1, so nothing
has to be installed beside the signing key.

## EXAMPLES

### EXAMPLE 1

New-MFReleaseSbom -PackagePath $package.FullName -ModuleName MyModule -Path (Join-Path $env:RUNNER_TEMP 'handover/bom.json')

Writes bom.json for the package.

## PARAMETERS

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

The module's name, whose .psd1 is at the root of the package

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -PackagePath

The .nupkg being released: the signed one, when the release is signed

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Path

Where to write it, such as bom.json in the folder handed to the release job

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -SignedFrom

For a signed copy: the tag of the release it's a copy of

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: Signed
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -UnsignedPackageSHA256

For a signed copy: the SHA256 of that release's package

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: Signed
  Position: Named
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

### [PSCustomObject] - Path

{{ Fill in the Description }}

### System.Management.Automation.PSObject

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


