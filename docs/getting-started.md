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
| Pester | 6.0+ |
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

- **`-ProjectRules`** adds ready-made Project Rules, which check your code against your own standards as well as the default lint: Constrained Language Mode, help examples, `+=` on arrays, nested functions, cross-platform code and secrets. See [Project Rules](./Concepts/ProjectRules.md). `Add-MFProjectRules` adds them later.
- **`-AddConventions`** adds `CONVENTIONS.md` and `AGENTS.md`: the project's rules, and facts ModuleForge keeps up to date, for contributors and AI assistants. See [Working with AI](./working-with-ai.md). `Add-MFConventions` adds them later.

Your first release will be `1.0.0-prev001`. To start at another major version, such as `0.0.0-prev001`, add `-StartVersion 0`. Moving a module you already have? See [Bringing an Existing Module to ModuleForge](./tutorials/migrating-existing-module.md).

> **New to it?** `Get-Help New-MFProject -Full` explains every parameter, and on Windows, `Show-Command New-MFProject` shows them in a form, with the mandatory ones marked.

Commit the scaffolding straight to `main`, and push it, before doing anything else - the CI workflows need to exist on the default branch before they can run. It's the only time you commit to `main` directly: from here on, changes go through pull requests.

```powershell
git add .
git commit -m "chore: initialise the ModuleForge project, with its workflows"
git push
```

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
├── scripts/                ← scripts the pipelines run, which you can run locally too
├── buildTest/              ← tests of the published module, for the optional Build Test
├── BuildDependencies.psd1  ← the module versions your pipelines install
├── moduleForgeConfig.xml   ← build and publish configuration
└── .github/workflows/      ← CI/CD workflows (GitHub), or .azuredevops/pipelines/ (Azure DevOps)
```

Optional workflows, such as [Build Test](./tutorials/build-test.md), publishing to PSGallery, and the docs site, are turned on by name: `Add-MFProjectWorkflow -Name BuildTest`. `Get-MFProjectTemplate` shows which you have, and whether each file ModuleForge gave you is up to date. See [Updating Your Workflows and Templates](./tutorials/updating-scaffold.md).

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
        F --> G[Run Build and Release\nby hand]
        G --> H[Module published\nto Artifacts feed]
    end
    H --> B
```

The CI pipelines run automatically on every PR. The **Build and Release** step is triggered manually - you decide when a version is ready to ship and what kind of version bump it gets.

**PSScriptAnalyzer** runs on every PR as a soft gate - it reports findings but does not block a merge. The results are posted as a PR comment, grouped by severity: `Error`, `Warning`, and `Information`. Errors represent genuine problems (undefined variables, syntax issues); Warnings are style and best-practice concerns worth addressing; Information is advisory. The weighting is intentional - not everything flagged demands action, but the highest-severity items are surfaced first so you can prioritise. Treat the report as a code review prompt rather than a hard stop.

The lint workflow also posts a **Commit Summary**: how many of the pull request's commits have each prefix, any with no prefix the project knows, to check, and a preview of the release notes they'll make. The **Pester** comment leads with any failed tests and their errors, with the Expected and But was lines, and its badge is about code coverage.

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

While you work, `Invoke-MFPreFlight -TestScope Changed -Skip Build,BuildTest` is a quicker check: only the tests for the files you've changed, plus lint and Project Rules.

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
Invoke-MFPreFlight
```

It runs each check in a new process, so nothing loaded in your session can change the result. A progress bar shows which check it's on. For a project that has released `1.0.0`, it looks something like this:

```text
Step         Status   Duration Summary
----         ------   -------- -------
ModuleForge  Passed   00:00:00 1.5.0, in the [1.5.0, 2.0.0) BuildDependencies.psd1 pins for CI
Templates    Passed   00:00:00 14 current, 0 changed by you
Commits      Passed   00:00:00 2 commits since it left main, each with a prefix this project knows
Tests        Passed   00:00:09 12 passed, 0 failed, coverage 94%
Lint         Passed   00:00:04 0 errors, 0 warnings, 0 information, in 3 files
ProjectRules Passed   00:00:05 HelpExamples Clean, NestedFunctions Clean
Build        Passed   00:00:03 0.0.0-zprev002
BuildTest    Passed   00:00:03 8 passed, 0 failed, against 0.0.0-zprev002
NextRelease  Passed   00:00:00 New Prerelease Series: minor. 1 new feature since v1.0.0
ReleaseNotes Passed   00:00:00 Prerelease Change Log since v1.0.0: 1 entries
```

Fix anything Failed. Warning and Findings are advice. NextRelease says which **Release** choice to make when you run Build and Release, and ReleaseNotes previews what the notes will say. `Get-MFProject` shows where the project stands in about a second, without running anything.

> Looking for a house style for the code inside your functions? The [PowerShell Style Recommendations](./Concepts/PowerShellStyle.md) page collects a set of optional, non-binding conventions (quoting, collections, function shape, cross-platform habits) you can adopt as a starting point.

### 5. Open a pull request, merge, and release

```powershell
git push -u origin feature/get-greeting
```

Open a pull request on GitHub or Azure DevOps, and fill in its template. The Pester and lint workflows run on it, and post their results as comments. Once they pass, merge it, then run the **Build and Release** workflow by hand, leaving **Release** at **Next Prerelease**. Your module is published to your package feed as `1.0.0-prev001`. The [tutorials](./tutorials/) walk through this with screenshots, and [Making the Most of Releases](./tutorials/releases.md) explains what to choose from then on.

---

## Next Steps

| Goal | Where to go |
| --- | --- |
| Moving a module you already have | [Bringing an Existing Module to ModuleForge](./tutorials/migrating-existing-module.md) |
| Full walkthrough - GitHub setup | [GitHub Getting Started Tutorial](./tutorials/github/github-tutorial-01-getting-started.md) |
| Advanced features - enums, classes, private functions | [AstroCmdlets: An Advanced Tutorial](./tutorials/github/github-tutorial-02-full-ModuleForge-Featureset.md) |
| Azure DevOps setup | [Azure DevOps Tutorial](./tutorials/azureDevOps/azureDevOps-tutorial-01-getting-started.md) |
| Your release rhythm, in practice | [Making the Most of Releases](./tutorials/releases.md) |
| Working with an AI assistant | [Working with AI](./working-with-ai.md) |
| Keeping workflows and scripts up to date | [Updating Your Workflows and Templates](./tutorials/updating-scaffold.md) |
| Choosing version and release options | [Build and Release Guide](./build-and-release.md) |
| Installing from your private feed | [Using Private Package Feeds](./tutorials/private-package-feeds.md) |
| Checking the module you published | [Testing the Published Module](./tutorials/build-test.md) |
| All commit prefixes and their effects | [Commit Prefixes](./commit-prefixes.md) |
| Optional code style conventions | [PowerShell Style Recommendations](./Concepts/PowerShellStyle.md) |
| Full function reference | [Functions](./functions/) |
