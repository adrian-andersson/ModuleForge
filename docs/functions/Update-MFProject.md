---
layout: default
title: Update-MFProject
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Update-MFProject

## SYNOPSIS

Update the parameters of a moduleForge project

## SYNTAX

### All parameter sets

```
Update-MFProject [[-ModuleName] <string>] [[-Description] <string>] [[-MinimumPsVersion] <version>]
 [[-TestDependencies] <string>] [[-PesterCoverageRunner] <string>]
 [[-PesterAdditionalRunners] <string[]>] [[-PesterCoverageTestsMustPass] <bool>]
 [[-PesterAdditionalMustPass] <bool>] [[-CoverageTarget] <int>] [[-CoverageMustPass] <bool>]
 [[-FileCoverageTarget] <int>] [[-FileCoverageMustPass] <bool>] [[-NoFilesWithZeroCoverage] <bool>]
 [[-LintMustPass] <bool>] [[-ProjectRulesMustPass] <string[]>] [[-StartVersion] <string>]
 [[-SourceProvenance] <string>] [[-BuildTestReleaseNotes] <bool>] [[-ChangelogAttribution] <bool>]
 [[-LimitReleasesToBranches] <string[]>] [[-PublishStableToPSGallery] <bool>]
 [[-AllowPSGalleryPublishForPrivateRepo] <bool>] [[-ReleaseBehaviour] <string>]
 [[-SignPrereleases] <bool>] [[-AllowAZDTagRelease] <bool>] [[-StageBuilds] <bool>]
 [[-PesterParallel] <bool>] [[-PreferredTestFileLocation] <string>] [[-FunctionPrefix] <string>]
 [[-PreferredPublicFolder] <string>] [[-ChangeLogTypes] <hashtable>] [[-ModuleAuthors] <string[]>]
 [[-CompanyName] <string>] [[-ModuleTags] <string[]>] [[-ProjectUri] <string>] [[-IconUri] <string>]
 [[-LicenseUri] <string>] [[-RequiredModules] <Object[]>] [[-ExternalModuleDependencies] <string[]>]
 [[-DefaultCommandPrefix] <string>] [[-PrivateData] <hashtable>] [[-Clear] <string[]>]
 [[-ModulePath] <string>] [[-ConfigFile] <string>] [-WhatIf] [-Confirm] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

This command allows you to update any of the parameters that were saved with the new-mfProject function without
having to recreate the whole project file from scratch.

------------

## EXAMPLES

### EXAMPLE 1

Update-MFProject -ModuleName "UpdatedModule" -Description "An updated description for the module" -ModuleAuthors "Jane Doe" -CompanyName "UpdatedCompany" -ModuleTags "updated", "module" -ProjectUri "https://github.com/username/updated-repo" -IconUri "https://example.com/updated-icon.png" -LicenseUri "https://example.com/updated-license" -RequiredModules @("UpdatedModule1", "UpdatedModule2") -ExternalModuleDependencies @("UpdatedDependency1", "UpdatedDependency2") -PrivateData @{}

#### DESCRIPTION
This example demonstrates how to use the `Update-MFProject` function to update multiple parameters of an existing module project.

It updates the module name, description, authors, company name, tags, project URI, icon URI, license URI, required modules, external module dependencies, and private data.

#### OUTPUT
The function will update the specified parameters in the module project configuration file.

### EXAMPLE 2

Update-MFProject -ChangeLogTypes @{ ci = $true; docs = $false; security = 'Security Fixes' }

#### DESCRIPTION
Lists ci: commits in the changelog, leaves docs: out, and adds security: under its own heading, for releases
and the docs changelog.
The other defaults stay as they are.
Get-MFGitPrefixHelp shows the result.

#### OUTPUT
The function will update changeLogTypes in the module project configuration file.

### EXAMPLE 3

Update-MFProject -PublishStableToPSGallery $true

#### DESCRIPTION
A Promote to Stable then starts the PSGallery Release workflow itself, with the stable release it made, as long
as the workflow is there and the repository is public.
Add -AllowPSGalleryPublishForPrivateRepo $true to let a
private repository publish too.

#### OUTPUT
The function will update publishStableToPSGallery in the module project configuration file.

### EXAMPLE 4

Update-MFProject -LimitReleasesToBranches main, 'release/*'

#### DESCRIPTION
Build and Release then releases only from main and branches under release/, and stops at its first step on any
other branch, naming the ones allowed.
Dry runs still work from any branch.
-LimitReleasesToBranches @() lets any
branch release again.

#### OUTPUT
The function will update limitReleasesToBranches in the module project configuration file.

### EXAMPLE 5

Update-MFProject -ReleaseBehaviour SimpleSign

#### DESCRIPTION
Build and Release then signs each stable release with the organisation's code signing certificate, before it's
released.
It also puts the releaseModule.yml for that in the project, with the scripts it needs, unless that file
has the project's own changes.
The top of the file says how to give it the certificate.
-SignPrereleases $true signs
prereleases too, and -ReleaseBehaviour NoSign goes back to releasing without signing.

#### OUTPUT
The function will update releaseBehaviour in the module project configuration file.

### EXAMPLE 6

Update-MFProject -Clear RequiredModules, IconUri

#### DESCRIPTION
Empties both settings, as they are in a project that never set them, so moduleForgeConfig.xml needn't be edited
by hand.
The other settings stay as they are.

#### OUTPUT
The function will empty requiredModules and iconUri in the module project configuration file.

### EXAMPLE 7

Update-MFProject -ModuleName "UpdatedModule" -Description "An updated description for the module"

#### DESCRIPTION
This example demonstrates how to use the `Update-MFProject` function to update only the module name and description of an existing module project.

It leaves all other parameters unchanged.

#### OUTPUT
The function will update the module name and description in the module project configuration file.

## PARAMETERS

### -AllowAZDTagRelease

Azure DevOps only.
Whether the release tag on a pull request releases it when it merges.
See New-MFProject

```yaml
Type: System.Boolean
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 24
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -AllowPSGalleryPublishForPrivateRepo

Whether that can happen from a private repository too.
See New-MFProject

```yaml
Type: System.Boolean
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 21
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -BuildTestReleaseNotes

Whether the Build Test workflow writes its result into the tested version's GitHub release notes.
See New-MFProject

```yaml
Type: System.Boolean
DefaultValue: False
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

### -ChangelogAttribution

Whether the changelog ends each entry with who wrote it and the pull request or commit it came in through.
See New-MFProject

```yaml
Type: System.Boolean
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 18
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ChangeLogTypes

Changes to the changelog's commit prefixes, kept as changeLogTypes, so releases and the docs changelog follow them.
Only the changes: $true lists a known prefix such as ci, $false leaves one out, and text sets the heading, adding a
prefix that isn't known.
Replaces the project's earlier changes, and @{} goes back to the defaults.
See Get-MFGitPrefixHelp

```yaml
Type: System.Collections.Hashtable
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 30
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Clear

Settings to empty, as in a project that never set them, such as RequiredModules.
The settings that are always on, off
or a number aren't here: give those their value instead

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 41
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -CompanyName

Company Name.
If you are building this module for your organisation, this is where it goes

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 32
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ConfigFile

Module Config File

```yaml
Type: System.String
DefaultValue: moduleForgeConfig.xml
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 43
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

### -CoverageMustPass

Whether coverage below CoverageTarget fails the check.
See New-MFProject

```yaml
Type: System.Boolean
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 9
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -CoverageTarget

The total code coverage to aim for, as a percent.
See New-MFProject

```yaml
Type: System.Int32
DefaultValue: 0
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

### -DefaultCommandPrefix

If you are specifying a Default Command Prefix via your manifest, this will update that prefix

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 39
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Description

A description of your module.
Is used as the descriptor in the module repository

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

### -ExternalModuleDependencies

Modules that this module depends on but does not bundle - the consumer is expected to supply them

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 38
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -FileCoverageMustPass

Whether a file below FileCoverageTarget fails the check.
See New-MFProject

```yaml
Type: System.Boolean
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 11
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -FileCoverageTarget

The code coverage to aim for in each file, as a percent.
See New-MFProject

```yaml
Type: System.Int32
DefaultValue: 0
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 10
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -FunctionPrefix

A few letters that start each function's noun, such as ABC for Get-ABCThing, which New-MFFunction writes into each new
function's name.
The functions already there keep their names.
-Clear FunctionPrefix for none.
See New-MFProject

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 28
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -IconUri

A URL to an icon representing this module.

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 35
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -LicenseUri

URI to use for your projects license.
Will try and use the license file if a projectUri is found

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 36
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -LimitReleasesToBranches

The branches Build and Release can release from, such as main.
A name can use * and ?, such as release/*.
@() lets any branch release again.
Dry runs work from any branch.
See New-MFProject

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 19
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -LintMustPass

Whether lint findings fail the lint check.
See New-MFProject

```yaml
Type: System.Boolean
DefaultValue: False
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

### -MinimumPsVersion

Minimum PowerShell version for the built module

```yaml
Type: System.Version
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

### -ModuleAuthors

Who are the primary module authors.
Can expand later with add-mfmoduleAuthors command

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 31
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ModuleName

The name of your module

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 0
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
- path
ParameterSets:
- Name: (All)
  Position: 42
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ModuleTags

Module Tags.
Used to help discoverability and compatibility in package repositories

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 33
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -NoFilesWithZeroCoverage

Whether a file no test reaches, at 0%, fails the check.
See New-MFProject

```yaml
Type: System.Boolean
DefaultValue: False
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

### -PesterAdditionalMustPass

Whether a failing test on an additional runner fails the check.
See New-MFProject

```yaml
Type: System.Boolean
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 7
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -PesterAdditionalRunners

Other runners the tests run on, without coverage: any of Windows, macOS and Linux.
@() for none.
See New-MFProject

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 5
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -PesterCoverageRunner

The runner that measures coverage and posts the Pester comment: Linux, Windows or None.
See New-MFProject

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

### -PesterCoverageTestsMustPass

Whether a failing test on the coverage runner fails the check.
See New-MFProject

```yaml
Type: System.Boolean
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 6
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -PesterParallel

Whether test runs without coverage share the test files between several processes, one for each processor, up to 12.
See New-MFProject

```yaml
Type: System.Boolean
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 26
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -PreferredPublicFolder

The folder New-MFFunction puts exported functions in: Functions or Public.
The build reads both.
See New-MFProject

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 29
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -PreferredTestFileLocation

Where New-MFFunction puts a new function's test: SideBySide or TestsFolder.
See New-MFProject

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 27
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -PrivateData

If you have any additional Private Data you want to add to your module manifest, add it here.
Must be a hashtable - it is forwarded directly to New-ModuleManifest, which requires a hashtable

```yaml
Type: System.Collections.Hashtable
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 40
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ProjectRulesMustPass

The Project Rules sets whose findings fail the check, such as SecretsScan.
@() for none.
See New-MFProject

```yaml
Type: System.String[]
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

### -ProjectUri

Source Code Repository to use, i.e.
your repositories github/azure devops uri

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 34
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -PublishStableToPSGallery

Whether a Promote to Stable starts the PSGallery release itself, with the release it made.
See New-MFProject

```yaml
Type: System.Boolean
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 20
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ReleaseBehaviour

How Build and Release releases: NoSign, as it was built, or SimpleSign, signed with a code signing certificate first.
It puts the releaseModule.yml for it in the project too, unless that has the project's changes.
See New-MFProject

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 22
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -RequiredModules

Modules that must be imported into the global environment prior to importing this module

```yaml
Type: System.Object[]
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 37
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -SignPrereleases

Whether prereleases are signed too, where ReleaseBehaviour signs.
See New-MFProject

```yaml
Type: System.Boolean
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 23
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -SourceProvenance

How much of the CI source a build records in the module: Auto, Full, Minimal or None.
See New-MFProject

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

### -StageBuilds

Whether a build replaces the last one only once it has worked.
See New-MFProject

```yaml
Type: System.Boolean
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 25
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -StartVersion

Where the first release starts, while the project has no version tag: a major version, such as 1 for 1.0.0-prev001,
or a full version, such as 2.3.0.
See New-MFProject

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

### -TestDependencies

What the Pester workflows install before running tests: None, PesterAndScriptAnalyzer or All.
See New-MFProject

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

## NOTES

Author: Adrian Andersson

-DefaultCommandPrefix is a legacy setting, kept for the projects that use it and no longer offered by tab completion.
It adds a prefix when the module is imported, so the names in the source aren't the ones callers use.
Write the
prefix into each function's name instead, such as Get-ABCThing, which -FunctionPrefix does for new ones.


## RELATED LINKS

{{ Fill in the related links here }}


