---
layout: default
title: Build and Release Guide
nav_order: 5
---

# Build and Release Guide

The **Build and Release** workflow is triggered manually from GitHub Actions (`Actions → Build and Release → Run workflow`), or by running the Build and Release pipeline in Azure DevOps. It versions, builds, and publishes your module to your package feed, and on GitHub creates a release with notes built from your commits.

This guide is the full reference for its inputs. For the practical version, what to pick from one run to the next, start with [Making the Most of Releases](./tutorials/releases.md). The short answer: **most runs use `Next Prerelease`, the default.**

> This page describes Build and Release as ModuleForge 1.6 scaffolds it. A project made with an earlier version keeps its older workflow until it [updates its workflows](./tutorials/updating-scaffold.md). [Updating an older workflow](#updating-an-older-workflow) maps the oldest form's inputs to these choices.

---

## Before You Trigger

A run checks two things before it installs or builds anything.

**The branch can release.** If the project limits releases to some branches, a run from any other branch stops straight away, on both platforms:

```powershell
Update-MFProject -LimitReleasesToBranches main, 'release/*'
```

`*` and `?` are wildcards, and `-LimitReleasesToBranches @()` clears the limit. Without the setting, any branch can release. A [dry run](#dry-runs) works from any branch, so you can still check a feature branch's build. The setting is read from the branch being released, so it stops a release from the wrong branch by mistake. It doesn't stop someone who can change that branch's files.

> **Releasing from a branch other than `main` takes one more change.** The pull request checks, Pester, the lint report and Project Rules, run for pull requests into `main` only, as their workflows' `branches` lists say. A pull request into `release/1.x` then has no Pester run, so Build and Release's test check below stops the release. Add the branch, or a pattern such as `release/*`, to `branches` in each of those workflows. On Azure DevOps, add the same build validations to that branch's policies. A workflow you've edited is yours from then on: `Update-MFProjectTemplate` keeps it, and `-WriteNew` shows what's changed since. The [Release Handover](./tutorials/release-handover.md) has its own two `branches` lists, for the same reason.

**The checks passed.** Build and Release checks that everything that has to pass did, on the code it's about to release. That's Pester always, and, from 1.7, Lint and Project Rules when your [settings](./tutorials/pull-request-checks.md) say their findings fail the check. It looks for a passing run on the commit being released or, when that commit merged a pull request, on the pull request's last commit, which is what the pull request's own checks ran on. If a run failed, or there isn't one, it stops, naming each. If it stops you, see [the FAQ](./faq.md#the-build-and-release-workflow-is-blocked---no-passing-pester-run).

> Merge your PR, confirm its Pester run passed, then trigger Build and Release. Merging several pull requests first is fine, as the newest merge's pull request is the one checked.

Azure DevOps makes the same check from ModuleForge 1.7. Before that, its pipeline doesn't. Either way, make the Pester pipeline a **Required** branch policy on `main`, as the [Azure DevOps tutorial](./tutorials/azureDevOps/azureDevOps-tutorial-01-getting-started.md) does. Then nothing reaches `main` without passing.

---

## What a run does

A run is three jobs, each on its own machine:

| Job | Does |
| --- | --- |
| **Build** | Works out the version, installs the build tools, saves what the module depends on, builds and packages. It writes [what it was built with](./Concepts/DependencyRecord.md) into the package's manifest, and hands the package on with its SHA-256 hash |
| **Test** | Checks the package against that hash, then installs it as a user would and runs your `buildTest/` tests against it. Nothing has been tagged or published yet |
| **Release** | Checks the package against the same hash, then tags the commit and publishes. A [dry run](#dry-runs) skips this job |

So a package that fails its build tests is never released, and what's released is, byte for byte, what was tested. [How a Release Is Built](./Concepts/HowAReleaseIsBuilt.md) explains each job, and what it may and may not do.

---

## The Inputs

One input decides the version: **`release`**, below. The rest are marked **Advanced** and rarely change:

| Input | Default | What it does |
| --- | --- | --- |
| `release` | `Next Prerelease` | What you're releasing. See [The release choices](#the-release-choices) |
| `dependency_source` | `required-resource-file` | Where ModuleForge itself is installed from for the build: the version pinned in `BuildDependencies.psd1`, or the latest (`psgallery-latest`) or latest prerelease (`psgallery-prerelease`) from PSGallery. See [Build Dependencies](./Concepts/BuildDependencies.md) |
| `include_source_metadata` | On | Adds the branch and commit the build came from to the package metadata |
| `feed_name` *(Azure DevOps only)* | `psPackages` | The Azure Artifacts feed to publish to. It can be scoped to the project or the organization |
| `allow_unreleased_changes` | Off | Lets Promote to Stable release commits made since the last prerelease, which no prerelease has tested. See [Promote to Stable releases what you tested](#promote-to-stable-releases-what-you-tested) |
| `dry_run` | Off | Works out the version, builds and tests the package, then stops before anything is tagged, released or published. See [Dry runs](#dry-runs) |
| `handover` | Empty | Set by the [Release Handover](./tutorials/release-handover.md), which starts the run when a pull request merges, to say which pull request and who asked. Leave it empty when you run it by hand |

---

## The release choices

A release is a **prerelease series**: you start the series once, build as many prereleases as you need, then promote the last one to stable. The choices follow that order:

| Choice | Example result | When to use |
| --- | --- | --- |
| **Next Prerelease** | `1.3.0-prev001 → 1.3.0-prev002`, or from stable `1.2.3 → 1.2.4-prev001` | Almost every run. Continues the current series. After a stable release, it starts a patch series, so bug fixes never need anything else |
| **New Prerelease Series: minor** | `1.2.3 → 1.3.0-prev001`, or from a patch series `1.2.4-prev002 → 1.3.0-prev001` | Once, on the first build with a new function or optional parameter |
| **New Prerelease Series: major** | `1.2.3 → 2.0.0-prev001` | Once, on the first build with a breaking change |
| **Promote to Stable** | `1.3.0-prev002 → 1.3.0` | When the series is tested and ready to ship. Rebuilds the last prerelease's commit |

Prereleases are published to your feed but are hidden from searches and installs unless you ask for them, with `-Prerelease` on `Find-PSResource` and `Install-PSResource`, or `-AllowPrerelease` on `Find-Module` and `Install-Module`. Use them to validate across environments before committing to a stable version.

> Start a series with the **highest-impact** change since your last stable release. If you added a new function (`minor`) and fixed a bug in the same release, choose `minor`. If a breaking change comes along part way through a minor series, start a new `major` series: `1.3.0-prev002 → 2.0.0-prev001`.

> **Start a series only once.** A New Prerelease Series always increments from the current version, so choosing minor again inside a minor series skips a version: `1.3.0-prev002 → 1.4.0-prev001`. Every later pull request in the series is Next Prerelease.

### Promote to Stable releases what you tested

**Promote to Stable** builds the stable version from the commit the last prerelease was built from, so what ships is what you tested. The version is in the manifest and the release notes, so it builds again rather than relabelling the prerelease's package, and the run's summary says which commit it rebuilt, and with which ModuleForge.

If anything has been merged since the last prerelease, those commits haven't been in any prerelease, so the run stops before it builds, and lists them:

```text
❌ 2 commit(s) since v1.3.0-prev002 haven't been in a prerelease, so Promote to Stable would release
them untested. Run Next Prerelease to test them first, or tick allow_unreleased_changes to promote anyway
```

Run **Next Prerelease** to test them, then promote that. To ship them anyway, such as a change only to the docs or the CI, tick **`allow_unreleased_changes`**: the run then builds the newest commit, and its summary says how many commits no prerelease has tested.

### Promoting a version that's already stable

**Promote to Stable** only promotes a prerelease. If the latest version is already stable, there's nothing to promote, so the run stops before it builds:

```text
❌ v1.3.0 is already stable, so there is no prerelease to promote. Run Next Prerelease or start a
New Prerelease Series first. To release a stable version without a prerelease series, uncomment the
Stable Release options in .github/workflows/buildandrelease.yml
```

### Stable releases without a prerelease series

Releasing straight to stable skips the step where you test what you're about to ship, so the form doesn't offer it by default. If your project wants it, uncomment the **Stable Release** choices in the workflow file (`.github/workflows/buildandrelease.yml`, or `.azuredevops/pipelines/buildAndRelease.yml`):

```yaml
          #To release a stable version without a prerelease series first, uncomment these. Needs ModuleForge 1.4.1 or newer
          - 'Stable Release: patch (x.y.z -> x.y.Z)'
          - 'Stable Release: minor (x.y.z -> x.Y.0)'
          - 'Stable Release: major (x.y.z -> X.0.0)'
```

| Choice | Example result |
| --- | --- |
| **Stable Release: patch** | `1.2.3 → 1.2.4` |
| **Stable Release: minor** | `1.2.3 → 1.3.0` |
| **Stable Release: major** | `1.2.3 → 2.0.0` |

They need ModuleForge 1.4.1 or newer in `BuildDependencies.psd1`, as earlier versions stopped with `version supplied does not contain a prerelease`.

The workflow reads the text before the bracket to decide what to do, so you can reword the examples in brackets, but keep each choice starting with `Next Prerelease`, `New Prerelease Series`, `Promote to Stable` or `Stable Release`.

---

## Decision Flowchart

```mermaid
flowchart TD
    A([Trigger Build and Release]) --> GATE["⚠️ Checks automatically that what must pass\ndid, on what's released"]
    GATE --> RT{Tested and ready to\npublish to end users?}

    RT -->|Yes - ship it| STA["Promote to Stable\n1.3.0-prev003 → 1.3.0"]
    RT -->|No - still testing| PC{Continuing the\ncurrent series?}

    PC -->|"Yes, or bug fixes after\na stable release"| NEXT["Next Prerelease\n1.3.0-prev001 → 1.3.0-prev002\n1.3.0 → 1.3.1-prev001"]
    PC -->|No - this release adds more| VT{Highest-impact change?}

    VT -->|"Breaking: mandatory param,\nrenamed param, output type changed"| MAJ["New Prerelease Series: major\n1.2.3 → 2.0.0-prev001"]
    VT -->|New function or optional param| MIN["New Prerelease Series: minor\n1.2.3 → 1.3.0-prev001"]
```

---

## Dry runs

Turn on **`dry_run`** to see what a run would do without doing it. On GitHub, it checks what has to pass did. Then it works out the next version, writes the release plan, builds the module and runs the build tests against the package, as a real run does. The release job is skipped, so nothing is tagged, no release is created and nothing is published. You can run it as often as you like, from any branch.

The package it built is attached to the run as an artifact named `release-package`, so you can download it and look at exactly what a real run would have released.

A dry run is marked in the run's name (`- DRY RUN` on GitHub, `-dryrun` on Azure DevOps), and the Build Test and Docs Update workflows skip it, as nothing was published to test or document.

---

## The release plan

Every run, dry or not, starts its summary page with what it's going to do:

| Latest version | Release | Next version |
| --- | --- | --- |
| v1.3.0-prev002 | Promote to Stable (rebuilds the last prerelease's commit as x.y.z) | **v1.3.0** |

On GitHub it's at the top of the run's **Summary**, and the run is named after the release chosen. On Azure DevOps it's on the run's **Extensions** tab, and the run is named after the version.

A build summary follows it, with the version, what the module exports, and SHA256 checksums of the built files:

![GitHub Actions run summary showing the release plan and build summary](./tutorials/github/img/buildSummary.png)

---

## Common Scenarios

### "This is my first release"

Starting fresh on a brand new module - no tags exist yet. Choose **Next Prerelease**.

Result: `1.0.0-prev001`, a prerelease, so you can check the build pipeline before shipping anything. To start at another major version, such as `0.0.0-prev001`, run `Update-MFProject -StartVersion 0` before the first release, or create the project with `New-MFProject -StartVersion 0`. Before ModuleForge 1.5, the first release was `1.0.1-prev001`.

---

### "I merged a bug fix PR and want to test it"

Choose **Next Prerelease**.

Result: after a stable release, `1.2.3 → 1.2.4-prev001`. Part way through a series, `1.3.0-prev001 → 1.3.0-prev002`, and the fix ships with that series.

---

### "I've tested the prerelease and it's good - ship it"

Choose **Promote to Stable**.

Result: e.g. `1.2.4-prev002 → 1.2.4`. Rebuilds the prerelease's commit as the stable version and creates a GitHub Release whose notes, the **Complete Series Change Log**, list everything since the last stable release, across all of the series' prereleases. If you've merged anything since that prerelease, build another **Next Prerelease** first: [Promote to Stable releases what you tested](#promote-to-stable-releases-what-you-tested).

---

### "I added two new functions"

Choose **New Prerelease Series: minor** on the first build with them, then **Next Prerelease** for each build after that, then **Promote to Stable**.

Result: `1.2.3 → 1.3.0-prev001 → 1.3.0-prev002 → 1.3.0`. The version was decided when the series started, so promoting it never needs a version choice.

---

### "I have several bug fixes ready - skipping prerelease"

Only skip prerelease validation if you have high confidence (e.g. the change is trivial or well-covered by tests). Uncomment the [Stable Release choices](#stable-releases-without-a-prerelease-series) first, then choose **Stable Release: patch**.

Result: e.g. `1.2.3 → 1.2.4` directly.

---

## What Happens After a Stable Release

When you choose **Promote to Stable** or a **Stable Release**, the workflow:

1. Tags the commit with `v{version}` (e.g. `v1.3.0`)
2. Publishes the module package to your GitHub Packages feed
3. Creates a GitHub Release, **Release v{version}**, whose notes are generated from commit prefixes: everything since the last stable release, under **Complete Series Change Log**
4. The release appears on the **Code** tab with the `Latest` badge

Prerelease builds are also published to GitHub Packages but create a pre-release GitHub Release, **Prerelease v{version}**, with no `Latest` badge. Its notes, under **Prerelease Change Log**, list only what's new since the last release. See [Making the Most of Releases](./tutorials/releases.md#after-the-run).

Stable notes that cover the whole series need the 1.5.0 Build and Release template, and ModuleForge 1.5.0 or newer pinned in `BuildDependencies.psd1` to do the build. With an older ModuleForge, the run warns, and the notes cover only the changes since the last prerelease.

### The release identity

Every release, stable or prerelease, also leaves a small file, `release.json`, as an artifact of the run named `release-identity`. It holds the version, the tag, the commit, and the hashes of the package and its `.psd1` and `.psm1`. The build job writes it, and the release job checks it against what was released before uploading it.

The workflows that follow a release read it, so they know exactly which release they're working on: Build Test, Docs Update and the PSGallery release. You can read it too, when you need a release's facts in a script. See [How a Release Is Built](./Concepts/HowAReleaseIsBuilt.md#the-release-identity).

### Publishing a stable release to PSGallery

On GitHub, a project can have **Promote to Stable** start the [PSGallery Release workflow](./tutorials/github/psGallery-Release-Workflow.md) by itself, once the release job has finished:

```powershell
Add-MFProjectWorkflow -Name PSGalleryRelease
Update-MFProject -PublishStableToPSGallery $true
```

Only Promote to Stable does this, as it rebuilds a commit that a prerelease has already tested. A prerelease, a Stable Release choice, and a promotion with `allow_unreleased_changes` ticked are never published this way, and the run's summary says why, with the tag to give the PSGallery workflow if you want to publish by hand. PSGallery is public, so a private repository publishes only if you also set `-AllowPSGalleryPublishForPrivateRepo $true`.

---

## When no release is needed

Not every merge needs a release. If nothing since the latest version goes in the release notes, such as only `chore` or `test` commits, then `Get-MFProject` and `Invoke-MFPreFlight` say **No release needed**, rather than name a choice, and the pull request's Commit Summary says nothing in the branch reaches the release notes. You can still run one, such as to pick up a change to the build, but nobody reading the notes would see a difference.

The one exception is a series about to be promoted. Promote to Stable rebuilds the last prerelease's commit, so if such commits have landed since, run one more **Next Prerelease** first, and promote that.

---

## Prerelease Version Format

The prerelease counter always has three digits, so the versions sort in the right order as text, as package feeds sort them:

```
1.3.0-prev001
1.3.0-prev002
...
1.3.0-prev010   ← sorts correctly after prev009
```

The label `prev` is lowercase by design - there is a known PSResourceGet bug where uppercase prerelease labels cause incorrect behaviour on some feeds.

See [Module Versioning with SemVer](./Concepts/ModuleVersioning_With_SemVer.md) for the full explanation of the versioning rules and PSGallery constraints.

---

## Updating an older workflow

Projects scaffolded before ModuleForge 1.4.1 have two inputs, `version_type` and `release_type`, and keep them until the workflow is updated. They map to the new choices like this:

| `version_type` | `release_type` | New choice |
| --- | --- | --- |
| `none` | `prerelease` | Next Prerelease |
| `minor` | `prerelease` | New Prerelease Series: minor |
| `major` | `prerelease` | New Prerelease Series: major |
| `patch` | `prerelease` | Next Prerelease, from a stable version |
| `none` | `stable` | Promote to Stable |
| `patch` / `minor` / `major` | `stable` | Stable Release, once uncommented |

To update, follow [Updating Your Workflows and Templates](./tutorials/updating-scaffold.md). `Update-MFProjectTemplate` updates the workflow if you haven't changed it. If you have, such as a `feed_name` default, it keeps yours, and `Update-MFProjectTemplate -WriteNew` writes the new one beside it as a `.new` file, so you can bring your changes across.

---

## Related

- [Making the Most of Releases](./tutorials/releases.md) - what to pick from one run to the next
- [How a Release Is Built](./Concepts/HowAReleaseIsBuilt.md) - the three jobs, and why the package is hashed before it's tested
- [Releasing from a Pull Request](./tutorials/release-handover.md) - decide on the pull request, and the release runs when it merges
- [Commit Prefixes](./commit-prefixes.md) - which prefixes map to which changelog sections and types of change
- [Commit Strategy and PR Process](./Concepts/CommitStrategy_And_PRProcess.md) - how the PR template connects to the Release choice
- [Module Versioning with SemVer](./Concepts/ModuleVersioning_With_SemVer.md) - detailed SemVer rules and PSGallery constraints
