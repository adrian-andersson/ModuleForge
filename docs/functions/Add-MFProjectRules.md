---
layout: default
title: Add-MFProjectRules
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Add-MFProjectRules

## SYNOPSIS

Adds example Project Rules to a ModuleForge project, and enables the Project Rules workflow or pipeline.

## SYNTAX

### All parameter sets

```
Add-MFProjectRules [[-RuleSet] <string[]>] [[-ModulePath] <string>] [[-ConfigFile] <string>]
 [-Force] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Project Rules run a project's own PSScriptAnalyzer rules, from a PSScriptAnalyzer folder in the project root,
as a pass with its own pull request comment.
Findings are advisory, but in the sets Update-MFProject
-ProjectRulesMustPass names, such as SecretsScan, which fail the check.
This copies ready-made rule sets
into that folder:

  - CLM             PSScriptAnalyzer settings that check for Constrained Language Mode compatibility,
                    with the PSUseConstrainedLanguageMode rule.
Needs PSScriptAnalyzer 1.25.0 or newer
  - HelpExamples    Custom rules that warn when a public function has no .EXAMPLE in its help, as the
                    docs are generated from it, and when an example uses a parameter its function
                    doesn't have
  - ArrayAddition   A custom rule that flags += on an array, which copies the whole array each time,
                    and recommends a generic list instead.
A Warning in a loop, Information elsewhere
  - NestedFunctions A custom rule that warns when a function is defined inside another function,
                    as it can't be tested or reused.
Functions in a script block, such as for a job,
                    are left alone
  - CrossPlatform   Custom rules that flag code that only works on some platforms: \ path separators,
                    Windows-only environment variables, commands, modules, registry paths and names ending
                    in .exe, Linux and macOS folders, environment variables and tools, and paths whose case
                    doesn't match the project's files.
One rule per check, so each can be suppressed.
                    Information where a check such as $IsWindows might guard it, a Warning otherwise
  - SecretsScan     Custom rules that flag secrets in the code: tokens and API keys, such as GitHub, AWS,
                    Azure, NuGet and PowerShell Gallery keys, private keys, and secrets in connection
                    strings, as Errors, and literal values given to something named like a password,
                    secret or token, as Warnings.
Findings describe a secret without showing it

It then turns on the Project Rules workflow for GitHub and the pipeline for Azure DevOps, whichever the
project uses, with Add-MFProjectWorkflow -Name ProjectRules.
A projectRules.yml.example from an earlier
ModuleForge is renamed, keeping any changes made to it.
Azure DevOps
still needs a pipeline creating for the file.
It also adds any missing project scripts, as the workflow
calls scripts/Invoke-MFProjectRules.ps1, which you can also run locally.

Existing files are skipped unless -Force is used.

## EXAMPLES

### EXAMPLE 1

Add-MFProjectRules

#### DESCRIPTION
Adds every rule set to the PSScriptAnalyzer folder, and enables Project Rules in the CI folders that exist.

#### OUTPUT
PSScriptAnalyzer/clm.psd1, PSScriptAnalyzer/rules/HelpExamples/HelpExamples.psm1,
PSScriptAnalyzer/rules/ArrayAddition/ArrayAddition.psm1,
PSScriptAnalyzer/rules/NestedFunctions/NestedFunctions.psm1,
PSScriptAnalyzer/rules/CrossPlatform/CrossPlatform.psm1,
PSScriptAnalyzer/rules/SecretsScan/SecretsScan.psm1, and an enabled projectRules.yml in
.github/workflows or .azuredevops/pipelines.

### EXAMPLE 2

Add-MFProjectRules -RuleSet CLM

#### DESCRIPTION
Adds only the Constrained Language Mode check.

### EXAMPLE 3

.\scripts\Invoke-MFProjectRules.ps1 -InstallPSScriptAnalyzer

#### DESCRIPTION
After adding rules, run them locally the same way the workflow does.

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
  Position: 2
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Force

Overwrite rule files and enabled workflows that already exist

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
DefaultValue: $(Get-Location).path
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

### -RuleSet

Which rule sets to add.
Adds all of them by default

```yaml
Type: System.String[]
DefaultValue: "@('CLM','HelpExamples','ArrayAddition','NestedFunctions','CrossPlatform','SecretsScan')"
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

### CommonParameters

This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable,
-InformationAction, -InformationVariable, -OutBuffer, -OutVariable, -PipelineVariable,
-ProgressAction, -Verbose, -WarningAction, and -WarningVariable. For more information, see
[about_CommonParameters](https://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

## OUTPUTS

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


