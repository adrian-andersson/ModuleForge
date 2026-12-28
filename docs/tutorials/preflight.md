---
layout: default
title: Checking Your Work with Preflight
parent: Tutorials
nav_order: 2.5
---
# Checking Your Work with Preflight

A pull request runs your tests, the lint, your Project Rules and more. Finding out what they say takes a push and a wait. `Invoke-MFPreFlight` runs the same checks on your machine first, and reports them together:

```powershell
Invoke-MFPreFlight
```

```text
Step         Status   Duration Summary
----         ------   -------- -------
ModuleForge  Passed   00:00:00 1.6.0, in BuildDependencies.psd1's [1.6.0, 2.0.0) pin for CI. PSGallery has nothing newer
Templates    Passed   00:00:01 14 current, 1 changed by you
Commits      Warning  00:00:00 1 of 3 commits since it left main would be left out of the release notes, with no prefix this project knows
Tests        Passed   00:00:41 37 passed, 0 failed, coverage 97% against 75%. Files average 96%, 0 below 75%, least covered source/private/Get-Thing.ps1 88%
Lint         Findings 00:00:06 0 errors, 3 warnings, 1 information, in 12 files
ProjectRules Passed   00:00:07 ArrayAddition Clean, HelpExamples Clean
Exceptions   Passed   00:00:01 No new suppressions, skipped tests or loosened checks since it left main
Audit        Findings 00:00:01 1 file with no test
Build        Passed   00:00:04 0.0.0-zprev004
BuildTest    Passed   00:00:03 27 passed, 0 failed, against 0.0.0-zprev004
NextRelease  Passed   00:00:01 Next Prerelease, carrying on v1.2.0-prev003, then Promote to Stable once it's tested and nothing else is coming for the series. 2 new features since v1.1.0
ReleaseNotes Passed   00:00:00 Prerelease Change Log since v1.2.0-prev003: 4 entries
```

It runs your project's own `scripts/`, the ones the pipelines run, so its answer is the pipeline's answer. Each check runs in a new PowerShell process, so nothing left in your session can change a result, and your session is left as it was.

---

## What each check is

| Check | Is | Can fail? |
| --- | --- | --- |
| **ModuleForge** | Whether CI would build with the ModuleForge you're running, from the pin in `BuildDependencies.psd1` | Warning |
| **Templates** | Whether your workflows, scripts and Project Rules files are current. From 1.7, also whether each script a workflow calls is there, and how many settings check less than a new project's | Warning |
| **Commits** | The branch's commit subjects: any the release notes would leave out by mistake | Warning |
| **Tests** | Every test, with coverage, as the Pester pipeline runs them | **Failed** on a failing test, or coverage below a target your settings say must pass |
| **Lint** | PSScriptAnalyzer, with the lint pipeline's settings | Findings, or **Failed** if `lintMustPass` is on |
| **ProjectRules** | Your Project Rules, each rule set on its own line | Findings, or **Failed** for a rule set `projectRulesMustPass` names |
| **Exceptions** | The exceptions this work makes to the checks: new suppressions, newly skipped tests, loosened settings | Findings only |
| **Audit** | Loose ends in the module: files the build leaves out, files with no test, private functions nothing calls, commands nothing provides | Findings only |
| **Build** | A local build, as `0.0.0-zprevNNN`, never a version a release has | **Failed** |
| **BuildTest** | Your `buildTest/` tests against that build | **Failed** |
| **NextRelease** | The Release choice the commits call for, or that no release is needed. From 1.7, a warning when the remote has a newer version tag than your copy, as the answer is then out of date: run `git fetch --tags` | Warning |
| **ReleaseNotes** | The next release's notes, as they'll read | No |

The statuses mean:

- **Failed**: the pull request's check would fail too. Fix it.
- **Findings**: something to read and decide on. Fix it, or know why not.
- **Warning**: advice, such as templates out of date.
- **Passed** or **Skipped**.

Whether Tests, Lint and ProjectRules report **Failed** or something milder follows your project's settings, so preflight predicts the pull request's result. See [Deciding What a Pull Request Must Pass](./pull-request-checks.md).

---

## Keep working while it runs: `-Snapshot`

A full run takes as long as your tests do. Without `-Snapshot`, preflight reads your project as it goes, so you can't edit, stash or switch branches until it ends, or the result describes a mixture.

```powershell
Invoke-MFPreFlight -Snapshot
```

With `-Snapshot`, new in ModuleForge 1.6, it checks a copy: a git worktree at your current commit, with your uncommitted work copied in. You can carry on at once. The first result says exactly what was copied:

```text
Snapshot     Passed   Checking a snapshot of 4c1e2ab on feat/add-force, with 2 uncommitted files copied and 0 removed.
                      The project can be changed while the checks run
```

It isn't quicker. It removes the wait. The result is for the state it copied, so a change you make meanwhile isn't in it.

The copy is under your temp folder, in `ModuleForge/snapshots/`, and is removed when the checks end. A run that's killed can't tidy up after itself: the next `-Snapshot` run does, or run `Invoke-MFPreFlight -RemoveSnapshots`.

---

## A quicker check while you work: `-TestScope`

You don't need every test after every edit.

```powershell
Invoke-MFPreFlight -TestScope Affected -Skip Build,BuildTest
```

| `-TestScope` | Runs |
| --- | --- |
| `All` *(default)* | Every test, with coverage |
| `Changed` | Only the tests for the files changed since the branch left the default branch. No coverage |
| `Affected` | Those, and the tests for every source file that uses a changed one, directly or through others. No coverage |

`-SkipCodeCoverage`, from ModuleForge 1.7, runs every test without coverage, which is quicker. If your tests take minutes, see [Faster Checks for Larger Projects](./faster-checks.md).

`Affected` is the one to reach for. Change `Get-Thing`, and it also runs the tests of `Get-Report`, which calls it. That's most of a full run's confidence in a fraction of the time.

It follows the links between files under `source/`. Run the full check instead when you've changed something it can't follow: a file under `scripts/`, the lint settings, shared test helpers, or code that calls a function by a name it builds at runtime.

A rhythm that works:

1. While writing a function, run its own test file with `Invoke-Pester`.
2. When a batch of related edits is done, run `Invoke-MFPreFlight -TestScope Affected`.
3. Before the pull request, run `Invoke-MFPreFlight -Snapshot`, and open the pull request when it's clean.

---

## Running it again: `-Since LastPass`

From ModuleForge 1.7, preflight remembers the last run in which nothing failed, in your copy's `.git` folder, where it's never committed.

**Nothing has changed since?** The checks that read only your files, Tests, Lint, ProjectRules, Audit, Build and BuildTest, give the last run's result again, and say so. A second run takes seconds:

```text
Tests        Passed   37 passed, 0 failed (from the run at 2027-01-12 10:41, as nothing has changed since. -Force runs it again)
```

**Something has?** Test what's changed since that pass, and what uses it, rather than everything the branch has changed:

```powershell
Invoke-MFPreFlight -TestScope Affected -Since LastPass
```

That suits the last fix before a pull request: the full run found one thing, you've fixed it, and only its tests need running. `-Since` also takes a commit, a branch or a tag. `-Force` runs every check again whatever has changed. A new version of ModuleForge or PowerShell, or a change to any file, starts afresh by itself.

**It leaves nothing behind.** From 1.7, preflight's build and coverage file go in your temp folder and are removed when it ends, so your own `build/` is untouched.

---

## Exceptions: what this work loosened

Checks only help while they're on. The easiest way to make a failing check pass is to switch it off: suppress the rule, skip the test, lower the target. Sometimes that's right. It should always be seen.

The **Exceptions** check lists what the branch changed about the checks themselves:

- **suppressions** added, or whose `Justification` changed
- **tests newly skipped**, or a test file removed while the file it tested is still there
- **settings loosened**: a coverage target lowered, a must-pass setting turned off, a rule set dropped from `projectRulesMustPass`, a test runner dropped
- **rules changed**: a Project Rules set removed or edited, a lint rule newly excluded
- **ModuleForge's own files changed**: an edit to one of the workflows, pipelines or scripts it provides, from 1.7. An update to a newer version isn't listed

It's always Findings, never Failed, as each one is a decision for a person, not a fault. On a pull request, the Project Rules comment carries the same list, so a reviewer sees the exceptions first, without hunting through the diff. This matters most when an AI assistant wrote the change: it's the quickest way to see whether a check passed because the code was fixed, or because the check was moved.

---

## Audit: loose ends

The **Audit** check finds things no test or lint rule looks for:

| It finds | Such as |
| --- | --- |
| **Files the build leaves out** | A file under `source/` with no `.ps1` extension. The build skips it without a word |
| **Files with no test** | A function nobody wrote a test for |
| **Private functions nothing calls** | A helper left behind by a refactor |
| **Commands nothing provides** | A call to a function that isn't in the module, a dependency or PowerShell. Often a helper that came from somewhere else along with pasted code |

It also gives two hints, which never change the status: tests at least five times as long as the code they test, and, from 1.7, [code repeated across functions](./repeated-code.md).

**A file tested in another file's test.** "No test" means no test file with the file's name. Some functions are only ever tested with their pair: you can't test removing a thing without adding it first, so `Add-Thing` is tested in `Remove-Thing.Tests.ps1`. From ModuleForge 1.6.0, say so on the function, above its `param` block, naming the test file in the Justification:

```powershell
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('MFAuditUntested', '', Justification = 'Tested with its pair, in Remove-Thing.Tests.ps1')]
```

The audit then leaves the file out, and it checks the claim: if `Remove-Thing.Tests.ps1` is deleted, or no longer mentions `Add-Thing`, the file is listed again, saying why. Like any suppression, it shows under **Exceptions** on the pull request that adds it, with its Justification, for a reviewer to read.

The same audit is on the project report:

```powershell
(Get-MFProject -Audit).Audit
```

---

## Reading it from a script or an assistant

```powershell
Invoke-MFPreFlight -Snapshot -AsJson
```

`-AsJson` returns every result as one JSON array, with each check's `Detail` in full: the failed tests with their file, line, and Expected and But was values, each finding's location, and the release notes. Nothing is cut off, as a table would cut it.

`-FailOnError` stops with an error when any check Failed, after reporting them all. Use it in a git hook or a script:

```powershell
Invoke-MFPreFlight -TestScope Affected -Skip Build,BuildTest -FailOnError
```

To preview the notes of the stable release, covering the whole series, add `-ReleaseNotes Stable`.

---

## What it doesn't replace

Preflight runs on your machine, with your PowerShell and your OS. The pull request's Pester run is still the one that counts: it runs on a clean machine, and on every runner your project names. And Build and Release tests the finished package before it releases it. Preflight gets you to a pull request that passes first time. It doesn't stand in for the checks after it.

---

## Related

- [`Invoke-MFPreFlight`](../functions/Invoke-MFPreFlight.md)
- [Deciding What a Pull Request Must Pass](./pull-request-checks.md)
- [Working with AI](../working-with-ai.md)
- [Writing Pester Tests](../Concepts/Pester.md)
