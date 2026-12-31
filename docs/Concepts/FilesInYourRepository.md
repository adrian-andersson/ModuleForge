---
layout: default
title: The Files ModuleForge Puts in Your Repository
parent: Concepts
nav_order: 7.8
---

# The Files ModuleForge Puts in Your Repository

A ModuleForge project has files in it that you didn't write: workflows, a `scripts/` folder, build tests and, if you add them, Project Rules. That's a lot to find in your own repository, so this page says what each is for, what earns a script its place there, and how they're kept up to date.

---

## What's there

| Where | What it is | When you have it |
| --- | --- | --- |
| `.github/`, `.azuredevops/` | The workflows or pipelines, and the pull request template | The platforms you scaffolded, and the optional workflows you turned on |
| `scripts/` | Scripts you, `Invoke-MFPreFlight` and the workflows run | Always |
| `scripts/pull-request/` | What the lint and Release Handover workflows run on a pull request | When a workflow you have calls them |
| `scripts/release-checks/` | What the workflows run to check a package or a release | When a workflow you have calls them |
| `scripts/signing/` | What signs a release, and tests the signed package | Only when your project [signs its releases](../tutorials/signing-releases.md) |
| `buildTest/` | Tests of the finished package, which run before each release | Always, with a scaffold |
| `PSScriptAnalyzer/` | The [Project Rules](./ProjectRules.md) you chose | When you've added a rule set |

**The top of `scripts/` is what you can run yourself. Each folder below it is only for the workflows.** A script in one of those folders is added only when one of your workflows calls it, so a project that doesn't sign has no `scripts/signing/`.

> **These files have to be committed, so don't add them to `.gitignore`.** CI starts from a fresh copy of your repository, and has only what's committed. A workflow that calls an ignored script works on your machine, where the file is, and fails in CI, where it isn't.

---

## Why a script, and not a ModuleForge command

ModuleForge is a module, so most of what it does is a command inside it. A script is a copy in every project, which you have to look at, review and update. So a script has to earn that, with at least one of these:

1. **You can run it yourself**, to get the answer CI gets. `./scripts/Invoke-MFPester.ps1` runs the tests as the pull request does, with no ModuleForge installed.
2. **A pull request's checks run it.** Those run often, on code nobody has reviewed yet. They never install ModuleForge, so they start sooner and there's less that can go wrong or be tampered with.
3. **It runs where nothing else should be loaded.** The job that signs a package has your signing key, so it installs no modules at all.
4. **It's a sensitive step, so your own repository should carry it.** You can read it, a change to it is a pull request that you review, and it's the same next year as when you last approved it.

If none of those is true, it's a command. ModuleForge 1.7 moved three out of `scripts/` for that reason: `New-MFReleaseSbom`, `New-MFReleaseIdentity` and `Test-MFReleaseChecksum`. Build and Release and PSGallery Release have ModuleForge loaded by the time they need them. The job that signs doesn't, so a project that signs has the first two in `scripts/signing/` as well.

---

## What each script is for

The numbers are the reasons above.

**`scripts/`**

| Script | What it does | Why |
| --- | --- | --- |
| `Invoke-MFPester.ps1` | Runs the tests, with coverage | 1 |
| `Get-MFTestDependency.ps1` | Finds the files a test needs, by name. Every test `New-MFFunction` makes uses it | 1, 2 |
| `Invoke-MFProjectRules.ps1` | Runs your Project Rules | 1, 2 |
| `Get-MFRuleException.ps1` | Lists the suppressions and skipped tests a change adds | 1, 2 |
| `Invoke-MFModuleAudit.ps1` | Finds files the build leaves out, and code with no test | 1, 2 |
| `Install-MFBuildDependencies.ps1` | Installs what a job needs, ModuleForge included, so it can't be part of ModuleForge | 1, 2, 4 |
| `Get-MFBuildRepository.ps1` | Reads your [repository policy](./RepositoryPolicy.md), for the script above | 1, 4 |
| `Get-MFDependencyRecord.ps1` | Hashes each dependency as it's saved, for the script above | 4 |
| `Invoke-MFBuildTest.ps1` | Installs the finished package and runs `buildTest/` against it | 1, 3 |
| `Get-MFRunnerModule.ps1` | Under the `Strict` policy, checks that no module arrived while those tests ran | 1, 3 |

**`scripts/pull-request/`**

| Script | What it does | Why |
| --- | --- | --- |
| `Get-MFCommitSummary.ps1` | Writes the Commit Summary comment | 1, 2 |
| `Get-ReleaseHandoverDecision.ps1` | Decides whether someone who's allowed to asked for a release | 2, 4 |

**`scripts/release-checks/`**

| Script | What it does | Why |
| --- | --- | --- |
| `Test-MFDependencyRecord.ps1` | Checks that the test job got the same dependencies the package was built with | 3, 4 |
| `Get-MFReleaseIdentity.ps1` | Fetches `release.json`, from the run that made a release | 3, 4 |
| `Test-MFReleaseIdentity.ps1` | Checks a package or an installed module against it | 1, 3, 4 |

**`scripts/signing/`** is for signing alone, and all of it is there for reasons 3 and 4. [Signing Your Releases](../tutorials/signing-releases.md) covers what it does.

---

## How they're kept up to date

A new ModuleForge doesn't change your repository. Your copies stay as they were until you run `Update-MFProjectTemplate`, on a branch, and merge what it did like any other change.

**It knows which files are yours.** ModuleForge ships with the hash of each released version of every file it gives a project. When a file in your project matches one, nobody has changed it, so it's safe to replace. When it matches none, it has your changes, and an update leaves it alone.

| Your copy | What an update does |
| --- | --- |
| Unchanged, and out of date | Replaces it |
| Changed by you | Leaves it. With `-WriteNew`, puts the new version beside it to compare |
| Missing, and something you have needs it | Adds it |
| In a folder ModuleForge has since moved it from | Moves it, keeping any changes you made |
| Not needed any more, and unchanged | Deletes it |
| Not needed any more, but changed by you | Leaves it, and says so |
| Moved, but a workflow you've changed still calls it at its old path | Leaves it, so your workflow keeps working, and says which workflow |

`Update-MFProjectTemplate -WhatIf` shows all of that first, and `Get-MFProjectTemplate` lists every file and its status. [Updating Your Workflows and Templates](../tutorials/updating-scaffold.md) has the steps.

`Invoke-MFPreFlight` checks as well. Its Templates step warns when files are out of date, and when a workflow calls a script that isn't there, which would otherwise only show once the workflow ran.

---

## Making them your own

- **Change one if you need to.** It's your file from then on, and every update keeps it. The cost is that you bring later improvements across yourself, so check for a [setting](../tutorials/pull-request-checks.md) that does it first.
- **Your own scripts can go in `scripts/` too.** ModuleForge only looks at files with the names it uses, so it never lists, moves or deletes one of yours.
- **Treat them as sensitive.** They run in CI, some of them close to a token or a key, so have changes to them reviewed. [Locking Down Your GitHub Repository](../tutorials/github/github-securing-your-repository.md) and [its Azure DevOps version](../tutorials/azureDevOps/azureDevOps-securing-your-repository.md) show how to require that.
- **You don't have to have them.** `Build-MFProject` builds a module with none of these files, if you'd rather write your own pipeline.
