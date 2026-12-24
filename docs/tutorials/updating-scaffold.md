---
layout: default
title: Updating Your Workflows and Templates
parent: Tutorials
nav_order: 6
---
# Updating Your Workflows and Templates

New ModuleForge versions often improve the files it gave your project: the workflows or pipelines, the pull request template, the `scripts/` they run, Build Test, and Project Rules. Your project keeps its copies until you update them. ModuleForge does most of this for you, and only asks you to look at the files you've changed yourself.

[The Files ModuleForge Puts in Your Repository](../Concepts/FilesInYourRepository.md) says what each of them is for.

**The short version:** update ModuleForge, make a branch, run `Update-MFProjectTemplate`, compare any file you've changed with ModuleForge's new one, move the ModuleForge pin, and open a pull request.

**What `Update-MFProjectTemplate` never changes:**

- **The pins in `BuildDependencies.psd1`**, including the ModuleForge pin's lower bound. CI keeps building with the version the pin allows until you move it, in [step 6](#6-move-the-moduleforge-pin).
- **`BuildRepositories.psd1`**, the project's [repository policy](../Concepts/RepositoryPolicy.md). A project without one has the `Default` policy, and the update doesn't add one.
- **`CONVENTIONS.md`, outside its Project facts markers.** It brings the facts between the markers up to date, and leaves your own rules and samples as they are. So a project started on an older ModuleForge can name an older command outside the markers: bring those up to date by hand. From 1.7, `Add-MFConventions -WriteNew` writes the current version beside yours, as `CONVENTIONS.md.new`, to compare and then delete.
- **A file you've changed.** It's kept as it is. With `-WriteNew`, ModuleForge's new version is written beside it as a `.new` file, for you to compare, in [step 5](#5-compare-the-files-youve-changed).
- **Your code, tests and settings:** `source/`, `tests/` and `moduleForgeConfig.xml`.

> **Why copy the workflows into your project at all?** GitHub can share workflows between repositories, which would avoid updating them like this. ModuleForge copies them instead, for four reasons:
>
> - **You own them.** The files that test and release your module are in your repository, where you can read them, review a change to them, and alter them. Nothing in your pipeline runs from a repository you don't control.
> - **They don't drift under you.** A shared workflow changes for everyone when its owner changes it. A copy stays exactly as it was when it last passed, and a release you make next year runs what you tested this year.
> - **You upgrade when you're ready.** `Update-MFProjectTemplate` brings them up to date in a pull request of your choosing, where you see the diff and your checks run on it. It keeps any file you've changed, so an upgrade never undoes your own work.
> - **It works the same everywhere.** Azure DevOps has no equivalent that behaves the same way, so copying is what lets both platforms, and any added later, work alike.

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
(Get-MFVersion).Version
```

`Get-MFVersion` came with ModuleForge 1.6, and gives the prerelease label too. If it isn't found, you're on an older version: `(Get-Module ModuleForge).Version` shows which.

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
.github/workflows/pesterTest.yml       Outdated   1.5.2
.github/workflows/docsUpdate.yml       NotEnabled
scripts/Invoke-MFPester.ps1            Outdated   1.5.2
scripts/Invoke-MFBuildTest.ps1         Missing
.github/workflows/buildTest.yml.example Leftover
```

It checks every file ModuleForge gives a project, for the platforms you use and the rule sets you have, and changes nothing. Each file has a status:

| Status | Means | Update-MFProjectTemplate |
| --- | --- | --- |
| **Current** | The same as this ModuleForge's template | Leaves it alone |
| **Outdated** | The same as an earlier ModuleForge's, named in Version, so you haven't changed it | Replaces it |
| **Customised** | The same as no ModuleForge template, so you, or someone, changed it | Keeps it as it is. With `-WriteNew`, writes the new template beside it, as `<file>.new` |
| **Missing** | Not there, though the project should have it | Adds it |
| **NotEnabled** | An optional workflow you haven't turned on | Leaves it alone |
| **Moved** | A script this ModuleForge has in another folder, named in MovedTo | Moves it there and updates it. One you've changed is moved as it is |
| **Leftover** | A file from an earlier ModuleForge, with what to do in its Note | Deletes a script that's unchanged and that nothing calls. Leaves anything else alone, with a warning saying what to do |

Line endings and white space at the end of a file are ignored, as git and editors change them.

## 4. Update

See what it will do first, then do it:

```powershell
Update-MFProjectTemplate -WhatIf
Update-MFProjectTemplate
```

```text
Path                                   Action  Was
----                                   ------  ---
.github/workflows/buildandrelease.yml  Kept    Customised
.github/workflows/pesterTest.yml       Updated Outdated (1.5.2)
scripts/Invoke-MFPester.ps1            Updated Outdated (1.5.2)
scripts/Invoke-MFBuildTest.ps1         Added   Missing
```

**Kept** is a file with your changes, left as it is.

> **From before ModuleForge 1.7, some scripts move.** The ones only a workflow runs are now in `scripts/pull-request/`, `scripts/release-checks/` and `scripts/signing/`, and three became ModuleForge commands. The update moves or deletes each old copy. If a workflow you've changed still calls a script at its old path, that script stays where it is, so the workflow keeps working, and a warning names the workflow. The same goes for a script of your own that uses one. Bring each up to date in the next step, then run `Update-MFProjectTemplate` once more to clear the old script.

If the project has a [CONVENTIONS.md](../working-with-ai.md), it also brings its Project facts up to date, leaving the rest of that file alone.

## 5. Compare the files you've changed

> **Nothing was Kept?** Then you've changed none of these files, and you can skip this step.

A file you've changed is kept, so it has none of the new version's improvements, and it may not work with the scripts that were just updated around it. Ask for ModuleForge's new template beside each one:

```powershell
Update-MFProjectTemplate -WriteNew
```

```text
Path                                   Action         Was
----                                   ------         ---
.github/workflows/buildandrelease.yml  WroteNewBeside Customised
```

Then compare the two:

```powershell
git diff --no-index .github/workflows/buildandrelease.yml .github/workflows/buildandrelease.yml.new
```

Lines marked `+` are in the new template, and `-` in yours. **What you're looking for is ModuleForge's improvements you want, without losing what you added.** Either:

- **copy the `.new` file over yours**, then put your own changes back. This is the safer way when the template has changed a lot, as Build and Release did in 1.6, or when you changed a little.
- **bring the improvements into your file**, when the template changed a little and you changed a lot.

Then delete the `.new` file.

> **Build and Release changed shape in ModuleForge 1.6**, from one job to [three](../Concepts/HowAReleaseIsBuilt.md), which hand a package from one to the next and check its hash each time. Start from the new file and put your changes back, rather than moving three jobs into an old workflow a piece at a time. [If you change the workflow](../Concepts/HowAReleaseIsBuilt.md#if-you-change-the-workflow) lists what to keep.

Common changes worth keeping:

| File | Changes you may have made |
| --- | --- |
| Build and Release | Feed name, branch names, runner image, extra steps |
| Pester and lint workflows | The PSScriptAnalyzer settings, or steps of your own |
| Pull request template | Your own sections |
| Project Rules files | Edits to the rule files |

Some changes no longer need a changed file. Since ModuleForge 1.6, the runners the tests use, the coverage targets and whether a finding fails a check are [settings](./pull-request-checks.md). If that's all you changed in the Pester or lint workflow, copy the `.new` file over yours and set them with `Update-MFProject` instead.

A file stays Customised once you've changed it, so it's kept at each update. If you didn't mean to keep a change, copy the `.new` file over it, and it's Current again.

> **A kept workflow can ignore a setting, without an error.** A workflow from before a setting was added doesn't read it. So `Update-MFProject -CoverageMustPass $true` can be set, and shown by `Get-MFProject`, while your own Pester workflow, kept from 1.5, never fails a pull request for coverage. From 1.6.0, ModuleForge looks for this: `Get-MFProjectTemplate` gives a Customised workflow a **Note** naming each setting the project has set that the file doesn't read, and `Invoke-MFPreFlight`'s Templates step is a **Warning** until it does.
>
> ```text
> Templates  Warning  21 current, 1 changed by you, 1 of them not reading a setting this project sets. The Detail names each
> ```
>
> It compares names, so it finds a workflow that never mentions the setting. It can't tell whether a workflow that does mention it uses it the way the template does, so after changing what a pull request must pass, open a pull request that should fail, and see that it does.

## 6. Move the ModuleForge pin

`BuildDependencies.psd1` decides the ModuleForge version CI builds with. It's yours, so the update never changes it. Move the ModuleForge pin to the version you installed:

```powershell
'ModuleForge' = @{
    version = '[1.6.0, 2.0.0)'
    repository = 'PSGallery'
}
```

Add `prerelease = 'true'` to build with a prerelease, with a range that starts at one, such as `[1.6.0-prev011, 2.0.0)`. [Prereleases](../Concepts/BuildDependencies.md#prereleases) explains why both are needed. `Invoke-MFPreFlight` warns when the ModuleForge you have and the one CI would use differ, and `(Get-MFProject).ModuleForgePinStatus` says the same in a second.

New workflows can call commands an older ModuleForge doesn't have. Where they can, they warn and carry on: with a pin below 1.6.0, the new Build and Release still releases, but the manifest has no [record of what it was built with](../Concepts/DependencyRecord.md). From 1.7, Build and Release needs 1.7.0 or newer to write the release's identity and SBOM. With an older one it stops as soon as ModuleForge is installed, before it builds anything, and says to move the pin.

## 7. Add anything new you want

The update only changes what your project already has. A new ModuleForge can bring new rule sets and optional workflows, which you add by name:

```powershell
# A rule set, such as SecretsScan
Add-MFProjectRules -RuleSet SecretsScan

# An optional workflow, such as Build Test
Add-MFProjectWorkflow -Name BuildTest

# A setting, such as testing on Windows and macOS as well
Update-MFProject -PesterAdditionalRunners Windows, macOS
```

`Get-MFProjectTemplate` lists the optional workflows as NotEnabled. On Azure DevOps, create a pipeline for each new pipeline file.

A project from before ModuleForge 1.6 keeps the checks it had: tests on Linux, with coverage and findings as advice. [Deciding What a Pull Request Must Pass](./pull-request-checks.md) shows what you can now turn on. Make a settings change in a pull request of its own, as pull requests are checked with the settings of the branch they merge into.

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
- **The Commit Summary** will say nothing in the branch reaches the release notes, as `ci:` commits are left out by default. Nothing in the module itself has changed, so there's nothing to release

The checks on the pull request run with the updated Pester and lint workflows, so a passing pull request shows they work. Changes to Build and Release show up once the pull request is merged.

---

## Projects from before ModuleForge 1.5

- **The first update may show more files as Customised than you expect**, such as a file you updated by hand from an unreleased template. Compare each with `-WriteNew`, as above. Once a file matches a released template again, it's Current from then on.
- **Optional workflows used to be `.example` files**, enabled by renaming them. They're no longer added. `Add-MFProjectWorkflow` turns an optional workflow on, and renames a leftover `.example` file of it if there is one, keeping your changes. A leftover `.example` of a workflow you've already turned on can be deleted. `Get-MFProjectTemplate` lists each one as Leftover, with a Note saying which.
- **Your project may be missing files** that were added since, such as `scripts/Get-MFTestDependency.ps1`. The update adds them.

---

## When to do this

- **When a release says so.** Its notes, and What's New, say when a version changes the templates in a way you'll want.
- **When `Invoke-MFPreFlight` warns** that templates are outdated or missing.
- **When something you've read about in the docs isn't in your project**, such as a new input or an optional workflow.
- **Not after every release.** The old workflows keep working with newer ModuleForge versions, as `BuildDependencies.psd1` pins the version they run.
