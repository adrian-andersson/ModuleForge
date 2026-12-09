---
layout: default
title: Updating Your Workflows and Templates
parent: Tutorials
nav_order: 6
---
# Updating Your Workflows and Templates

New ModuleForge versions often improve the files it gave your project: the workflows or pipelines, the pull request template, the `scripts/` they run, Build Test, and Project Rules. Your project keeps its copies until you update them. ModuleForge 1.5 does most of this for you, and only asks you to look at the files you've changed yourself.

**The short version:** update ModuleForge, make a branch, run `Update-MFProjectTemplate`, look at any `.new` files it writes, move the ModuleForge pin, and open a pull request.

**What `Update-MFProjectTemplate` never changes:**

- **The pins in `BuildDependencies.psd1`**, including the ModuleForge pin's lower bound. CI keeps building with the version the pin allows until you move it, in [step 6](#6-move-the-moduleforge-pin).
- **`CONVENTIONS.md`, outside its Project facts markers.** It brings the facts between the markers up to date, and leaves your own rules and samples as they are. So a project started on an older ModuleForge can name an older command outside the markers: bring those up to date by hand.
- **A file you've changed.** It writes ModuleForge's new version beside it as a `.new` file, for you to compare, in [step 5](#5-bring-across-what-you-need-from-each-new-file).
- **Your code, tests and settings:** `source/`, `tests/` and `moduleForgeConfig.xml`.

> **Why copy the workflows into your project at all?** GitHub can share workflows between repositories, which would avoid updating them like this. ModuleForge doesn't use that, so it works the same way on GitHub and Azure DevOps, and on any other platform it might support in future.

---

## Before you start

- **Your working tree is clean.** Commit or stash anything in progress, so the only changes on the branch are the update.
- **You're on an up-to-date main branch.** Run `git switch main` then `git pull`.
- **Read the version's [What's New](../whats-new.md)**, especially its upgrade notes.

---

## 1. Update ModuleForge

```powershell
Update-PSResource -Name ModuleForge
```

Add `-Prerelease` for a prerelease. If you installed it with `Install-Module`, use `Update-Module -Name ModuleForge` instead. Then start a new PowerShell session, so the new version is the one that runs, and check it:

```powershell
Import-Module ModuleForge
(Get-Module ModuleForge).Version
```

## 2. Create a branch

```powershell
git switch -c ci/update-templates
```

## 3. See what's out of date

From your project's root folder:

```powershell
Get-MFProjectTemplate | Where-Object Status -ne 'Current'
```

```text
Path                                   Status     Version
----                                   ------     -------
.github/workflows/buildandrelease.yml  Customised
.github/workflows/pesterTest.yml       Outdated   1.4.1
.github/workflows/docsUpdate.yml       NotEnabled
scripts/Invoke-MFPester.ps1            Outdated   1.4.1
scripts/Get-MFTestDependency.ps1       Missing
.github/workflows/buildTest.yml.example Leftover
```

It checks every file ModuleForge gives a project, for the platforms you use and the rule sets you have, and changes nothing. Each file has a status:

| Status | Means | Update-MFProjectTemplate |
| --- | --- | --- |
| **Current** | The same as this ModuleForge's template | Leaves it alone |
| **Outdated** | The same as an earlier ModuleForge's, named in Version, so you haven't changed it | Replaces it |
| **Customised** | The same as no ModuleForge template, so you, or someone, changed it | Writes the new template beside it, as `<file>.new` |
| **Missing** | Not there, though the project should have it | Adds it |
| **NotEnabled** | An optional workflow you haven't turned on | Leaves it alone |
| **Leftover** | A `.example` file from an earlier ModuleForge, when optional workflows were turned on by renaming them. Its Note says what to do | Leaves it alone, with a warning saying what to do |

Line endings and white space at the end of a file are ignored, as git and editors change them.

## 4. Update

See what it will do first, then do it:

```powershell
Update-MFProjectTemplate -WhatIf
Update-MFProjectTemplate
```

```text
WARNING: .github/workflows/buildandrelease.yml has your changes, so ModuleForge's template is beside it as buildandrelease.yml.new. Bring across what you need, then delete the .new file

Path                                   Action   Was
----                                   ------   ---
.github/workflows/buildandrelease.yml  WroteNew Customised
.github/workflows/pesterTest.yml       Updated  Outdated (1.4.1)
scripts/Invoke-MFPester.ps1            Updated  Outdated (1.4.1)
scripts/Get-MFTestDependency.ps1       Added    Missing
```

If the project has a [CONVENTIONS.md](../working-with-ai.md), it also brings its Project facts up to date, leaving the rest of that file alone.

## 5. Bring across what you need from each `.new` file

> **Never changed these files?** Then there are no `.new` files, and you can skip this step.

A `.new` file is ModuleForge's new template, beside your changed copy. Compare them:

```powershell
git diff --no-index .github/workflows/buildandrelease.yml .github/workflows/buildandrelease.yml.new
```

Lines marked `+` are in the new template, and `-` in yours. **What you're looking for is ModuleForge's improvements you want, without losing what you added.** Either:

- **bring the improvements into your file**, if you changed a lot, or
- **copy the `.new` file over yours**, then put your own changes back, if you changed a little.

Then delete the `.new` file. Common changes worth keeping:

| File | Changes you may have made |
| --- | --- |
| Build and Release | Feed name, branch names, runner image, extra steps |
| Pester and lint workflows | Runner OS, such as Windows and macOS, and the Pester or PSScriptAnalyzer settings |
| Pull request template | Your own sections or checklist items |
| Project Rules files | Edits to the rule files |

A file stays Customised once you've changed it, so each update writes a `.new` file for it. If you didn't mean to keep a change, copy the `.new` file over it, and it's Current again.

## 6. Move the ModuleForge pin

`BuildDependencies.psd1` decides the ModuleForge version CI builds with. It's yours, so the update never changes it. Move the ModuleForge pin to the version you installed:

```powershell
'ModuleForge' = @{
    version = '[1.5.0, 2.0.0)'
    repository = 'PSGallery'
}
```

Add `prerelease = 'true'` to build with a prerelease, with a range that starts at one, such as `[1.5.0-prev011, 2.0.0)`. [Prereleases](../Concepts/BuildDependencies.md#prereleases) explains why both are needed. `Invoke-MFPreFlight` warns when the ModuleForge you have and the one CI would use differ.

## 7. Add anything new you want

The update only changes what your project already has. A new ModuleForge can bring new rule sets and optional workflows, which you add by name:

```powershell
# A rule set, such as SecretsScan
Add-MFProjectRules -RuleSet SecretsScan

# An optional workflow, such as Build Test
Add-MFProjectWorkflow -Name BuildTest
```

`Get-MFProjectTemplate` lists the optional workflows as NotEnabled. On Azure DevOps, create a pipeline for each new pipeline file.

## 8. Check, commit and open a pull request

```powershell
Invoke-MFPreFlight
```

It runs the tests, lint, Project Rules and a build, and its Templates check should now be Passed. Then:

```powershell
git add .
git commit -m "ci: workflows and scripts from ModuleForge <version>"
git push -u origin ci/update-templates
```

In the pull request:

- **Type of change:** Non-module change
- **Release:** No build yet. Nothing in the module itself has changed, so there's nothing to release

The checks on the pull request run with the updated Pester and lint workflows, so a passing pull request shows they work. Changes to Build and Release show up once the pull request is merged.

---

## Projects from before ModuleForge 1.5

- **The first update may show more files as Customised than you expect**, such as a file you updated by hand from an unreleased template. Check each `.new` file as above. Once a file matches a released template again, it's Current from then on.
- **Optional workflows used to be `.example` files**, enabled by renaming them. They're no longer added. `Add-MFProjectWorkflow` turns an optional workflow on, and renames a leftover `.example` file of it if there is one, keeping your changes. A leftover `.example` of a workflow you've already turned on can be deleted. `Get-MFProjectTemplate` lists each one as Leftover, with a Note saying which.
- **Your project may be missing files** that were added since, such as `scripts/Get-MFTestDependency.ps1`. The update adds them.

---

## When to do this

- **When a release says so.** Its notes, and What's New, say when a version changes the templates in a way you'll want.
- **When `Invoke-MFPreFlight` warns** that templates are outdated or missing.
- **When something you've read about in the docs isn't in your project**, such as a new input or an optional workflow.
- **Not after every release.** The old workflows keep working with newer ModuleForge versions, as `BuildDependencies.psd1` pins the version they run.
