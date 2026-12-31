---
layout: default
title: New-MFProject
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# New-MFProject

## SYNOPSIS

Capture some basic parameters, and create the scaffold file structure

## SYNTAX

### All parameter sets

```
New-MFProject [-ModuleName] <string> [-Description] <string> [[-MinimumPsVersion] <version>]
 [[-StartVersion] <string>] [[-TestDependencies] <string>] [[-PesterCoverageRunner] <string>]
 [[-PesterAdditionalRunners] <string[]>] [[-PesterCoverageTestsMustPass] <bool>]
 [[-PesterAdditionalMustPass] <bool>] [[-CoverageTarget] <int>] [[-CoverageMustPass] <bool>]
 [[-FileCoverageTarget] <int>] [[-FileCoverageMustPass] <bool>] [[-NoFilesWithZeroCoverage] <bool>]
 [[-LintMustPass] <bool>] [[-ProjectRulesMustPass] <string[]>] [[-SourceProvenance] <string>]
 [[-BuildTestReleaseNotes] <bool>] [[-ChangelogAttribution] <bool>]
 [[-LimitReleasesToBranches] <string[]>] [[-PublishStableToPSGallery] <bool>]
 [[-AllowPSGalleryPublishForPrivateRepo] <bool>] [[-ReleaseBehaviour] <string>]
 [[-SignPrereleases] <bool>] [[-AllowAZDTagRelease] <bool>] [[-StageBuilds] <bool>]
 [[-PesterParallel] <bool>] [[-PreferredTestFileLocation] <string>]
 [[-PreferredPublicFolder] <string>] [[-FunctionPrefix] <string>] [[-ModuleAuthors] <string[]>]
 [[-CompanyName] <string>] [[-ModuleTags] <string[]>] [[-ModulePath] <string>]
 [[-ProjectUri] <string>] [[-IconUri] <string>] [[-LicenseUri] <string>] [[-ConfigFile] <string>]
 [[-RequiredModules] <Object[]>] [[-ExternalModuleDependencies] <string[]>]
 [[-DefaultCommandPrefix] <string>] [[-PrivateData] <hashtable>] [[-Scaffold] <string[]>]
 [-ProjectRules] [-AddConventions] [-WhatIf] [-Confirm] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

The New-MFProject function streamlines the process of creating a scaffold (or basic structure) for a new PowerShell module.
Whether you're building a custom module for automation, administration, or any other purpose, this function sets up the initial directory structure, essential files, and variables and properties.
Think of it as laying the foundation for your module project.

------------

## EXAMPLES

### EXAMPLE 1

New-MFProject -ModuleName "MyModule" -Description "A module for automating tasks" -ModuleAuthors "John Doe" -CompanyName "MyCompany" -ModuleTags "automation", "tasks" -ProjectUri "https://github.com/username/repo" -IconUri "https://example.com/icon.png" -LicenseUri "https://example.com/license" -RequiredModules @("Module1", "Module2") -ExternalModuleDependencies @("Dependency1", "Dependency2") -PrivateData @{}

#### DESCRIPTION
This example demonstrates how to use the 'new-mfProject' function to create a scaffold for a new PowerShell module named "MyModule".

It includes a description, authors, company name, tags, project URI, icon URI, license URI, required modules, external module dependencies, and private data.

#### OUTPUT
The function will create the directory structure and essential files for the new module "MyModule" in the current working directory.

It will also set up the specified metadata and dependencies.

### EXAMPLE 2

New-MFProject -ModuleName "MyModule" -Description "A module for automating tasks" -Scaffold GitHub

#### DESCRIPTION
Creates the project, then adds the GitHub Actions workflows and pull request template in the same step,
as Add-MFGithubScaffold does.
Use AzureDevOps for Azure DevOps pipelines, or both.

#### OUTPUT
The project scaffold, plus a .github folder with workflows and a pull request template.

### EXAMPLE 3

New-MFProject -ModuleName "MyModule" -Description "A module for automating tasks" -Scaffold GitHub,AzureDevOps -ProjectRules -AddConventions

#### DESCRIPTION
Sets up everything in one step: the project, the GitHub and Azure DevOps scaffolds, every Project Rules rule
set but CLM with the Project Rules workflow enabled, as Add-MFProjectRules does, and CONVENTIONS.md and AGENTS.md for
contributors and AI assistants, as Add-MFConventions does.
Azure DevOps still needs a pipeline creating for
each pipeline file.

#### OUTPUT
The project scaffold, .github and .azuredevops folders, a PSScriptAnalyzer folder of Project Rules, and
CONVENTIONS.md and AGENTS.md.

## PARAMETERS

### -AddConventions

Add CONVENTIONS.md, the project's rules and facts for people and AI assistants, and an AGENTS.md pointing to it, as Add-MFConventions does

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

### -AllowAZDTagRelease

Azure DevOps only.
Whether the release tag on a pull request releases it when it merges, as a rocket reply under the
Release Handover's comment does.
Off by default: Azure DevOps doesn't record who added a tag, or when, so the
release is put down to whoever completed the pull request, who vouches for a tag someone else may have added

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

Whether PublishStableToPSGallery can publish from a private repository.
Off by default, as a version published to
PSGallery can only be unlisted, not deleted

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

Whether the Build Test workflow writes its result into the tested version's GitHub release notes, if Build Test
is enabled.
On by default.
Set to $false to keep the release notes as Build and Release wrote them

```yaml
Type: System.Boolean
DefaultValue: True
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

Whether the changelog ends each entry with who wrote it and the pull request or commit it came in through,
linked to the repository in ProjectUri.
Off by default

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
  Position: 31
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -ConfigFile

Name of the ModuleForge config file.
Defaults to 'moduleForgeConfig.xml'

```yaml
Type: System.String
DefaultValue: moduleForgeConfig.xml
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
On by default.
Off, it's a warning

```yaml
Type: System.Boolean
DefaultValue: True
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

### -CoverageTarget

The total code coverage to aim for, as a percent.
75 by default

```yaml
Type: System.Int32
DefaultValue: 75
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

### -DefaultCommandPrefix

Default command prefix applied to all exported function names in the module manifest

```yaml
Type: System.String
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
  IsRequired: true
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
  Position: 39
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
On by default.
Off, it's a warning

```yaml
Type: System.Boolean
DefaultValue: True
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

### -FileCoverageTarget

The code coverage to aim for in each file, as a percent.
75 by default.
A file with nothing to measure is left out

```yaml
Type: System.Int32
DefaultValue: 75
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

### -FunctionPrefix

A few letters that start each function's noun, such as ABC for Get-ABCThing, so the module's commands don't clash with
another's.
New-MFFunction writes it into each new function's name.
None by default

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

### -IconUri

A URL to an icon representing this module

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

URI to use for your project's license.
If not passed, and the project root has a LICENSE file and the project URI is a GitHub or Azure DevOps repository, links to that file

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
The
repository's default branch when not given, or main without one.
@() lets any branch release.
A run on another
branch stops at its first step, unless it's a dry run, which works from any branch.
Change it with Update-MFProject
-LimitReleasesToBranches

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
Off by default, so they're advisory

```yaml
Type: System.Boolean
DefaultValue: False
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

### -MinimumPsVersion

Minimum PowerShell version.
Defaults to 7.6 as this is the current LTS version

```yaml
Type: System.Version
DefaultValue: "[version]::new('7.6.0')"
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
Can be updated later with Update-MFProject

```yaml
Type: System.String[]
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
  IsRequired: true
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
  Position: 33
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
  Position: 32
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -NoFilesWithZeroCoverage

Whether a file no test reaches, at 0%, fails the check, whatever FileCoverageTarget is.
Off by default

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

### -PesterAdditionalMustPass

Whether a failing test on an additional runner fails the check.
On by default.
Off, it's a warning

```yaml
Type: System.Boolean
DefaultValue: True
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

### -PesterAdditionalRunners

Other runners the tests run on, without coverage: any of Windows, macOS and Linux.
None by default.
The coverage
runner is left out, as it already runs every test

```yaml
Type: System.String[]
DefaultValue: '@()'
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

### -PesterCoverageRunner

The runner the Pester workflow measures coverage on: Linux, Windows or None.
Linux by default.
Each runner's
results show in the pull request's Pester comment as soon as it finishes

```yaml
Type: System.String
DefaultValue: Linux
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

### -PesterCoverageTestsMustPass

Whether a failing test on the coverage runner fails the check, with a red X.
On by default.
Off, it's a warning,
and Build and Release's Pester gate passes too

```yaml
Type: System.Boolean
DefaultValue: True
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

### -PesterParallel

Whether test runs that don't measure coverage share the test files between several PowerShell processes, one for each
processor, up to 12, here and on the additional runners.
Off by default: it helps a project whose tests take minutes, and a
small one can be slower, as each process takes about a second to start.
Test files must then be able to run beside
each other, and one that can't has the comment #pester:no-parallel, or #pester:no-parallel group=<name>
for files that only clash with each other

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

The folder for exported functions: source/public, the default since 1.5, or source/functions.
The build reads both, so this decides
which one the project starts with, and where New-MFFunction puts an exported function

```yaml
Type: System.String
DefaultValue: Public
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

### -PreferredTestFileLocation

Where New-MFFunction puts a new function's test: SideBySide, beside the source file, or TestsFolder, in the
project's tests folder

```yaml
Type: System.String
DefaultValue: SideBySide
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

Additional private data to include in the module manifest PrivateData section.
Must be a hashtable - it is forwarded directly to New-ModuleManifest, which requires a hashtable

```yaml
Type: System.Collections.Hashtable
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

### -ProjectRules

Add every Project Rules rule set but CLM too, as Add-MFProjectRules does, and enable the Project Rules workflow in the CI scaffold.
For only some rule sets, or for CLM, use Add-MFProjectRules -RuleSet afterwards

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

### -ProjectRulesMustPass

The Project Rules sets whose findings fail the Project Rules check.
The rest are advisory.
When not given, SecretsScan's
do, from when the project first adds Project Rules, here or later.
@() leaves every set advisory

```yaml
Type: System.String[]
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

### -ProjectUri

Project URI.
Will try and read from Git if you are using a git repository.
Any credentials in it are removed

```yaml
Type: System.String
DefaultValue: $(try{git config remote.origin.url}catch{$null})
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

Whether a Promote to Stable starts the PSGallery Release workflow itself, with the stable release it made.
Off by
default.
Only with the workflow there, from Add-MFProjectWorkflow -Name PSGalleryRelease, and only from a public
repository, unless AllowPSGalleryPublishForPrivateRepo is set too.
A person still decides a version is stable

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

How Build and Release releases.
NoSign, the default, releases the package as it was built.
SimpleSign signs it first,
with the organisation's code signing certificate, for machines that only run signed code.
That needs the certificate
as secrets: the top of releaseModule.yml says how.
Most projects never need it.
Change it with Update-MFProject
-ReleaseBehaviour

```yaml
Type: System.String
DefaultValue: NoSign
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
  Position: 38
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Scaffold

Add the CI scaffold too.
GitHub runs Add-MFGithubScaffold, AzureDevOps runs Add-MFAzureDevOpsScaffold.
Pass both for both

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: false
Aliases: []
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

### -SignPrereleases

Whether prereleases are signed too, where ReleaseBehaviour signs.
Off by default, so only stable releases are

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

How much of the CI source a build records in the module, for builds in GitHub Actions or Azure Pipelines.
Auto records the repository, branch and run URL only when the repository is public, on GitHub; Full always
records them; Minimal records only the commit, run ID and attempt, which reveal nothing without access to the
repository; None records no CI source.
A published module can't be unpublished, so private repositories
shouldn't have their names in it by default

```yaml
Type: System.String
DefaultValue: Auto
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

Whether a build is made beside the last one, in build/.staging, and replaces it only once it has worked, so a build
that fails leaves the last good one in build/.
Off by default, so a failed build leaves nothing to use by mistake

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

Where the first release starts, used while the project has no version tag.
A major version: 1 starts at
1.0.0-prev001, and 0 at 0.0.0-prev001.
Or a full version, such as 2.3.0, for a project moved from versions it
has already published, though a new major is recommended.
Change it before the first release with
Update-MFProject -StartVersion

```yaml
Type: System.String
DefaultValue: 1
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

### -TestDependencies

What the Pester workflows install before running tests.
None relies on the modules the runner already has.
PesterAndScriptAnalyzer installs the versions pinned in BuildDependencies.psd1.
All installs everything in
BuildDependencies.psd1 except ModuleForge, which tests never need as they load from source

```yaml
Type: System.String
DefaultValue: PesterAndScriptAnalyzer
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


