---
layout: default
title: Deciding What a Pull Request Must Pass
parent: Tutorials
nav_order: 2.7
---
# Deciding What a Pull Request Must Pass

Every pull request gets the same reports: tests, coverage, lint, Project Rules. Which of them can **fail** the pull request is your project's choice.

From ModuleForge 1.6 those choices are settings, changed with `Update-MFProject` and kept in `moduleForgeConfig.xml`. Before 1.6 you changed them by editing the workflow files, which then stopped receiving template updates. Now the workflows read the settings, on GitHub and on Azure DevOps alike, so one command changes both and your workflow files stay untouched.

---

## See what's set

```powershell
Get-MFProject | Format-List Pester*, *Coverage*, LintMustPass, ProjectRulesMustPass
```

```text
PesterCoverageRunner        : Linux
PesterAdditionalRunners     : {}
PesterCoverageTestsMustPass : True
PesterAdditionalMustPass    : True
CoverageTarget              : 75
CoverageMustPass            : True
FileCoverageTarget          : 75
FileCoverageMustPass        : True
NoFilesWithZeroCoverage     : False
LintMustPass                : False
ProjectRulesMustPass        : {}
```

That's a new project's defaults. The Pester run also lists the settings it used at the top of its summary page, so you can see what a given run was held to.

> **A project made before 1.6 has none of these settings,** and behaves as it always did: tests run on Linux only, failing tests fail the check, and coverage, lint and Project Rules are advisory. Nothing gets stricter until you turn it on. Run `Update-MFProjectTemplate` first, so your workflows are the ones that read the settings.

### A pull request can't loosen its own checks

On a pull request, the workflows read the settings from the branch the pull request **merges into**, and not from the pull request itself. So a change to a setting takes effect once it's merged, and a pull request that lowers the coverage target is still held to the old one. The Pester comment says so.

It follows that a settings change is best made in a pull request of its own, merged before the work that relies on it.

---

## Tests

| Setting | Decides | New projects |
| --- | --- | --- |
| `-PesterCoverageRunner` | The runner that runs every test **and** measures coverage: `Linux`, `Windows` or `None` | `Linux` |
| `-PesterAdditionalRunners` | Other runners the tests also run on, without coverage: any of `Windows`, `macOS`, `Linux` | None |
| `-PesterCoverageTestsMustPass` | Whether a failing test on the coverage runner fails the check | On |
| `-PesterAdditionalMustPass` | Whether a failing test on an additional runner fails the check | On |

A module that should work everywhere tests everywhere:

```powershell
Update-MFProject -PesterAdditionalRunners Windows, macOS
```

Each runner's results appear in the pull request's Pester comment as soon as that runner finishes, so you see the Linux result without waiting for macOS.

Two things to know before adding runners:

- **They cost time and minutes.** Hosted macOS runners are often the slowest to start. If a platform's result matters less, keep it as a report: `-PesterAdditionalMustPass $false` makes a failure there a warning.
- **Coverage is measured once,** on the coverage runner. The others only say whether the tests pass.

`-PesterAdditionalRunners @()` goes back to none. With `-PesterCoverageTestsMustPass $false`, a failing test is a warning, and Build and Release's Pester check passes too, so think hard before turning that one off.

---

## Coverage

| Setting | Decides | New projects |
| --- | --- | --- |
| `-CoverageTarget` | The total coverage to aim for, as a percent | 75 |
| `-CoverageMustPass` | Whether a total below the target fails the check | On |
| `-FileCoverageTarget` | The coverage to aim for in each file | 75 |
| `-FileCoverageMustPass` | Whether any file below its target fails the check | On |
| `-NoFilesWithZeroCoverage` | Whether a file no test reaches, at 0%, fails the check, whatever the file target is | Off |

The total and the per-file target catch different things. A total of 80% can be nine files at 89% and one at 0%. The per-file target finds that one.

**Bringing an older project up to a standard** works best in steps, so the check never fails for work nobody has time to do:

```powershell
# 1. Every file has at least one test that reaches it
Update-MFProject -NoFilesWithZeroCoverage $true

# 2. Hold the total where it is now, so it can't slip
Update-MFProject -CoverageTarget 62 -CoverageMustPass $true

# 3. Later, raise the target, and add the per-file one
Update-MFProject -CoverageTarget 75 -FileCoverageTarget 60 -FileCoverageMustPass $true
```

`Invoke-MFPreFlight`'s Tests step shows the total, the average per file, how many files are below the target, and the three least covered, so you know where you stand before choosing a number.

A file with nothing to measure, such as one holding only a class or an enum, is left out of every figure. Don't write tests only to raise a number: see [What deserves a test](../Concepts/Pester.md#what-deserves-a-test).

---

## Lint and Project Rules

| Setting | Decides | New projects |
| --- | --- | --- |
| `-LintMustPass` | Whether PSScriptAnalyzer findings fail the lint check | Off |
| `-ProjectRulesMustPass` | The Project Rules sets whose findings fail the check. The rest stay advisory | SecretsScan, from 1.7, once the project has Project Rules |

Project Rules is per rule set, as the sets differ in how sure they are. A secret in the code should never merge. A long function is a matter of taste:

```powershell
Update-MFProject -ProjectRulesMustPass SecretsScan, Pitfalls, PesterIntegrity
```

A rule set named here fails the check when it has a finding of any severity, or when it didn't run. `-ProjectRulesMustPass @()` makes them all advisory again.

Good first candidates are the sets whose findings are rarely deliberate: **SecretsScan**, **Pitfalls**, **Contract** and **PesterIntegrity**. [Project Rule Sets](../Concepts/ProjectRuleSets.md) says when to add each one.

Turn `-LintMustPass` on once the lint is clean. Turning it on with findings outstanding fails every pull request until they're fixed.

---

## What an older project doesn't have on

An upgrade never changes a project's settings, so a project from before these checks existed doesn't have them, and nobody may have decided that. From 1.7, `Get-MFProject` lists each setting that checks less than a new project's does, and how to change it:

```powershell
(Get-MFProject).DefaultDifferences
```

```text
Setting                 Value NewProjectDefault Chosen Change
-------                 ----- ----------------- ------ ------
CoverageMustPass        False              True  False Update-MFProject -CoverageMustPass $true
FileCoverageMustPass    False              True  False Update-MFProject -FileCoverageMustPass $true
LimitReleasesToBranches {}               {main}  False Update-MFProject -LimitReleasesToBranches main
```

`Chosen` is `False` when the project has never saved the setting. Those are the ones to look at. One that's `True` may well be deliberate. Preflight's Templates step counts the ones nobody has chosen.

---

## Making a failed check block the merge

A setting decides whether a check **fails**. Whether a failed check **blocks the merge** is your platform's branch rules:

- **GitHub:** require the checks in your branch ruleset, as [the GitHub tutorial](./github/github-tutorial-01-getting-started.md) sets up.
- **Azure DevOps:** make the pipeline a **Required** build validation in the branch policy, as [the Azure DevOps tutorial](./azureDevOps/azureDevOps-tutorial-01-getting-started.md) does.

Without that, a red check is a strong hint for the merge. It still counts for a release: from 1.7, Build and Release stops unless every check that has to pass did, on both platforms. See [What's checked before a release](../Concepts/GitHubAndAzureDevOps.md#whats-checked-before-a-release).

---

## Check before you push

`Invoke-MFPreFlight` reads the same settings, so its Tests, Lint and ProjectRules steps are **Failed** exactly where the pull request's checks would be, and its summary names the setting responsible:

```powershell
Invoke-MFPreFlight -Snapshot
```

When a change loosens one of these settings, such as a lower target or a rule set dropped from `ProjectRulesMustPass`, preflight's **Exceptions** step lists it, and so does the pull request's Project Rules comment. Loosening a check is sometimes right. It shouldn't happen unnoticed.

---

## Related

- [Checking Your Work with Preflight](./preflight.md)
- [Writing Pester Tests](../Concepts/Pester.md)
- [Project Rules](../Concepts/ProjectRules.md)
- [`Update-MFProject`](../functions/Update-MFProject.md)
