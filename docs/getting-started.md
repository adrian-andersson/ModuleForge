---
layout: default
title: Getting Started
nav_order: 3
---

# Getting Started with ModuleForge

ModuleForge scaffolds a production-ready PowerShell module structure - including CI/CD pipelines, Pester test stubs, and semantic versioning - so you can focus on writing functions rather than plumbing.

---

## Prerequisites

### Local tools

| Requirement | Minimum Version |
| --- | --- |
| PowerShell | 7.6+ (the current LTS) |
| Git | Any recent version |
| Pester | 6.3+ |
| PSScriptAnalyzer | 1.25+ |
| Microsoft.PowerShell.PSResourceGet | 1.1.1+ (included with PowerShell 7.6) |

PowerShell 7.6 is only needed to build: the module you make can support Windows PowerShell 5.1. See [the FAQ](./faq.md#my-module-still-supports-windows-powershell-51).

Your pipelines don't depend on what you have installed locally: they install the versions pinned in your project's `BuildDependencies.psd1`. See [Build Dependencies](./Concepts/BuildDependencies.md).

A terminal and any text editor will do, but VSCode is assumed in the step-by-step tutorials.

### Platform account (pick one)

| Platform | What you need |
| --- | --- |
| **GitHub** | A GitHub account and a repository (public or private) |
| **Azure DevOps** | An Azure DevOps organisation and project, with an Artifacts feed and build service permissions configured - see [Azure DevOps Prerequisites](./tutorials/azureDevOps/azureDevOps-preRequisites.md) |

> **Runner / agent setup**
>
> **GitHub Actions** - the scaffolded workflows use `ubuntu-latest` (GitHub-hosted runners). No setup is required for most cases. If you need Windows-specific behaviour or a private network, configure a [self-hosted runner](https://docs.github.com/en/actions/hosting-your-own-runners/managing-self-hosted-runners/about-self-hosted-runners) and update the `runs-on:` value in the generated workflow files.
>
> **Azure DevOps** - the scaffolded pipelines also target `ubuntu-latest`. If your organisation does not have Microsoft-hosted agents enabled, or you need a specific environment, you will need to provision a [self-hosted agent](https://learn.microsoft.com/en-us/azure/devops/pipelines/agents/agents) and update the `pool:` in the generated pipeline YAML.

---

## Install ModuleForge

PowerShell 7.6 includes PSResourceGet, so `Install-PSResource` is ready to use:

```powershell
Install-PSResource -Name Pester, PSScriptAnalyzer, ModuleForge
```

---

## Scaffold a New Module

First, create an empty repository on GitHub or Azure DevOps, with a README so it has a `main` branch, and clone it. Then, from the cloned folder, run **one** of these:

```powershell
# The folder structure, build config and GitHub Actions workflows
New-MFProject -ModuleName 'MyModule' -Description 'What my module does' -Scaffold GitHub

# Or the same, plus the optional extras below. Recommended
New-MFProject -ModuleName 'MyModule' -Description 'What my module does' -Scaffold GitHub -ProjectRules -AddConventions
```

Use `-Scaffold AzureDevOps` for Azure DevOps pipelines, or `-Scaffold GitHub,AzureDevOps` for both. You can also add the CI scaffold later, or to an existing project, with `Add-MFGithubScaffold` or `Add-MFAzureDevOpsScaffold`.

The two optional switches:

- **`-ProjectRules`** adds 16 of ModuleForge's 17 ready-made rule sets, all but CLM, which check what the default lint doesn't: secrets in the code, errors that never reach their `catch`, tests that can't fail, help that's out of date, and more. See [Project Rules](./Concepts/ProjectRules.md), and [Project Rule Sets](./Concepts/ProjectRuleSets.md) for what each one checks. `Add-MFProjectRules` adds them later, all or some.
- **`-AddConventions`** adds `CONVENTIONS.md` and `AGENTS.md`: the project's rules, and facts ModuleForge keeps up to date, for contributors and AI assistants. See [Working with AI](./working-with-ai.md). `Add-MFConventions` adds them later.

Your first release will be `1.0.0-prev001`. To start at another major version, such as `0.0.0-prev001`, add `-StartVersion 0`. Moving a module you already have? See [Bringing an Existing Module to ModuleForge](./tutorials/migrating-existing-module.md).

> **New to it?** `Get-Help New-MFProject -Full` explains every parameter, and on Windows, `Show-Command New-MFProject` shows them in a form, with the mandatory ones marked.

Get the scaffolding onto `main` before doing anything else, as everything after it builds on it. Commit it straight to `main`, as below, or put it on a branch and merge a pull request. Either way is fine, and from here on, changes go through pull requests.

```powershell
git add .
git commit -m "chore: initialise the ModuleForge project, with its workflows"
git push
```

> **Using a pull request on GitHub?** Its Pester and lint checks fail, as they read their settings from `main`, which doesn't have them yet. That's expected, this once: merge it anyway. See [the FAQ](./faq.md#the-pull-request-that-adds-moduleforge-fails-its-checks).

---

## What Gets Created

```
MyModule/
├── source/
│   ├── public/             ← exported functions (.ps1 + .Tests.ps1)
│   ├── private/            ← internal helpers (not exported)
│   ├── classes/            ← PowerShell classes
│   ├── enums/              ← enum definitions
│   ├── validationClasses/  ← custom validation attributes for parameters
│   ├── resource/           ← non-code files bundled with the module
│   └── about/en-US/        ← about topics, about_*.help.txt, which Get-Help finds
├── scripts/                ← scripts you and the pipelines run. Each folder in it is only for the pipelines
├── buildTest/              ← tests of the built package, which Build and Release runs before it releases
├── BuildDependencies.psd1  ← the module versions your pipelines install
├── BuildRepositories.psd1  ← where builds may take modules from
├── moduleForgeConfig.xml   ← build and publish configuration
└── .github/workflows/      ← CI/CD workflows (GitHub), or .azuredevops/pipelines/ (Azure DevOps)
```

Commit all of it, `scripts/` included, as the pipelines run from what's in the repository. [The Files ModuleForge Puts in Your Repository](./Concepts/FilesInYourRepository.md) says what each one is for.

Optional workflows are turned on by name, such as `Add-MFProjectWorkflow -Name BuildTest`:

| Name | Adds |
| --- | --- |
| `BuildTest` | [Tests the published module](./tutorials/build-test.md), installed from your feed, after each release |
| `ProjectRules` | The [Project Rules](./Concepts/ProjectRules.md) check on pull requests. `Add-MFProjectRules` turns it on for you |
| `ReleaseHandover` | [Releasing from a pull request](./tutorials/release-handover.md): decide on the pull request, and Build and Release runs when it merges. A new project's scaffold already has it, and it releases nothing until someone asks |
| `PSGalleryRelease` | [Publishing to PSGallery](./tutorials/github/psGallery-Release-Workflow.md). GitHub only |
| `DocsUpdate` | [A documentation site](./tutorials/github/github-tutorial-04-documentation-site.md), generated from your help. GitHub only |

Signing isn't one of these. It's a setting, `Update-MFProject -ReleaseBehaviour SimpleSign`, and most projects don't need it: see [Signing Your Releases](./tutorials/signing-releases.md).

`Get-MFProjectTemplate` shows which you have, and whether each file ModuleForge gave you is up to date. See [Updating Your Workflows and Templates](./tutorials/updating-scaffold.md).

**About topics:** a file such as `source/about/en-US/about_MyModule.help.txt` ships with the module, and `Get-Help about_MyModule` shows it, under any language PowerShell runs in. It's a good place for how the module's commands fit together.

Each function gets its own file, named after it, and its own `FunctionName.Tests.ps1` alongside it - Pester picks these up automatically.

Exported functions go in `source/public`. Projects made before ModuleForge 1.5 use `source/functions`, which still works: the build, tests and checks read both, together if a project has both, so you can rename the folder in one go or move files across gradually. In an older project, `Update-MFProject -PreferredPublicFolder Public` makes `New-MFFunction` put new functions in `public`.

---

## Development Workflow

```mermaid
flowchart TD
    A([Start a new module]) --> B[Write your functions]
    B --> C[Check it locally\nInvoke-MFPreFlight]
    C --> D[Commit and open a PR]
    subgraph CI
        D --> E[Pester + PSScriptAnalyzer\nrun automatically]
        E --> F[Review and merge]
    end
    subgraph CD
        F --> G[Run Build and Release]
        G --> G1[Build the package]
        G1 --> G2[Test the package]
        G2 --> H[Release: tag and publish\nto your package feed]
    end
    H --> B
```

The CI pipelines run automatically on every PR. **Build and Release** is started by hand - you decide when a version is ready to ship and what kind of version bump it gets. It builds the package, tests that package on a fresh machine, and only then tags and publishes it.

**Pester** runs your tests on every PR, and a failing test fails the check. In a new project, so does code coverage below 75%, in total or in any one file. The comment leads with any failed tests and their errors, with the Expected and But was lines, and its badge is about code coverage.

**PSScriptAnalyzer** runs on every PR as a soft gate - it reports findings but does not block a merge. The results are posted as a PR comment, grouped by severity: `Error`, `Warning`, and `Information`. Errors represent genuine problems (undefined variables, syntax issues); Warnings are style and best-practice concerns worth addressing; Information is advisory. The weighting is intentional - not everything flagged demands action, but the highest-severity items are surfaced first so you can prioritise. Treat the report as a code review prompt rather than a hard stop.

The lint workflow also posts a **Commit Summary**: how many of the pull request's commits have each prefix, any with no prefix the project knows, to check, the Release choice they call for, and a preview of the release notes they'll make.

Which of these fail a pull request is yours to set: the coverage targets, whether lint findings fail, and which Project Rules do. See [Deciding What a Pull Request Must Pass](./tutorials/pull-request-checks.md).

---

## Writing Your First Function

Start each change on its own branch, so it reaches `main` through a pull request, where the tests run:

```powershell
git switch -c feature/get-greeting
```

The quickest start is `New-MFFunction`, which makes the function and its test from templates, ready to fill in:

```powershell
New-MFFunction -Name Get-Greeting
```

It puts the function in your exported functions folder, and its test beside it, or in a `tests` folder if you set `Update-MFProject -PreferredTestFileLocation TestsFolder`. `-Type` makes a private function, class, enum or validator instead, in its own folder, and `-Folder` puts it in a subfolder, such as `-Folder reports`. It refuses a name already in your project, and a verb PowerShell doesn't approve, suggesting the nearest approved ones, unless you add `-Force`. `-Only Function` makes just the function, and `-Only Test` just the test, for a file you already have, with the files it depends on filled in.

The test it makes finds your project root from wherever it runs, loads the function and anything it depends on by file name, and checks the function came from your file, not an installed copy of the module.

To write them by hand instead, add a `.ps1` file to `source/public/` and a matching `.Tests.ps1` alongside it:

```powershell
# source/public/Get-Greeting.ps1
function Get-Greeting {
    <#
        .SYNOPSIS
            Returns a greeting string.
        .EXAMPLE
            Get-Greeting -Name 'World'
    #>
    [CmdletBinding()]
    param(
        [string]$Name = 'World'
    )
    process {
        "Hello, $Name!"
    }
}
```

```powershell
# source/public/Get-Greeting.Tests.ps1
BeforeAll {
    . $PSCommandPath.Replace('.Tests.ps1', '.ps1')
}

Describe 'Get-Greeting' {
    It 'returns the default greeting' {
        Get-Greeting | Should -Be 'Hello, World!'
    }
    It 'uses the provided name' {
        Get-Greeting -Name 'PowerShell' | Should -Be 'Hello, PowerShell!'
    }
}
```

### 1. Run the tests

Run one test file directly with Pester:

```powershell
Invoke-Pester ./source/public/Get-Greeting.Tests.ps1
```

Or every test, with code coverage, exactly as the pull request pipeline does:

```powershell
./scripts/Invoke-MFPester.ps1
```

The scaffold added `scripts/Invoke-MFPester.ps1` to your project. It finds every `*.Tests.ps1` under `source/` (plus a root `tests/` folder if you have one) and runs them with coverage. On Constrained Language Mode systems, add `-SkipCodeCoverage`, as coverage can't be measured there.

While you work, `Invoke-MFPreFlight -TestScope Affected -Skip Build,BuildTest` is a quicker check: only the tests for the files you've changed and for everything that uses them, plus lint and Project Rules.

### 2. Try it

Build the module and import it into your session, to use it as someone who installs it would. It's built as `0.0.0-zprev001`, then `zprev002` and on, a version no release can have:

```powershell
Invoke-MFBuildPreRelease -Import
Get-Greeting -Name 'PowerShell'
```

### 3. Commit

Commit the function and its test together, with a prefix, so your release notes write themselves:

```powershell
git add source/public
git commit -m "feat(Get-Greeting): greets someone by name, or the world"
```

`feat` means a new feature, and the function's name in brackets groups the change under it in the notes. The rest of the subject is the line your release notes will show, so describe what the change does for someone using the module. [Commit Prefixes](./commit-prefixes.md) lists them all, as does `Get-MFGitPrefixHelp`.

### 4. Check everything the pipelines will

```powershell
Invoke-MFPreFlight -Snapshot
```

It runs each check in a new process, so nothing loaded in your session can change the result. With `-Snapshot` it checks a copy of your project, so you can keep working while it runs. A progress bar shows which check it's on. For a project that has released `1.0.0`, it looks something like this:

```text
Step         Status   Duration Summary
----         ------   -------- -------
Snapshot     Passed   00:00:01 Checking a snapshot of 4c1e2ab on feature/get-greeting, with 0 uncommitted files copied and 0 removed
ModuleForge  Passed   00:00:00 1.6.0, in BuildDependencies.psd1's [1.6.0, 2.0.0) pin for CI. PSGallery has nothing newer
Templates    Passed   00:00:00 14 current, 0 changed by you
Commits      Passed   00:00:00 2 commits since it left main, each with a prefix this project knows
Tests        Passed   00:00:09 12 passed, 0 failed, coverage 94% against 75%. Files average 94%, 0 below 75%
Lint         Passed   00:00:04 0 errors, 0 warnings, 0 information, in 3 files
ProjectRules Passed   00:00:05 HelpExamples Clean, NestedFunctions Clean
Exceptions   Passed   00:00:01 No new suppressions, skipped tests or loosened checks since it left main
Audit        Passed   00:00:01 Nothing left out of the build, every file has a test, every private function is called, and every command called is provided
Build        Passed   00:00:03 0.0.0-zprev002
BuildTest    Passed   00:00:03 8 passed, 0 failed, against 0.0.0-zprev002
NextRelease  Passed   00:00:00 New Prerelease Series: minor. 1 new feature since v1.0.0
ReleaseNotes Passed   00:00:00 Prerelease Change Log since v1.0.0: 1 entries
```

Fix anything **Failed**: the pull request's check would fail too. **Findings** and **Warning** are things to read and decide on. NextRelease says which **Release** choice to make when you run Build and Release, and ReleaseNotes previews what the notes will say. [Checking Your Work with Preflight](./tutorials/preflight.md) explains each check. `Get-MFProject` shows where the project stands in about a second, without running anything.

> Looking for a house style for the code inside your functions? The [PowerShell Style Recommendations](./Concepts/PowerShellStyle.md) page collects a set of optional, non-binding conventions (quoting, collections, function shape, cross-platform habits) you can adopt as a starting point.

### 5. Open a pull request, merge, and release

```powershell
git push -u origin feature/get-greeting
```

Open a pull request on GitHub or Azure DevOps, and fill in its template. The Pester and lint workflows run on it, and post their results as comments. Once they pass, merge it, then run the **Build and Release** workflow by hand, leaving **Release** at **Next Prerelease**.

The run has three jobs. **Build** makes the package. **Test** installs that package on a fresh machine and runs your `buildTest/` tests against it. **Release** tags the commit and publishes, once the tests pass. Your module is then on your package feed as `1.0.0-prev001`.

The [tutorials](./tutorials/) walk through this with screenshots, and [Making the Most of Releases](./tutorials/releases.md) explains what to choose from then on.

---

## Next Steps

| Goal | Where to go |
| --- | --- |
| Moving a module you already have | [Bringing an Existing Module to ModuleForge](./tutorials/migrating-existing-module.md) |
| Full walkthrough - GitHub setup | [GitHub Getting Started Tutorial](./tutorials/github/github-tutorial-01-getting-started.md) |
| Advanced features - enums, classes, private functions | [AstroCmdlets: An Advanced Tutorial](./tutorials/github/github-tutorial-02-full-ModuleForge-Featureset.md) |
| Azure DevOps setup | [Azure DevOps Tutorial](./tutorials/azureDevOps/azureDevOps-tutorial-01-getting-started.md) |
| Your release rhythm, in practice | [Making the Most of Releases](./tutorials/releases.md) |
| Checking a change before a pull request | [Checking Your Work with Preflight](./tutorials/preflight.md) |
| Choosing what fails a pull request | [Deciding What a Pull Request Must Pass](./tutorials/pull-request-checks.md) |
| Releasing when a pull request merges | [Releasing from a Pull Request](./tutorials/release-handover.md) |
| What happens inside a release | [How a Release Is Built](./Concepts/HowAReleaseIsBuilt.md) |
| Working with an AI assistant | [Working with AI](./working-with-ai.md) |
| Keeping workflows and scripts up to date | [Updating Your Workflows and Templates](./tutorials/updating-scaffold.md) |
| Choosing version and release options | [Build and Release Guide](./build-and-release.md) |
| Installing from your private feed | [Using Private Package Feeds](./tutorials/private-package-feeds.md) |
| Checking the module you published | [Testing the Published Module](./tutorials/build-test.md) |
| All commit prefixes and their effects | [Commit Prefixes](./commit-prefixes.md) |
| Optional code style conventions | [PowerShell Style Recommendations](./Concepts/PowerShellStyle.md) |
| Full function reference | [Functions](./functions/) |
