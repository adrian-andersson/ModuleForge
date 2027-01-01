---
layout: default
title: GitHub and Azure DevOps
parent: Concepts
nav_order: 13.5
---

# GitHub and Azure DevOps

ModuleForge scaffolds pipelines for both platforms, and a project can use either or both. The aim is that they do the same things, in the same order, with the same settings: the module code, `moduleForgeConfig.xml`, `BuildDependencies.psd1` and `scripts/` are identical, and only the files under `.github/` and `.azuredevops/` differ.

They can't be identical, because the platforms aren't. This page lists where they differ, and why, so nothing surprises you when you move between them.

---

## The same on both

- **Pester, lint and Project Rules on every pull request,** each with a comment on the pull request, from a job that never runs your code.
- **The same settings decide what fails:** the test runners, coverage targets, `lintMustPass` and `projectRulesMustPass`, read from the branch the pull request merges into.
- **Build and Release in three jobs,** build, test and release, with the package checked by its hash between them.
- **The same Release choices,** the same version numbers, and the same dry run.
- **Dependencies saved for the run,** the repository policy applied, and the record written into the manifest.
- **`limitReleasesToBranches`** stops a release from the wrong branch.
- **Build provenance** in the built module, and a `release.json` identity for each release.

---

## Where they differ

| | GitHub | Azure DevOps |
| --- | --- | --- |
| **A new pipeline file** | Runs as soon as it's merged | Needs a pipeline created for it, and for pull request checks, a build validation in the branch policy |
| **Checks must pass before a release** | Build and Release looks up the workflow runs for the commit it releases | From 1.7, Build and Release looks up the pipeline runs for the pull request it releases. Before that it doesn't check. Make the Pester pipeline a **Required** branch policy either way |
| **What each job may do** | Each job has its own permissions, so the build and test jobs are read-only | Every job of a run has the same build service identity. The token is kept off disk and mapped only into the steps that need it |
| **Where the package goes** | GitHub Packages | An Azure Artifacts feed, `psPackages` unless you set `feed_name` |
| **Release notes** | A GitHub Release, with notes from your commits, the checksums and the package | None. The run tags the commit, and shows a build summary with the version, exports and checksums |
| **Where a run's summary is** | The run's **Summary** tab | The run's **Extensions** tab |
| **How a run is named** | After the Release choice, with `- DRY RUN` for a dry run | After the version, with `-dryrun` for a dry run |
| **Release Handover** | A `release` label, or a 🚀 reaction on the release comment | A 🚀 reply under the release comment. The tag counts only if you allow it. Its pipeline is created by hand |
| **Source provenance, with `Auto`** | The repository, branch and run URL are recorded when the repository is public | Always the shorter form, as Azure Pipelines doesn't say whether a repository is public |
| **Build Test results** | Added to the release's notes | On the run's **Extensions** tab |
| **The signing key**, for a project that [signs](../tutorials/signing-releases.md) | Two secrets, in an environment that only allows the branches you release from | A secure file, and its password in a variable group. Only Build and Release can use either, from the branches you release from |
| **Tokens for [private feeds](../tutorials/private-package-feeds.md#a-feed-that-needs-a-token)** | Repository secrets, which every workflow that installs modules reads | Secret variables, on each pipeline that installs modules, or in a variable group they share |
| **Publishing to PSGallery** | An optional workflow, which a Promote to Stable can start by itself | No template. Publish from GitHub, or by hand |
| **A documentation site** | An optional Docs Update workflow opens a pull request with generated pages | No template |

---

## What's checked before a release

On both platforms, Build and Release stops unless every check that has to pass did, on the code it's about to release: the commit itself, or the last commit of the pull request that merged it. That's:

- **Pester**, always
- **Lint**, when `lintMustPass` is on
- **Project Rules**, when `projectRulesMustPass` names a rule set

So the settings that decide what a pull request must pass decide what a release must have passed too. Before ModuleForge 1.7, GitHub checked Pester only, and Azure DevOps checked nothing.

Use the branch rules as well: a **Required** check, or a **Required** build validation on Azure DevOps, stops failing code from reaching `main` at all. The check in the release holds when nobody set those up, or someone went past them.

**On Azure DevOps, two things differ:**

- **It finds the runs by pipeline.** Each check needs a pipeline that runs its file, such as `.azuredevops/pipelines/projectRules.yml`, in the same Azure DevOps project. One with no pipeline stops the release, saying which to create.
- **Old runs go.** Azure DevOps keeps a pull request's runs for a limited time. When a release finds no run, it says to run that pipeline on the branch, then start the release again.

A dry run on Azure DevOps skips the check, as it releases nothing.

---

## Why the jobs can't be read-only on Azure DevOps

GitHub Actions gives each job a token of its own, with the permissions that job declares. So Build and Release's build and test jobs get read-only tokens, and only the release job can write.

Azure Pipelines gives every job in a run the same identity, the project's build service, with whatever that identity may do. A pipeline can't narrow it for one job. So on Azure DevOps the split into three jobs protects the **package**: it's built and hashed on one agent, tested on another, and released by a third that checks nothing out. It doesn't protect the token in the same way.

What you can do is narrow the build service identity itself. Give it only what the pipelines need: **Read**, **Contribute** and **Create tag** on the repository, **Contribute to pull requests** for the comments, and the **Feed Publisher** role on the feed. [Azure DevOps Prerequisites](../tutorials/azureDevOps/azureDevOps-preRequisites.md) lists them.

---

## Using both

A project can scaffold both:

```powershell
New-MFProject -ModuleName 'MyModule' -Description 'My module' -Scaffold GitHub,AzureDevOps
```

`Get-MFProject` shows which platforms a project has, in `Platforms`. `Update-MFProjectTemplate` and `Add-MFProjectRules` work on each platform the project uses, and so does `Add-MFProjectWorkflow`, unless you name one with `-Platform`.

If the same repository lives on both, release from **one** of them. Each works out the next version from the tags it can see, so two platforms releasing separately would each need the other's tags to stay in step.

---

## New features arrive on both

A feature that needs platform support ships for GitHub and Azure DevOps in the same release series. Sometimes Azure DevOps follows by a prerelease or two, and it's marked when it's had less testing, as the Release Handover is. It doesn't wait a release.

ModuleForge tests both on every build, with the same module in a test project on each platform. See [How ModuleForge Tests Itself](./IntegrationTesting.md).

---

## Related

- [Azure DevOps tutorials](../tutorials/azureDevOps/index.md)
- [GitHub tutorials](../tutorials/github/index.md)
- [How a Release Is Built](./HowAReleaseIsBuilt.md)
- [CI Security Model](./CISecurityModel.md)
