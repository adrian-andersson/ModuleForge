---
layout: default
title: Remove-MFProjectRules
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Remove-MFProjectRules

## SYNOPSIS

Removes Project Rules sets from a ModuleForge project, the way back from Add-MFProjectRules.

## SYNTAX

### All parameter sets

```
Remove-MFProjectRules [-RuleSet] <string[]> [[-ModulePath] <string>] [[-ConfigFile] <string>]
 [-Force] [-WhatIf] [-Confirm] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Removes each named rule set from the project's PSScriptAnalyzer folder: its folder under rules or testRules,
or its settings file, such as clm.psd1.
Use -WhatIf to see what it would remove first.

It only removes what ModuleForge put there, as it was put there.
A set is left alone, with a warning saying
why, when:
  - ModuleForge doesn't ship it, so it was written for this project
  - its files have been changed since ModuleForge added them, as the template history tells, or its folder
    holds files ModuleForge didn't put there, so the changes would be lost
  - projectRulesMustPass names it, as the Project Rules check would then fail with it not run
-Force removes it anyway, and takes it out of projectRulesMustPass too.

Each of ModuleForge's sets it removes is recorded in the project's settings, as removedProjectRules, so it
stays out: Add-MFProjectRules with no -RuleSet leaves it out, with a warning naming it.
One of ModuleForge's
sets that isn't there is recorded too, so a set deleted by hand, or never added, stays out the same way.
Add-MFProjectRules -RuleSet adds a set back by name, and takes it off the record.
Get-MFProject shows the
record, as RemovedProjectRules.

Removing the last set leaves the Project Rules workflow in place, with nothing to run, and says so.
CONVENTIONS.md lists the rule sets, so its block of facts is brought up to date.
In a pull request, the
exceptions report lists each set removed.

## EXAMPLES

### EXAMPLE 1

Remove-MFProjectRules -RuleSet Modernize, DynamicCode

#### DESCRIPTION
Removes the Modernize and DynamicCode rule sets, if ModuleForge's copies are there unchanged.

#### OUTPUT
RuleSet     Removed Reason
-------     ------- ------
Modernize      True
DynamicCode    True

### EXAMPLE 2

Remove-MFProjectRules -RuleSet CLM -WhatIf

#### DESCRIPTION
Shows what removing the CLM settings would remove, without removing anything.

### EXAMPLE 3

Remove-MFProjectRules -RuleSet SecretsScan -Force

#### DESCRIPTION
Removes SecretsScan even though projectRulesMustPass names it, and takes it out of that setting.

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

### -Force

Remove a set ModuleForge doesn't ship, or whose files have changed, and take it out of projectRulesMustPass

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

Which rule sets to remove, by name, such as Modernize or CLM
The rule sets the project has, from its PSScriptAnalyzer folder.
The word typed so far and the parameters bound
are the third and fifth arguments PowerShell passes, read from $args, as the others aren't needed

```yaml
Type: System.String[]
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

### System.Management.Automation.PSObject

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


