---
layout: default
title: ModuleForge vs Alternatives
parent: Concepts
nav_order: 1
---
# ModuleForge vs Alternatives

ModuleForge began as an opinionated tool: one layout, one pipeline, few choices. It's better described now as **configurable, on rails**. The route is laid for you, from a source folder to a tested, versioned release. What runs along it is mostly a setting, and the pipeline files are yours to change.

This page says what's fixed, what you can set, and when another tool is the better choice.

---

## What's fixed, what's a setting, and what's yours

| | What | How you change it |
| --- | --- | --- |
| **The rails** | The source layout: one file per function, in `source/public`, `source/private`, `source/classes` and the rest. Versions from git tags, as SemVer. The cycle of prereleases promoted to a stable release. Release notes written from commit prefixes. A person choosing each release | You don't. These are what make one ModuleForge project look like the next |
| **Settings** | Which runners test a pull request. The coverage targets, and whether missing one fails the check. Whether lint and rule findings fail. Which rule sets run. Which branches can release. Whether a stable release goes to PSGallery. Where builds may take modules from. The commit prefixes and their headings. The PowerShell version the module targets | `Update-MFProject`, one parameter each. See [Deciding What a Pull Request Must Pass](../tutorials/pull-request-checks.md) |
| **Optional parts** | Build Test, Docs Update, the PSGallery release, the Release Handover, Project Rules, `CONVENTIONS.md` | `Add-MFProjectWorkflow`, `Add-MFProjectRules`, `Add-MFConventions` |
| **Yours** | Every workflow, pipeline and script. They're copied into your repository, not run from someone else's | Edit them. `Update-MFProjectTemplate` keeps a file you've changed as it is. See [why they're copied](../tutorials/updating-scaffold.md) |

So the defaults get a project running in minutes, and few of them are permanent.

---

## When to choose something else

**You don't use GitHub or Azure DevOps.** ModuleForge scaffolds for those two, and keeps them level with each other. On GitLab, Bitbucket, AppVeyor or AWS CodeBuild, look at [Catesta](https://github.com/techthoughts2/Catesta), which scaffolds test and build integration for all of them, or [Stucco](https://github.com/devblackops/Stucco), a Plaster template that covers AppVeyor, Azure Pipelines and GitLab CI/CD. Support for another platform is open for contribution.

**You're writing DSC resources.** ModuleForge has no support for MOF-based or class-based DSC resources, or composite resources. [Sampler](https://github.com/gaelcolas/Sampler) does, with a template for DSC Community modules, and it's what that community uses.

**You're building a binary module.** Anything that needs `dotnet build` or `msbuild` is outside what ModuleForge does. It builds script modules.

**You must build on Windows PowerShell 5.1.** ModuleForge needs PowerShell 7.6 or newer on the machine that builds. It can build a module that *targets* 5.1, with `-MinimumPsVersion`, and its Compatibility rule set flags syntax 5.1 doesn't have. The scaffolded pipelines run your tests on PowerShell 7, so testing on 5.1 itself means adding a job by hand. Sampler runs on PowerShell 5.x or 7.x.

**You want the version number worked out for you.** ModuleForge suggests a Release choice from your commits, and a person makes it. That's deliberate: prefixes alone could take a module from 1.2.0 to 2.0.0 without anyone meaning to. If you want the version calculated from git history, Sampler uses GitVersion for that.

**You want full control of the pipeline.** There are two ways to get it.

- **From here.** The workflows are files in your repository, so change them: add stages, environments, approval gates. Or skip them, and call ModuleForge from a pipeline of your own. `Build-MFProject` builds the module, `./scripts/Invoke-MFPester.ps1` runs the tests with coverage, `./scripts/Invoke-MFProjectRules.ps1` runs the rules, and `Get-MFGitChangeLog` writes the release notes. They run anywhere PowerShell 7.6 does, including inside an Invoke-Build or psake task.
- **With a tool built for it.** If you'd rather assemble the pipeline from parts:

  | Tool | What it is |
  | --- | --- |
  | [Invoke-Build](https://github.com/nightroman/Invoke-Build) | A build and test automation tool that runs tasks you define in PowerShell scripts |
  | [psake](https://github.com/psake/psake) | A build automation tool written in PowerShell, with the same task model |
  | [ModuleBuilder](https://github.com/PoshCode/ModuleBuilder) | The build step alone: `Build-Module` makes one `.psm1` from a source project with a file per function |
  | [Sampler](https://github.com/gaelcolas/Sampler) | A scaffolding and build framework on Invoke-Build, with a pipeline of tasks you can add to and replace |
  | [Stucco](https://github.com/devblackops/Stucco) | A Plaster template with psake tasks, using PowerShellBuild |
  | [Catesta](https://github.com/techthoughts2/Catesta) | A project generator for modules and SecretManagement vaults, across six CI platforms |

---

## Where ModuleForge is strongest

- **A private feed first.** Every build goes to your project's own feed, GitHub Packages or Azure Artifacts. Publishing to PSGallery is a separate, deliberate step, and it only publishes a module that matches its release's checksums.
- **Security you can read.** Jobs that run your code hold no token worth stealing, and the job that publishes runs none of your code. Releases carry checksums, and each manifest records what the module was built and tested with. It's written down, in the [CI Security Model](./CISecurityModel.md), not implied.
- **The release cycle other languages have.** Pull request checks, release notes from commits, prereleases promoted to stable, pinned dependencies, and a package tested before it's released.
- **GitHub and Azure DevOps, kept level.** The same checks, the same three-job release and the same settings on both, proven on every ModuleForge release.
- **Cross-platform from the start.** Pipelines run on Linux by default, one setting adds Windows and macOS, and a rule set flags code that only works on one platform.
- **Running in minutes.** One command gives a project with its pipelines, tests and rules in place.

---

## How it compares to adjacent tools

### Plaster

Plaster is a template engine. It creates a project's files from a manifest, and stops there.

ModuleForge's scaffold does that job for its own layout, then adds the build, versioning, release notes and pipelines. If you need a scaffold of your own shape, Plaster gives you that freedom, and ModuleForge doesn't.

### Invoke-Build and psake

These are task runners. You define tasks, such as test, build and publish, and wire them together. They can do anything, and you write all of it.

They work with ModuleForge, not only instead of it: call ModuleForge's commands from a task, and keep your own orchestration.

### ModuleBuilder

ModuleBuilder does one step well: it builds a module from source files. Versioning, tests, release notes and pipelines are yours to add. ModuleForge's build does the same step, and brings the rest with it.

### Sampler

Sampler is the fuller framework, well established, and the standard for DSC Community modules. Its pipeline is a set of Invoke-Build tasks you can extend and replace, it calculates versions with GitVersion, and it runs on PowerShell 5.x as well as PowerShell 7.

Choose Sampler for DSC, for a pipeline you want to compose from tasks, or for a team that already knows it. Choose ModuleForge for GitHub and Azure DevOps pipelines that work the same way without assembly, pull request comments for tests, lint and rules, a release that's tested before it's tagged, and a record of what each release was built with.

### Stucco and Catesta

Both scaffold a module project with a build and CI in place, as ModuleForge does, and both reach CI platforms ModuleForge doesn't. If your platform is one of those, start there. What ModuleForge adds, on the two platforms it covers, is the release cycle after the scaffold, and `Update-MFProjectTemplate` to bring a project's pipeline files up to date later.

### Copying from your last project

What many teams do. It works until the copies drift: workflows that differ between projects, version formats that don't match, release notes written by hand, and a pipeline only one person understands.

---

## What ModuleForge gives you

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

## What ModuleForge doesn't do

**It doesn't adapt to another source layout.** Exported functions live in `source/public/`, or `source/functions/` in older projects, private helpers in `source/private/`, and so on. An existing project with a different layout has to be reorganised. [Bringing an Existing Module to ModuleForge](../tutorials/migrating-existing-module.md) shows how.

**It doesn't scaffold for other CI platforms.** GitLab, Bitbucket, Bamboo and TeamCity aren't supported. Its commands still run there, in a pipeline you write.

**It doesn't build binaries or DSC resources.** See [above](#when-to-choose-something-else).

**It doesn't choose the version for you.** It suggests, and a person decides.

**It doesn't measure coverage for classes.** Pester runs against your exported and private functions, and measures coverage across both. Classes, enums and validation classes are tested, but not counted. How you organise and write the tests is up to you.

---

## Configurable, on rails

Most build toolchains lose people at the first step: before you can write a function, you're asked where classes go, what a prerelease is called, and what makes a version major. ModuleForge answers those, the same way in every project, so someone who has seen one ModuleForge module can find their way around any of them. Those answers are the rails.

Everything a team is likely to disagree about, such as how strict the checks are, where releases come from and what gets published, is a setting. And the pipeline is a set of files you own.

If a default doesn't fit:

1. Change the setting, with `Update-MFProject`.
2. Edit the file. It's yours, and an update keeps your change.
3. Raise an issue, or open a pull request, if you think the default should change for everyone.
