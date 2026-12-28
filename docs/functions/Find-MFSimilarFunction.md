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

Find the functions in the module that do something like the one named or described, so a new one doesn't repeat what's there.

## SYNTAX

### Name (Default)

```
Find-MFSimilarFunction [-Name] <string[]> [-Threshold <int>] [-CoveredThreshold <int>]
 [-First <int>] [-ModulePath <string>] [-AsJson] [-ConfigFile <string>] [<CommonParameters>]
```

### Text

```
Find-MFSimilarFunction -Text <string[]> [-First <int>] [-ModulePath <string>] [-AsJson]
 [-ConfigFile <string>] [<CommonParameters>]
```

### All

```
Find-MFSimilarFunction -All [-CoveredThreshold <int>] [-First <int>] [-ModulePath <string>]
 [-AsJson] [-ConfigFile <string>] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Use -Text before writing a function, to see whether the module already has one.
Use -Name once it's written,
before committing it, to see whether it repeats another.

-Text takes what the function should do, in plain words, and returns those whose names and help match it best,
the best first.
Words that few functions have count for more.
It matches words, not meaning, so a function that
describes the job another way is missed, and finding nothing doesn't mean there's nothing there.
Search with two
or three wordings, which -Text takes together, and read what each finds.
Matched has the words each function
was found by: one that only has a common word, such as file, is rarely what you're after.

-Name compares a function with every other in the project's source: the commands each calls, their parameters, the
members and types they use, the words in their strings, and their names and help.
What few functions have counts
for more than what most have.
Variable names don't count.
That's Similarity.

It also compares the structure of their code, whatever its variables and values.
Alike is how much of the code in
either is in both, which is high for a near copy.
Covered is how much of the smaller one is in the larger, which
is high for a function that a bigger one could replace.
Both are empty when either function is too small to tell.
Code in a param or begin block isn't compared.

Returned are functions at or over -Threshold for Similarity, or -CoveredThreshold for Covered, the highest first.
A function that calls the one named, or is called by it, is left out, as the two already
share that code.

-All compares the structure of every function with every other, and returns each pair at or over -CoveredThreshold
once, for looking over a whole module.

It's a place to look, not a verdict.
Two functions can score well for working on the same thing in different
ways, such as an Export- and its Import-, small ones can be Covered by chance, and a rewrite that shares neither
commands nor words scores low.
Read
the function it names, then either call it, move what they share into a private function, give one of them an
extra parameter to do both, or keep both.
For code that's copied, rather than alike, see the Similar check of
Get-MFProject -Audit.

Both give each function's parameters, and how many of the module's functions call it, so you can tell whether to
call it without opening its file.
CalledBy counts only calls that name the function, so 0 doesn't mean it's unused.

Reads the source without running it, so it works before a build, and on files git doesn't have yet.
Files the
build leaves out aren't compared.

## EXAMPLES

### EXAMPLE 1

Find-MFSimilarFunction -Text 'turn a title into a safe file name'

#### DESCRIPTION
Lists the functions whose names and help match the description best.

#### OUTPUT
Function             Source  CalledBy Summary
--------             ------  -------- -------
ConvertTo-ABCSlug    Private        6 Turn a title into a name that's safe for a file
Get-ABCArticleTitle  Public         2 Read the title of an article from its file

### EXAMPLE 2

Find-MFSimilarFunction -Text 'mask credentials', 'remove passwords from text', 'redact secrets' -AsJson

#### DESCRIPTION
Searches with three wordings, and returns one JSON array with a result for each, for a script or an AI assistant
to read.
Unmatched has the words no function has, so try others for those.

### EXAMPLE 3

Find-MFSimilarFunction -Name Import-ABCWorkbook

#### DESCRIPTION
Lists the functions at least 25% like Import-ABCWorkbook, or that share half of the smaller one's code.

#### OUTPUT
Function           Source Similarity Covered
--------           ------ ---------- -------
Export-ABCWorkbook Public         75      62

### EXAMPLE 4

Find-MFSimilarFunction -Name Import-ABCWorkbook | Format-List -Property *

#### DESCRIPTION
Shows the rest too: how alike their code is, what the two share, the other function's synopsis and parameters, how many functions call it,
and its file and line.

### EXAMPLE 5

'Get-ABCThing', 'Set-ABCThing' | Find-MFSimilarFunction -Threshold 40 -AsJson

#### DESCRIPTION
Compares two functions, and returns one JSON array with a result for each, for a script or an AI assistant to
read.
Similar is empty for a function with nothing like it.

### EXAMPLE 6

Find-MFSimilarFunction -All

#### DESCRIPTION
Lists each pair of functions in the module where half or more of the smaller one's code is in the other.

#### OUTPUT
Function           Other              Alike Covered
--------           -----              ----- -------
Read-ABCTagGroup   Read-ABCOwnerGroup    57      75
Get-ABCNextWorkday Get-ABCForecast       16      81

## PARAMETERS

### -All

Compare the code of every function with every other's, and list each pair once

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: False
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: All
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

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

### -CoveredThreshold

How much of the smaller function's code has to be in the larger, as a percentage, for the two to be returned

```yaml
Type: System.Int32
DefaultValue: 50
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: All
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
- Name: Name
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

The most functions to return for each name or search, 5 by default.
With -All, the most pairs, and every one by default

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
- Name: Name
  Position: 0
  IsRequired: true
  ValueFromPipeline: true
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Text

What a function should do, in plain words, to find the ones that may do it already.
Give several wordings of the same job to search with each

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: Text
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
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
- Name: Name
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


