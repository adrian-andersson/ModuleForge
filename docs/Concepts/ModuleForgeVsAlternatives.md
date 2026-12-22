---
layout: default
title: ModuleForge vs Alternatives
parent: Concepts
nav_order: 1
---
# ModuleForge vs Alternatives

ModuleForge is opinionated by design. That is its strength in many situations, and a real limitation in others. This page is honest about both.

---

## The Problem It Solves

ModuleForge takes the pile of decisions and plumbing that every module needs (consistent structure, meaningful versioning, automated tests, a working CI/CD pipeline) and makes them once, encoding them into a scaffold that works from day one. That motivation is covered in full on [Why ModuleForge Exists](../why-moduleforge-exists.md); this page focuses on how ModuleForge stacks up against the tools you might otherwise reach for.

---

## How It Compares to Adjacent Tools

### Plaster

Plaster is a scaffolding template engine for PowerShell. It creates a project structure from a manifest file. That is where it stops.

ModuleForge replaces Plaster's scaffolding function and adds module compilation, semantic versioning, changelog automation, and CI/CD pipelines. If you are already using Plaster templates, ModuleForge offers a higher level of abstraction at the cost of less flexibility in the scaffold shape.

### PSake / Invoke-Build

These are task runners. You define tasks (test, build, publish) and wire them together. They are extremely flexible - and require you to write everything yourself.

ModuleForge and PSake/Invoke-Build are not mutually exclusive. You can call ModuleForge functions (`Build-MFProject`, `Resolve-MFModuleCase`) from within a PSake task file or Invoke-Build script, or invoke the standalone `./scripts/Invoke-MFPester.ps1` script for test runs, using ModuleForge as a library rather than as the orchestrator. This is a natural pattern if you already have an established build toolchain.

### Sampler

Sampler is a more comprehensive module build framework, popular in the larger PowerShell community (and used in projects like DSC Community modules). It offers deep configurability, multiple resolvers, and a rich ecosystem of build tasks.

ModuleForge trades that configurability for simplicity. Where Sampler asks you to configure it, ModuleForge makes the decision for you. If you need the flexibility Sampler provides - multiple source paths, complex dependency resolution, pluggable task pipelines - Sampler is the better choice. If you want something running in minutes with no configuration, ModuleForge is.

### Manual (copy-paste from a previous project)

The status quo for many teams. It works until it doesn't - workflow drift between projects, version format inconsistencies, changelogs that require manual maintenance, pipelines that only work on one person's machine.

---

## What ModuleForge Gives You

| Capability | Detail |
| --- | --- |
| **One-command scaffold** | `New-MFProject -Scaffold GitHub,AzureDevOps -ProjectRules -AddConventions` |
| **Templates kept up to date** | `Get-MFProjectTemplate` and `Update-MFProjectTemplate` update the workflows and scripts a project has, keeping your own changes |
| **A local preflight** | `Invoke-MFPreFlight` runs what the pipelines will, before a pull request |
| **Module compilation** | Source folder → single `.psm1` with correct export list |
| **SemVer with PSGallery V1 compatibility** | Zero-padded counters, lowercase prerelease labels, correct ordering |
| **Automated changelog** | Commit prefixes feed `Get-MFGitChangeLog` - no manual release notes |
| **CI/CD with hard-fail tests** | Failing Pester tests fail the pull request, and on GitHub stop Build and Release. Coverage targets, test runners, and whether lint or rule findings fail a check are settings |
| **Ready-made rule sets** | 17 sets of PSScriptAnalyzer rules, for likely bugs, hidden errors, secrets, tests that can't fail and more, reported on every pull request |
| **A package tested before it's released** | Build and Release builds, tests and releases in three jobs. A package that fails its build tests is never tagged or published |
| **A record of what it was built with** | Each package's manifest records its dependencies, with versions, repositories and hashes, and each release has checksums to verify an installed copy against |
| **Dual CI platform** | GitHub Actions and Azure DevOps with feature parity |
| **Prerelease workflow** | Build → validate in feed → promote to stable, rebuilding the tested commit, all via workflow triggers, or from a label on the pull request |
| **PSGallery publish** | One workflow, which publishes only a module that matches its release's checksums, with a version duplicate guard and case resolution |

---

## What ModuleForge Does Not Do

**It is opinionated about structure.** Exported functions live in `source/public/`, or `source/functions/` in older projects, private helpers in `source/private/`, and so on. If you have an existing project with a different layout, ModuleForge's build step won't adapt to it - you would need to reorganise. [Bringing an Existing Module to ModuleForge](../tutorials/migrating-existing-module.md) shows how.

**It targets GitHub and Azure DevOps.** GitLab, Bitbucket, Bamboo, and TeamCity are not currently supported. Contributions are welcome.

**It does not compile binaries.** C# projects, binary modules, or anything requiring `dotnet build` or `msbuild` are outside scope.

**It won't suit deeply customised pipelines.** If your CI/CD has ten stages, several deployment environments and custom approval gates, the scaffolded workflows will feel too simple to build on. They test on Linux, Windows and macOS when you ask, and they separate building from releasing, but they are a starting point, not an enterprise pipeline framework.

**It makes the test scope decision for you.** Pester runs against both your exported functions (`source/public`, or `source/functions` in older projects) and your private functions (`source/private`), and measures coverage across both; classes, enums, and validation classes are excluded. If you want a separate home for integration tests, a root-level `tests` folder is auto-detected. What is fixed is *which* code is covered - you are still free to organise and write your tests however you like within that.

---

## The "Fixed Defaults Are a Feature" Philosophy

ModuleForge's opinionated defaults exist because the alternative - asking you to configure everything - is where most build toolchains lose people. The questions above (where do classes go? what is the prerelease format? what increments major vs minor?) all have defensible answers that most PowerShell projects can live with. ModuleForge just answers them for you.

If you hit a case where the defaults don't fit, you have two options:
1. Edit the scaffolded files directly - they are yours
2. Raise an issue or open a PR if you think the default should change for everyone

The goal is not a tool that fits every situation perfectly. It is a tool that fits most situations immediately, with minimal friction.
