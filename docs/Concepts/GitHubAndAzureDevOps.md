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
| **Tests must pass before a release** | Build and Release checks for a passing Pester run on what it releases | Build and Release doesn't check. Make the Pester pipeline a **Required** branch policy instead |
| **What each job may do** | Each job has its own permissions, so the build and test jobs are read-only | Every job of a run has the same build service identity. The token is kept off disk and mapped only into the steps that need it |
| **Where the package goes** | GitHub Packages | An Azure Artifacts feed, `psPackages` unless you set `feed_name` |
| **Release notes** | A GitHub Release, with notes from your commits, the checksums and the package | None. The run tags the commit, and shows a build summary with the version, exports and checksums |
| **Where a run's summary is** | The run's **Summary** tab | The run's **Extensions** tab |
| **How a run is named** | After the Release choice, with `- DRY RUN` for a dry run | After the version, with `-dryrun` for a dry run |
| **Release Handover** | A `release` label, or a 🚀 reaction on the release comment | A 🚀 reply under the release comment. The tag counts only if you allow it. Its pipeline is created by hand |
| **Source provenance, with `Auto`** | The repository, branch and run URL are recorded when the repository is public | Always the shorter form, as Azure Pipelines doesn't say whether a repository is public |
| **Build Test results** | Added to the release's notes | On the run's **Extensions** tab |
| **Signed copies** | An optional workflow. The signed copy has a release page of its own | An optional pipeline, created by hand. The build service needs permission to start it. Its files are in the run's `release-identity` artifact |
| **Publishing to PSGallery** | An optional workflow, which a Promote to Stable can start by itself | No template. Publish from GitHub, or by hand |
| **A documentation site** | An optional Docs Update workflow opens a pull request with generated pages | No template |

---

## Why Azure DevOps doesn't check Pester before a release

On GitHub, Build and Release looks up the workflow runs for the commit it's about to release, and stops unless Pester passed. Azure DevOps has a stronger tool for the same job: a **Required** build validation means nothing reaches the branch at all without passing. So the Azure DevOps tutorial sets that up, and the pipeline doesn't repeat it.

The difference to remember: on GitHub the check is in the release, so it holds even if nobody set up branch rules. On Azure DevOps it's in the branch policy, so it holds only if you set the policy.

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
