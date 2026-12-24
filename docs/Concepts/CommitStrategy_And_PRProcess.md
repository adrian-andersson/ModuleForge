---
layout: default
title: Commit Strategy and PR Process
parent: Concepts
nav_order: 2
---
# Commit Strategy and PR Process

This page describes the commit message conventions and pull request process used by ModuleForge, and how the two work together to drive automated changelog generation and semantic versioning.

## Commit Prefixes

Commit messages follow a prefix convention that categorises each change. The prefix is parsed by `Get-MFGitChangeLog` to automatically generate release notes.

| Prefix | Changelog Section | Notes |
| --- | --- | --- |
| `feat:` | New Features | A new function or capability |
| `fix:` | Bug Fixes | A bug fix |
| `docs:` | Documentation Changes | Documentation only changes |
| `refactor:` | Code Rewrite/Refactor | Code change that neither fixes a bug nor adds a feature |
| `perf:` | Performance Improvements | A code change that improves performance |
| `chore:` | *(not in default changelog)* | Tooling or housekeeping work |
| `ci:` | *(not in default changelog)* | Workflows and pipelines |
| `test:` | *(not in default changelog)* | Adding or updating tests only |

`chore`, `ci` and `test` are intentionally excluded from the default changelog output. To list them, or leave others out, change the project's prefixes with `Update-MFProject -ChangeLogTypes`, such as `@{ ci = $true }`. Release notes and the docs changelog both follow it, with no change to the workflows. See [Commit Prefixes](../commit-prefixes.md#choosing-the-prefixes-for-your-project).

### Format

```
<prefix>(<scope>)!: <what the change does, as it will read in the release notes>
```

The scope, usually the function's name, and the `!` for a breaking change, are optional. Example:

```
feat(Build-MFProject): reports any source file that isn't valid PowerShell, naming the file and line
```

The subject is the line in the release notes, so describe the result, in 120 characters or fewer, and keep the detail for the body. See [Commit Prefixes](../commit-prefixes.md#commit-format).

### Checking before you push

`Test-MFCommitMessage` says what the release notes will do with a subject, before the commit exists:

```powershell
Test-MFCommitMessage 'feat(Get-Thing): adds -Force'
```

From ModuleForge 1.6, it checks a whole branch at once, which is the thing to run before opening a pull request:

```powershell
Test-MFCommitMessage -Range main..HEAD
```

Each commit gets an `Outcome`: listed, and under which heading, or left out, and why. It also gives a `Suggestion` when a prefix looks wrong. The most useful one is a `fix:` to code that no release has had yet. Nobody reading the notes ever had the bug, so the fix belongs to the `feat:` that adds the code, and a separate "Bug Fixes" line would describe repairing something they never saw.

## PR Process

### Branch Strategy

A branch should be created for each change. This ensures the automation tests trigger appropriately and changes can be reviewed in isolation before merging.

The specific branching model you adopt - GitFlow, GitHub Flow, trunk-based, or your own - is up to you and your team. Some useful references:

- [A Successful Git Branching Model (GitFlow)](https://nvie.com/posts/a-successful-git-branching-model/) - Vincent Driessen's original GitFlow post
- [GitHub Flow](https://docs.github.com/en/get-started/using-github/github-flow) - GitHub's lightweight, branch-per-feature approach
- [Comparing Workflows](https://www.atlassian.com/git/tutorials/comparing-workflows) - Atlassian's overview of common strategies and their trade-offs

### The pull request template

When ModuleForge scaffolds a new project, it adds a short pull request template. It has two sections, which ask only for what a person knows and the tools don't:

1. **Notes for reviewers** - anything the commits don't say: why, context, how it was tested, where to look closely, and any issue or work item it relates to. What changed belongs in the commit messages.
2. **Type of change** - every type of change it contains.

That's all. Since ModuleForge 1.5.2 it has no checklist and no Release section, as the pull request's comments answer both better than a tick can. The Pester, lint and Project Rules comments say whether the tests, coverage and rules pass. The **Commit Summary** says which Release choice the changes call for, counted from every commit since the last stable release, not from memory.

### Type of Change

**Tick all that apply**: a pull request with a feature and a bug fix ticks both. Then check the Commit Summary's table agrees with your ticks: a breaking change committed as `fix:` won't reach Breaking Changes in the release notes. Each box in the template has a short description beside it, so there's nothing to look up. In more detail:

| Type | Examples | Usually means |
| --- | --- | --- |
| 🔴 **Breaking** (rare) | A mandatory parameter added; a parameter renamed or removed without an alias, including one that takes pipeline input; validation that rejects input that used to work; a changed default value; output changed in a way likely to break piping | **New Prerelease Series: major** |
| 🟡 **Feature** | New functions; new optional parameters, or a parameter renamed with an alias kept; validation that accepts more; additions to function output | **New Prerelease Series: minor** |
| 🟢 **Fix** | Bug fixes; additions or changes to the Error, Warning, Information or Verbose streams; performance improvements, or refactoring that doesn't change behaviour | **Next Prerelease** |
| ⚪ **Non-module change** | Help, README or other documentation; CI/CD workflows; tests | **Next Prerelease**, or no build |

Your commit prefixes should agree with the types you tick: `feat:` for a feature; `fix:`, `refactor:` or `perf:` for a fix; `docs:`, `chore:`, `ci:` or `test:` for a non-module change; and `!` on any of them for a breaking change. `Get-MFGitPrefixHelp` shows the type of change for every prefix.

See [Module Versioning with SemVer](./ModuleVersioning_With_SemVer.md) for a full breakdown of how version increments are applied.

### The Release choice

The Commit Summary comment names the Release choice, in the Build and Release form's own words, so whoever runs the build can pick the matching one:

- **Next Prerelease** - most pull requests: fixes, docs, CI, or more work on the current series
- **New Prerelease Series: minor** or **major** - only the *first* feature or breaking change since the last stable release. Later ones in the same series are Next Prerelease
- **Nothing for this branch** - none of its commits reach the release notes, so there's nothing to release
- **Promote to Stable** comes after a prerelease, never straight from a pull request. Since ModuleForge 1.5, Promote to Stable releases exactly what the last prerelease tested, and stops if anything was merged after it. So after the last pull request of a series merges, run **Next Prerelease**, test it, then **Promote to Stable**

A recommendation isn't an instruction to build. Several pull requests can merge before one build, and often should: see [Not every merge needs a build](../tutorials/releases.md#not-every-merge-needs-a-build).

### Prefer the detailed template?

Projects scaffolded before ModuleForge 1.4.1 had a longer template, with a checkbox for each kind of change. To use it instead, run `Add-MFProjectWorkflow -Name DetailedPullRequestTemplate`, and `Add-MFProjectWorkflow -Name PullRequestTemplate` to go back to the short one. Either swaps an unchanged template, and leaves one you've edited alone, unless you add `-Force`.

### How It Connects

The commit prefix convention and the pull request template work together:

1. Commit prefixes feed `Get-MFGitChangeLog`, which generates the release notes automatically
2. The types of change on the pull request record what its author meant it to be, for the reviewer to check against the Commit Summary
3. The lint workflow posts a **Commit Summary** on the pull request: how many commits have each prefix, any with no prefix the project knows, to check, the Release choice they call for, and a preview of their release notes. It's advisory, like the lint, and updates with each push on GitHub. When nothing in the branch reaches the release notes, it says so, and recommends no release for the branch

This means a well-prefixed commit history produces accurate, zero-effort release notes on every tag.

### Deciding on the pull request

The Commit Summary already works out the Release choice. The optional **Release Handover** lets a reviewer act on it there and then. It posts a release comment on the pull request, and someone with write access says yes by adding the `release` label or a 🚀 to that comment. When the pull request merges, Build and Release starts by itself, with the choice the Commit Summary recommends.

It only ever runs a prerelease. Promote to Stable stays a decision someone makes by hand. See [Releasing from a Pull Request](../tutorials/release-handover.md).

## Triggering a Release

The build and release pipeline is triggered manually via GitHub Actions (`workflow_dispatch`), or by running the pipeline in Azure DevOps, unless the Release Handover started it for you. The form asks one key question, **Release**, and its choices are the ones in the pull request template:

| Choice | When |
| --- | --- |
| **Next Prerelease** *(default)* | Most runs. Continues the current series (`1.3.0-prev001 → 1.3.0-prev002`), or after a stable release starts a patch series (`1.3.0 → 1.3.1-prev001`) |
| **New Prerelease Series: minor** / **major** | The first feature or breaking change since the last stable release |
| **Promote to Stable** | Once the last prerelease is tested, with nothing merged since. It rebuilds that prerelease's commit as the stable version |

If the PR template was filled out, the right choice is already ticked on the merged pull request. If you merged several pull requests since the last build, use the highest-impact choice among them. See the [Build and Release Guide](../build-and-release.md) for every choice.

Before the build proceeds, Build and Release checks Pester passed on what it's releasing: the merged pull request's last commit, or the commit itself. From 1.7, it checks Lint and Project Rules too, when the settings say their findings fail the check. This acts as a safety gate - a build cannot be triggered against code that has not passed automated tests. Azure DevOps does this from 1.7. Before that, a branch policy requiring the Pester pipeline does the job. On both, a project can also limit which branches may release, with `Update-MFProject -LimitReleasesToBranches`. See [Before You Trigger](../build-and-release.md#before-you-trigger).

