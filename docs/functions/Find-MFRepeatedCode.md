---
layout: default
title: Find-MFRepeatedCode
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Find-MFRepeatedCode

## SYNOPSIS

Find the blocks of code in a function that are repeated, in it or anywhere else in the module, to move out and share.

## SYNTAX

### All parameter sets

```
Find-MFRepeatedCode [-Name] <string[]> [-First <int>] [-ModulePath <string>] [-AsJson]
 [-ConfigFile <string>] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Takes one function, and lists each block in it that's somewhere else too: one statement, or several in a row, that
do the same thing whatever their variables and values.
The one that would save the most code is first.

For each, in this order:

1.
Move it into a private function, which each place calls.
Needs has the variables it reads from the code around
   it, which are the new function's parameters, with any values that differ.
Gives has those it sets that the rest
   of the function reads, which are what it returns.
2.
When it's only in this function, a loop, or a script block at the top of it, may be tidier than another function.
3.
Leave it, when the places are alike by chance and would change for different reasons.

It's a place to look, not a verdict.
Read each place before moving anything.
A block that returns, or goes on to a
loop's next item, needs its caller to do that part, and one that needs PSBoundParameters or PSCmdlet can't have
its caller's.

Small blocks aren't listed, and nor are those that name little, such as the rows of a table.
Write-Verbose and
Write-Debug messages are ignored.

Reads the source without running it, so it works before a build, and on files git doesn't have yet.
Files the
build leaves out aren't read.
To find whole functions that are alike, see Find-MFSimilarFunction.

## EXAMPLES

### EXAMPLE 1

Find-MFRepeatedCode -Name New-ABCTask

#### DESCRIPTION
Lists the blocks of New-ABCTask that are repeated.

#### OUTPUT
Line Times Also                         Code
---- ----- ----                         ----
  77     3 {New-ABCNote, New-ABCReport} $config = Get-ABCConfig
 114     2 {New-ABCNote}                if($Link){

### EXAMPLE 2

Find-MFRepeatedCode -Name New-ABCTask -First 1 | Select-Object -ExpandProperty Places

#### DESCRIPTION
Gives everywhere the first block is, with its function, file and lines.

### EXAMPLE 3

'New-ABCTask', 'New-ABCNote' | Find-MFRepeatedCode -AsJson

#### DESCRIPTION
Looks in two functions, and returns one JSON array with a result for each, for a script or an AI assistant to
read.
Repeats is empty for a function with none.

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

The most blocks to return for each function

```yaml
Type: System.Int32
DefaultValue: 10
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

The function to look in, public or private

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

### CommonParameters

This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable,
-InformationAction, -InformationVariable, -OutBuffer, -OutVariable, -PipelineVariable,
-ProgressAction, -Verbose, -WarningAction, and -WarningVariable. For more information, see
[about_CommonParameters](https://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

### System.String[]

{{ Fill in the Description }}

## OUTPUTS

### [PSCustomObject] - for each block

{{ Fill in the Description }}

### System.Management.Automation.PSObject

{{ Fill in the Description }}

### System.String

{{ Fill in the Description }}

## NOTES

Author: Adrian Andersson


## RELATED LINKS

{{ Fill in the related links here }}


