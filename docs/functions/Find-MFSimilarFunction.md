---
layout: default
title: Find-MFSimilarFunction
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Find-MFSimilarFunction

## SYNOPSIS

Find the functions in the module that do something like the one named, so a new one doesn't repeat what's there.

## SYNTAX

### All parameter sets

```
Find-MFSimilarFunction [-Name] <string[]> [-Threshold <int>] [-First <int>] [-ModulePath <string>]
 [-AsJson] [-ConfigFile <string>] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Compares a function with every other in the project's source: the commands each calls, their parameters, the
members and types they use, the words in their strings, and their names and help.
What few functions have counts
for more than what most have.
Variable names don't count.
Run it once a new function is written, before
committing it.

Only functions at or over -Threshold are returned, the most alike first.
A function that calls the one named, or
is called by it, is left out, as the two already share that code.

It's a place to look, not a verdict.
Two functions can score well for working on the same thing in different
ways, such as an Export- and its Import-, and a rewrite that shares neither commands nor words scores low.
Read
the function it names, then either call it, move what they share into a private function, give one of them an
extra parameter to do both, or keep both.
For code that's copied, rather than alike, see the Similar check of
Get-MFProject -Audit.

Reads the source without running it, so it works before a build, and on files git doesn't have yet.
Files the
build leaves out aren't compared.

## EXAMPLES

### EXAMPLE 1

Find-MFSimilarFunction -Name Import-ABCWorkbook

#### DESCRIPTION
Lists the functions at least 25% like Import-ABCWorkbook.

#### OUTPUT
Verb   Function           Source Similarity
----   --------           ------ ----------
Export Export-ABCWorkbook Public         75

### EXAMPLE 2

Find-MFSimilarFunction -Name Import-ABCWorkbook | Format-List -Property *

#### DESCRIPTION
Shows the rest too: what the two share, the other function's synopsis, and its file.

### EXAMPLE 3

'Get-ABCThing', 'Set-ABCThing' | Find-MFSimilarFunction -Threshold 40 -AsJson

#### DESCRIPTION
Compares two functions, and returns one JSON array with a result for each, for a script or an AI assistant to
read.
Similar is empty for a function with nothing like it.

## PARAMETERS

### -AsJson

Return one JSON array, for a script or an AI assistant to read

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

### -ConfigFile

Name of the ModuleForge config file

```yaml
Type: System.String
DefaultValue: moduleForgeConfig.xml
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

### -First

The most functions to return for each one named

```yaml
Type: System.Int32
DefaultValue: 5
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

Where to look for the project.
The current folder by default

```yaml
Type: System.String
DefaultValue: $(Get-Location).Path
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

### -Name

The function to compare with the rest of the module's, public or private

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 0
  IsRequired: true
  ValueFromPipeline: true
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Threshold

How alike a function has to be to be returned, as a percentage.
Lower finds more, and more that isn't worth reading

```yaml
Type: System.Int32
DefaultValue: 25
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

### CommonParameters

This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable,
-InformationAction, -InformationVariable, -OutBuffer, -OutVariable, -PipelineVariable,
-ProgressAction, -Verbose, -WarningAction, and -WarningVariable. For more information, see
[about_CommonParameters](https://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

### System.String[]

{{ Fill in the Description }}

## OUTPUTS

### [PSCustomObject] - for each function found

{{ Fill in the Description }}

### System.Management.Automation.PSObject

{{ Fill in the Description }}

### System.String

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


