---
layout: default
title: Invoke-MFPreFlight
parent: Functions
document type: cmdlet
external help file: ModuleForge-Help.xml
HelpUri: ''
Module Name: ModuleForge
PlatyPS schema version: 2024-05-01
---

# Invoke-MFPreFlight

## SYNOPSIS

Runs the checks a pull request and a release will, locally, before you open the pull request.

## SYNTAX

### All parameter sets

```
Invoke-MFPreFlight [[-ModulePath] <string>] [[-Skip] <string[]>] [[-ReleaseNotes] <string>]
 [[-TestScope] <string>] [[-Since] <string>] [[-ConfigFile] <string>] [-SkipCodeCoverage] [-Force]
 [-FailOnError] [-AsJson] [-Snapshot] [-RemoveSnapshots] [<CommonParameters>]
```

## ALIASES

This cmdlet has the following aliases,
  {{Insert list of aliases}}

## DESCRIPTION

Runs each check the project's pipelines run, from anywhere inside the project, and reports them together:
  Git            only in a project with no git history to read, as a new one often is: a Warning that says
                 whether git, the repository or a first commit is missing, and what to do.
Without a
                 repository, Commits, Exceptions, NextRelease and ReleaseNotes are Skipped, and the other
                 checks still run
  ModuleForge    the ModuleForge doing the build, against the version BuildDependencies.psd1 pins for CI.
                 A Warning when CI would build with a different one, such as a prerelease the pin doesn't
                 allow, as PSResourceGet reads it: a range needs prerelease = 'true' to install prereleases.
                 Also against the newest on the PowerShell Gallery: a Warning when it's behind, with the
                 Update-PSResource command to catch up.
Ahead, as a build from source is, is fine.
An
                 unreachable gallery is noted in the Summary, and gives up after 10 seconds
  Templates      whether the workflows, scripts and Project Rules files are current, as Get-MFProjectTemplate
                 reports.
A Warning when any are outdated or missing, or when a workflow, changed ones
                 included, calls a script that isn't there.
The Detail names the script and what calls it
  Commits        the branch's commits, since it left the default branch, or since the last release on the
                 default branch.
A Warning for a subject with no prefix, or one the project doesn't know, as
                 it's left out of the release notes.
A subject over 120 characters is noted in the Detail, as
                 it reads poorly as a line in the notes, without changing the status
  Tests          the project's own scripts/Invoke-MFPester.ps1, with code coverage, as the Pester pipeline runs it.
                 The Detail gives each failed test's file and line, its name, and its error, with the Expected
                 and But was lines under it, then each test file that failed outside a test.
                 Skipped in a project with no tests yet.
A file at 0% that's still as New-MFFunction made
                 it is named as not written yet, as that's why nothing in it ran.
                 The Summary gives coverage against the coverageTarget setting, the average for each file,
                 how many are below fileCoverageTarget, and the three least covered.
The Detail lists the
                 files below it, and those with nothing to measure.
Failing tests, and coverage below a
                 target, are Failed where the project's settings say they fail the Pester check, and a
                 Warning where they don't, so the step predicts the pull request's result.
                 -TestScope Changed runs only the tests for the files changed since the branch left the
                 default branch, without coverage: a quicker check while you work, but the full run is the one
                 that counts, as a test that only uses a changed function through another isn't found.
                 -TestScope Affected finds those too: the tests for every source file that uses a changed one,
                 directly or through others, from Get-MFDependencyTree's reading of the source.
It runs every
                 test, with coverage, and checks every file against the Project Rules, when a file any test
                 could depend on has changed: scripts/, PSScriptAnalyzer/, the settings, or what the tests
                 share under tests/.
The Tests summary then says which
                 -SkipCodeCoverage runs every test without measuring coverage, which is quicker, most of all
                 with the project's pesterParallel setting on, which shares the test files between several
                 processes when there's no coverage to measure
  Lint           PSScriptAnalyzer, with the settings of the lint pipeline.
The Detail gives the commonest
                 rules, then each finding's file and line, up to 50, and when there are more, the file that
                 holds them all.
Findings are advisory, as there, unless the project's lintMustPass setting
                 is on, when they're Failed
  ProjectRules   the project's own scripts/Invoke-MFProjectRules.ps1.
The Detail gives each rule set, with
                 the file and line of its first 20 findings, and when a set has more, the file that holds
                 every finding, so they can be read without running the rules again.
Findings are
                 advisory, as there, except in the sets the project's projectRulesMustPass setting names,
                 such as SecretsScan: one of those that isn't clean, or didn't run, is Failed, as the
                 pipeline's check is.
                 -TestScope Changed or Affected checks only the files changed, source or tests, as each rule looks at
                 one file at a time.
The Project Rules pipeline still checks every file
  Exceptions     the project's own scripts/Get-MFRuleException.ps1: the exceptions the work makes to the
                 checks since the branch left the default branch, or on it, since the last release, uncommitted
                 work included.
New or changed suppressions with their Justification, tests newly skipped, and
                 checks loosened, such as a coverage target lowered or a rule set removed.
Also a feed in
                 BuildRepositories.psd1 given a token or a new address, and edits to ModuleForge's own workflows
                 and scripts, but not what an update changed in them.
The Detail lists each.
Findings, never
                 Failed, as each is a decision for a person to check, not a fault
  Audit          the project's own scripts/Invoke-MFModuleAudit.ps1: files under source the build leaves out,
                 files with no test, private functions nothing calls, commands the code calls that nothing
                 provides, and names that clash, such as a function defined twice.
The Detail gives each check, with its first 20 findings, and when a check has
                 more, the file that holds them all.
Findings, never Failed, as each is for a person to
                 decide on.
Tests at least 5 times as long as the code they test, and code repeated across
                 functions, are hints in the summary, which never change the status.
For repeated code,
                 the Detail's Note says what to do, and Justified lists what the code says is on purpose
  Build          a local build with Invoke-MFBuildPreRelease, as 0.0.0-zprevNNN, never a version a release has.
                 It's made in a temporary folder and removed at the end, so build/ is left as it was.
Run
                 Invoke-MFBuildPreRelease for one to keep
                 Skipped in a project with nothing under source to build yet
  BuildTest      the tests in buildTest/ against that build, as Build Test runs them against a release
  NextRelease    the Release choice to make in Build and Release, from the changes since the last stable
                 release: New Prerelease Series: major for a breaking change, minor for a new feature, or
                 Next Prerelease, when the series is already at that level, or the changes need neither.
                 A Warning when the remote has a newer version tag than this copy of the repository, as the
                 choice is worked out from the tags here.
git fetch --tags brings them.
An unreachable
                 remote isn't mentioned, and gives up after 10 seconds
  ReleaseNotes   the next release's notes, with the title Build and Release gives them

Each check except ReleaseNotes runs in a new PowerShell process, so tests, classes and earlier imports can't
change the result, and your session is left as it was.
-Skip leaves checks out.
While a check runs, the
progress bar shows what it's on and how long it's taken, such as the test files Pester has finished.

A run in which no check failed is remembered, in the repository's .git folder.
The next run doesn't repeat the Tests,
Lint, ProjectRules, Audit, Build and BuildTest checks when no file has changed since, committed or not: it gives
their results again, and says when they're from.
The other checks read the history, the remote or the gallery, so
they always run.
-Force runs everything, such as after updating a module the tests use.
A run with -SkipCodeCoverage
isn't used for one that measures coverage, which runs the tests again.
-TestScope Affected -Since LastPass tests only what has changed since that run, and what uses it.
-Since also takes a
commit, branch or tag.

Without -Snapshot, the checks read the project as they go, so it mustn't be edited, stashed or switched to
another branch until they end.
-Snapshot checks a copy instead: a git worktree at the project's commit, with
the work not yet committed copied in, under <temp>/ModuleForge/snapshots/.
The project can then be changed while
the checks run.
It isn't quicker, it only removes the wait.
A Snapshot result comes first, saying what was
checked: the commit, the branch, and the files copied and removed.
Paths in the results are the project's, not
the copy's.
The copy is removed when the checks end, the build with it.
When git can't make one, the Snapshot
result Fails and nothing is checked: -Snapshot never checks the project itself instead.
A run that's killed can't remove its copy.
The next run with -Snapshot removes it, and -RemoveSnapshots does so
without running any checks.

Returns one result for each check, as it finishes: its Status (Passed, Failed, Findings, Warning or Skipped), its
Duration, a Summary, and the Detail, such as the tests that failed, the commits to look at, or the release notes.
Suggestion is what to run or change next, such as Update-MFProjectTemplate for outdated templates, and is empty
where that's a judgement, as for most findings.
-FailOnError then stops with an error when any check Failed, for a git hook or a script to act on.
-AsJson returns every result together as one JSON array, with the Detail in full, for a script or an AI
assistant, before -FailOnError stops.

## EXAMPLES

### EXAMPLE 1

Invoke-MFPreFlight

#### DESCRIPTION
Every check, for the project in the current folder.

#### OUTPUT
Step         Status   Duration Summary
----         ------   -------- -------
ModuleForge  Passed   00:00:00 1.5.0, in BuildDependencies.psd1's [1.5.0, 2.0.0) pin for CI.
PSGallery has nothing newer
Templates    Passed   00:00:01 14 current, 1 changed by you
Commits      Warning  00:00:00 1 of 3 commits since it left main would be left out of the release notes, with no prefix this project knows
Tests        Passed   00:00:41 37 passed, 0 failed, coverage 97% against 75%.
Files average 96%, 0 below 75%, least covered source/private/Get-Thing.ps1 88%, source/public/Set-Thing.ps1 92%, source/public/Get-Other.ps1 95%
Lint         Findings 00:00:06 0 errors, 3 warnings, 1 information, in 12 files
ProjectRules Passed   00:00:07 ArrayAddition Clean, HelpExamples Clean
Exceptions   Passed   00:00:01 No new suppressions, skipped tests or loosened checks since it left main
Audit        Findings 00:00:01 1 file with no test
Build        Passed   00:00:04 0.0.0-zprev004
BuildTest    Passed   00:00:03 27 passed, 0 failed, against 0.0.0-zprev004
NextRelease  Passed   00:00:01 Next Prerelease, carrying on v1.2.0-prev003, then Promote to Stable once it's tested and nothing else is coming for the series.
2 new features since v1.1.0
ReleaseNotes Passed   00:00:00 Prerelease Change Log since v1.2.0-prev003: 4 entries

### EXAMPLE 2

Invoke-MFPreFlight -TestScope Changed -Skip Build,BuildTest

#### DESCRIPTION
A quicker check while you work: only the tests for what the branch has changed, and no build.

#### OUTPUT
Step         Status   Duration Summary
----         ------   -------- -------
...
Tests        Passed   00:00:05 12 passed, 0 failed, from 2 test files for the 3 files changed since it left main.
Only these, so no coverage
...

### EXAMPLE 3

Invoke-MFPreFlight -TestScope Affected -Skip Build,BuildTest

#### DESCRIPTION
As quick, but also the tests for everything that uses what's changed, such as Get-Report's when Get-Thing, which
it calls, has changed.
Most of the full run's confidence, in a fraction of its time.

#### OUTPUT
Step         Status   Duration Summary
----         ------   -------- -------
...
Tests        Passed   00:00:09 31 passed, 0 failed, from 5 test files for the 3 files changed since it left main, and 4 files that use them.
Only these, so no coverage
...

### EXAMPLE 4

Invoke-MFPreFlight -TestScope Affected -Skip Build,BuildTest -AsJson

#### DESCRIPTION
The quick check, as JSON, for an AI assistant: each check's Status, Summary and full Detail, such as the
names of the tests that failed, without a table cutting anything off.

#### OUTPUT
[
  {
    "Step": "Tests",
    "Status": "Failed",
    "Duration": "00:00:09",
    "Summary": "30 passed, 1 failed, from 5 test files for the 3 files changed since it left main...",
    "Detail": [ "source/public/Get-Report.Tests.ps1:12 Get-Report.Should total each line: Expected 3, but got 2." ]
  },
  ...
]

### EXAMPLE 5

Invoke-MFPreFlight -TestScope Affected -Since LastPass

#### DESCRIPTION
After a small fix to work that has already passed: the tests for what has changed since that run, and what uses it.

#### OUTPUT
Step         Status   Duration Summary
----         ------   -------- -------
...
Tests        Passed   00:00:04 6 passed, 0 failed, from 1 test files for the 1 files changed since the last pass, at 2026-12-25 14:02.
Only these, so no coverage
...

### EXAMPLE 6

Invoke-MFPreFlight -SkipCodeCoverage

#### DESCRIPTION
Every check and every test, without measuring coverage, for a quicker answer while working.
Leave
-SkipCodeCoverage out before a pull request.

#### OUTPUT
Step         Status   Duration Summary
----         ------   -------- -------
...
Tests        Passed   00:01:49 3962 passed, 0 failed.
Coverage wasn't measured, so run it without -SkipCodeCoverage before a pull request
...

### EXAMPLE 7

Invoke-MFPreFlight -Snapshot -AsJson

#### DESCRIPTION
Every check, against a copy of the project as it stands now, so it can be edited while the checks run, such as
by an AI assistant that started them in the background.

#### OUTPUT
[
  {
    "Step": "Snapshot",
    "Status": "Passed",
    "Duration": "00:00:01",
    "Summary": "Checking a snapshot of 8f4a4c4 on feat/thing, with 2 uncommitted files copied and 0 removed.
The project can be changed while the checks run",
    "Detail": [ "Copied: source/functions/Get-Thing.ps1", "Copied: source/functions/Get-Thing.Tests.ps1" ]
  },
  ...
]

### EXAMPLE 8

Invoke-MFPreFlight -RemoveSnapshots

#### DESCRIPTION
Removes the snapshots of runs that ended without removing them, such as one that was killed, and runs no checks.

#### OUTPUT
Step     Status Duration Summary
----     ------ -------- -------
Snapshot Passed 00:00:01 Removed 1 snapshot left by a run that ended, and left 0 whose run is still going

### EXAMPLE 9

(Invoke-MFPreFlight -Skip Tests,Lint -ReleaseNotes Stable | Where-Object Step -eq 'ReleaseNotes').Detail

#### DESCRIPTION
The notes a Promote to Stable would give now, after checking the build.

#### OUTPUT
# Complete Series Change Log
_Everything since v1.1.0, the last stable release._

## New Features
...

## PARAMETERS

### -AsJson

Return every result together as one JSON array, with the Detail in full, for a script or an AI assistant to read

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
  Position: 5
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -FailOnError

Stop with an error, after reporting every check, when any check Failed, for a git hook or a script to act on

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

### -Force

Run every check, though the last pass was of the same files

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
Searches upward from the current working directory if not supplied

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases:
- Path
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

### -ReleaseNotes

The release notes to preview: a prerelease's, since the last release, or a stable release's, since the last stable one

```yaml
Type: System.String
DefaultValue: Prerelease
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

### -RemoveSnapshots

Remove the snapshots of runs that ended without removing them, and run no checks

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

### -Since

What -TestScope Changed and Affected compare with, instead of where the branch began: LastPass, the last run in which
no check failed, or a commit, branch or tag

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

### -Skip

Checks to leave out

```yaml
Type: System.String[]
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

### -SkipCodeCoverage

Run every test without measuring coverage, which is quicker, for a check while you work.
-TestScope Changed and Affected
never measure it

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

### -Snapshot

Check a copy of the project, a git worktree with the uncommitted work copied in, so the project can be changed
while the checks run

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

### -TestScope

The tests to run: All, as the Pester pipeline runs them, or Changed, only those for the files changed since the
branch left the default branch, or on it, since the last release, for a quicker check while you work.
Affected adds
the tests for every file that uses a changed one.
Both also limit Project Rules to the files changed

```yaml
Type: System.String
DefaultValue: All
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


