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
| Microsoft.PowerShell.PSResourceGet | 1.1.1+ (included with PowerShell 7.4 and newer) |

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

```powershell
# PowerShell 7.4 and newer include PSResourceGet. On anything older, bootstrap it first:
# Install-Module Microsoft.PowerShell.PSResourceGet -Force

Install-PSResource -Name Pester, PSScriptAnalyzer, ModuleForge
```

---

## Scaffold a New Module

From your (already-initialised) git repository root:

```powershell
# Create the folder structure, build config and CI/CD workflows in one step
New-MFProject -ModuleName 'MyModule' -Description 'What my module does' -Scaffold GitHub
```

Use `-Scaffold AzureDevOps` for Azure DevOps pipelines, or `-Scaffold GitHub,AzureDevOps` for both. You can also add the CI scaffold later, or to an existing project, with `Add-MFGithubScaffold` or `Add-MFAzureDevOpsScaffold`.

Two more switches set up the rest in the same step:

- **`-ProjectRules`** adds ready-made Project Rules, which check your code against your own standards as well as the default lint: Constrained Language Mode, help examples, `+=` on arrays, nested functions, cross-platform code and secrets. See [Project Rules](./Concepts/ProjectRules.md). `Add-MFProjectRules` adds them later.
- **`-AddConventions`** adds `CONVENTIONS.md` and `AGENTS.md`: the project's rules, and facts ModuleForge keeps up to date, for contributors and AI assistants. See [Working with AI](./working-with-ai.md). `Add-MFConventions` adds them later.

```powershell
New-MFProject -ModuleName 'MyModule' -Description 'What my module does' -Scaffold GitHub -ProjectRules -AddConventions
```

Commit the scaffolding back to `main` before doing anything else - the CI workflows need to exist on the default branch before they can run.

```
chore: initialise ModuleForge project with scaffolding and workflows
```

---

## What Gets Created

```
MyModule/
├── source/
│   ├── functions/          ← exported functions (.ps1 + .Tests.ps1), or public/
│   ├── private/            ← internal helpers (not exported)
│   ├── classes/            ← PowerShell classes
│   ├── enums/              ← enum definitions
│   ├── validationClasses/  ← custom [ValidateScript] types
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

Each function gets its own file. Each function file gets its own `FunctionName.Tests.ps1` alongside it - Pester picks these up automatically.

Exported functions can go in `source/functions` or `source/public`. The build, tests and checks read both, together if a project has both, so you can rename the folder in one go or move files across gradually. `public` becomes the default for new projects in 1.6. `Update-MFProject -PreferredPublicFolder Public` makes `New-MFFunction` put new functions there now.

---

## Development Workflow

```mermaid
flowchart TD
    A([Start a new module]) --> B[Write your functions]
    B --> C[Run tests locally\nInvoke-Pester]
    C --> D[Commit and open a PR]
    subgraph CI
        D --> E[Pester + PSScriptAnalyzer\nrun automatically]
        E --> F[Review and merge]
    end
    subgraph CD
        F --> G[Trigger Build and Release\nvia GitHub Actions]
        G --> H[Module published\nto Artifacts feed]
    end
    H --> B
```

The CI pipelines run automatically on every PR. The **Build and Release** step is triggered manually - you decide when a version is ready to ship and what kind of version bump it gets.

**PSScriptAnalyzer** runs on every PR as a soft gate - it reports findings but does not block a merge. The results are posted as a PR comment, grouped by severity: `Error`, `Warning`, and `Information`. Errors represent genuine problems (undefined variables, syntax issues); Warnings are style and best-practice concerns worth addressing; Information is advisory. The weighting is intentional - not everything flagged demands action, but the highest-severity items are surfaced first so you can prioritise. Treat the report as a code review prompt rather than a hard stop.

---

## Writing Your First Function

The quickest start is `New-MFFunction`, which makes the function and its test from templates, ready to fill in:

```powershell
New-MFFunction -Name Get-Greeting
```

It puts the function in your exported functions folder, and its test beside it, or in a `tests` folder if you set `Update-MFProject -PreferredTestFileLocation TestsFolder`. `-Type` makes a private function, class, enum or validator instead, in its own folder, and `-Folder` puts it in a subfolder, such as `-Folder reports`. It refuses a name already in your project, and a verb PowerShell doesn't approve, suggesting the nearest approved ones, unless you add `-Force`.

The test it makes finds your project root from wherever it runs, loads the function and anything it depends on by file name, and checks the function came from your file, not an installed copy of the module.

To write them by hand instead, add a `.ps1` file to `source/functions/` and a matching `.Tests.ps1` alongside it:

```powershell
# source/functions/Get-Greeting.ps1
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
# source/functions/Get-Greeting.Tests.ps1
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

**Always run tests locally before committing.** Two options:

Run a specific test file directly with Pester:

```powershell
Invoke-Pester .\source\functions\Get-Greeting.Tests.ps1
```

Or run the full test suite with code coverage - mirrors exactly what the CI pipeline does:

```powershell
.\scripts\Invoke-MFPester.ps1
```

`Invoke-MFPester.ps1` is a standalone script (added to your project by `Add-MFProjectScripts`) that discovers all `*.Tests.ps1` files under `source/functions/`, `source/public/` and `source/private/` (plus a root `tests/` folder if you have one), runs them with code coverage enabled, and reports the results. Use this before opening a PR to confirm you're in the same state the automated pipeline will see. On Constrained Language Mode systems, add `-SkipCodeCoverage` - coverage instrumentation cannot run there.

**Build it and try it**, as a version no release can have, `0.0.0-zprev001` and on, imported into your session:

```powershell
Invoke-MFBuildPreRelease -Import
Get-Greeting -Name 'PowerShell'
```

**Before opening a PR, check everything the pipelines will**, locally, each check in a new process:

```powershell
Invoke-MFPreFlight
```

```text
Step         Status   Summary
----         ------   -------
ModuleForge  Passed   1.5.0, in the [1.5.0, 2.0.0) BuildDependencies.psd1 pins for CI
Templates    Passed   14 current, 0 changed by you
Commits      Passed   2 commits since it left main, each with a prefix this project knows
Tests        Passed   12 passed, 0 failed, coverage 94%
Lint         Passed   0 errors, 0 warnings, 0 information, in 3 files
ProjectRules Passed   HelpExamples Clean, NestedFunctions Clean
Build        Passed   0.0.0-zprev002
BuildTest    Passed   8 passed, 0 failed, against 0.0.0-zprev002
NextRelease  Passed   New Prerelease Series: minor. 1 new feature since v1.0.0
ReleaseNotes Passed   Prerelease Change Log since v1.0.0: 1 entries
```

It also checks your commit subjects will be in the release notes, and says which Release choice to make when you run Build and Release. `Get-MFProject` shows where the project stands in about a second, without running anything.

> Looking for a house style for the code inside your functions? The [PowerShell Style Recommendations](./Concepts/PowerShellStyle.md) page collects a set of optional, non-binding conventions (quoting, collections, function shape, cross-platform habits) you can adopt as a starting point.

Commit with the right prefix so your changelog generates correctly:

```
feat: add Get-Greeting function
test: add Pester tests for Get-Greeting
```

---

## Next Steps

| Goal | Where to go |
| --- | --- |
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
