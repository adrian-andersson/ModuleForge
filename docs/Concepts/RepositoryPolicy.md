---
layout: default
title: Where Builds Take Modules From
parent: Concepts
nav_order: 7.5
---

# Where Builds Take Modules From

[`BuildDependencies.psd1`](./BuildDependencies.md) says which version of each module a build uses, and which repository it comes from. From ModuleForge 1.6, a second file, `BuildRepositories.psd1`, sets the rule those entries must follow: the **repository policy**. And Build and Release no longer installs dependencies onto the runner. It **saves** them into a folder made for the run, so nothing already on the machine can stand in for one.

This page covers both.

---

## The problem

PSGallery is public, and anyone can publish to it. For most projects that's fine. For some it isn't: a team that must build only from modules it has vetted, or an organization that mirrors what it trusts into its own feed.

Before 1.6, nothing stopped a build from quietly taking a module from somewhere else. A dependency with no `repository` was looked up in every registered repository. A dependency of a dependency came from wherever PSResourceGet found it first. And a hosted runner comes with modules already installed, which a build could import without anyone having chosen them.

---

## The repository policy

New projects get `BuildRepositories.psd1` at their root:

```powershell
@{
    Policy = 'Default'
    Feeds  = @()
}
```

| Policy | The build tools | Everything else |
| --- | --- | --- |
| `Default` | PSGallery, MAR or a declared feed | PSGallery, MAR or a declared feed |
| `SemiStrict` | May come from PSGallery, so a hosted runner builds with no setup | MAR or a declared feed. Never PSGallery |
| `Strict` | A declared feed, or already on the runner. Never PSGallery | MAR or a declared feed. Never PSGallery |

MAR is the Microsoft Artifact Registry, where Microsoft publishes its own PowerShell modules. The **build tools** are ModuleForge, Pester, PSScriptAnalyzer, Microsoft.PowerShell.PlatyPS, Microsoft.PowerShell.SecretManagement and Microsoft.PowerShell.PSResourceGet. Everything else is what your module depends on, or what its tests load.

A project without the file has the `Default` policy, and builds as it always has.

### What the policy does on a runner

On a GitHub Actions or Azure Pipelines runner, Build and Release's build and test jobs start with the bootstrap, `scripts/Install-MFBuildDependencies.ps1 -Bootstrap`. It installs the build tools, then applies the policy:

- **`SemiStrict`**: once the build tools are installed, PSGallery is unregistered, so nothing later in the job can fall back to it.
- **`Strict`**: PSGallery is unregistered before anything is installed. A build tool your feeds don't hold must already be on the runner.
- Under either, a repository called PSGallery or MAR that isn't the real one stops the install. Under `Default` it's a warning.

The pull request workflows, Pester, lint and Project Rules, install what they need as they did before. Every install checks the two files against the policy's rules first, so a dependency that breaks them stops those workflows too.

On your own machine, nothing is registered or unregistered. The two files are still checked.

### What breaks the rules

`scripts/Get-MFBuildRepository.ps1` reads both files and names every problem. Under `SemiStrict` or `Strict`, each of these stops the build before anything installs:

- a dependency that names no repository
- a dependency that names a repository the file doesn't declare
- PSGallery for anything but a build tool, and under `Strict`, for a build tool too

Under any policy, so does a misspelt key, a feed named twice, a feed called PSGallery or MAR, or a feed whose address isn't plain HTTPS. A misspelling is never silently ignored.

See what applies to a project, without building:

```powershell
(Get-MFProject).Repositories
(Get-MFProject).Dependencies | Format-Table Name, Version, Repository, Status
```

`Repositories` gives the policy, the feeds and any problems. `Dependencies` gives each pinned module, where it comes from, whether it's a build tool, and whether this machine has it, as its `Status`: `Installed`, `OutsideRange`, `Missing` or `Unknown`.

---

## Declaring a feed

A feed beyond PSGallery and MAR is declared in `Feeds`, and `BuildDependencies.psd1` then refers to it by name:

```powershell
@{
    Policy = 'SemiStrict'
    Feeds  = @(
        @{ Name = 'Community'; Uri = 'https://feeds.example.org/powershell/v3/index.json' }
        @{ Name = 'Vetted'; Uri = 'https://registry.example.org'; Type = 'ContainerRegistry'; Priority = 20 }
    )
}
```

| Key | Is |
| --- | --- |
| `Name` | The repository name `BuildDependencies.psd1` refers to. `PSGallery` and `MAR` are taken |
| `Uri` | Where it is. HTTPS, with no user name, password or query string |
| `Type` | `NuGet`, the default, or `ContainerRegistry` |
| `Priority` | A whole number from 0 to 100, where lower wins. 30 by default, ahead of MAR at 40 and PSGallery at 50. Every dependency names its repository, so this only decides a lookup that names none |

On a runner, a declared feed is registered when it's missing. One already registered under the same name at another address stops the install.

> **Only feeds that need no sign-in, for now.** No secret, user name or tenant belongs in this file, and a feed with a `Credential` is reported as a problem. A feed that needs a sign-in is still registered by a step of your own, as [Using Private Package Feeds](../tutorials/private-package-feeds.md) shows, which works under the `Default` policy. Declared feeds with a sign-in are planned for a later release.

---

## Saved, not installed

Build and Release doesn't install your module's dependencies onto the runner. It saves them:

```powershell
./scripts/Install-MFBuildDependencies.ps1 -SavePath $env:RUNNER_TEMP/mfModules
```

Every module `BuildDependencies.psd1` lists, apart from the build tools, is saved into that folder with `Save-PSResource`, at the version it pins and from the repository it names. The folder then goes first on `PSModulePath`, so the build and the build tests import what was saved.

Then it checks where each module really came from. Any of these stops the run, naming the module:

- a listed module that came from another repository than its entry names
- a dependency of a module that came from another repository than that module
- a module in the folder that nothing lists and nothing needs

So a hosted runner's preinstalled modules can't take a pinned module's place, and a dependency of a dependency can't arrive from a repository you didn't choose.

What was saved is written to a build setup file, `mfBuildSetup.json`: each module's version, repository and hashes, and what it depends on. That file becomes [the record in the manifest](./DependencyRecord.md).

---

## Saving dependencies on your own machine

[`Install-MFProjectDependency`](../functions/Install-MFProjectDependency.md) does the same on your machine, by running the script the pipelines run:

```powershell
Install-MFProjectDependency
```

```text
SavePath              : C:\Users\me\AppData\Local\Temp\ModuleForge\dependencies\MyModule-3f2a1b9c
SetupFile             : C:\Users\me\AppData\Local\Temp\ModuleForge\dependencies\MyModule-3f2a1b9c\mfBuildSetup.json
Policy                : Default
Modules               : {@{Name=ImportExcel; Version=7.8.10; ...}}
Dependencies          : {@{Name=ImportExcel; Version=7.8.10; Repository=PSGallery; ...}}
BuildToolDependencies : {@{Name=Pester; Version=6.3.0; ...}}
Environment           : @{PSVersion=7.6.0; PSEdition=Core; ...}
```

It saves what the project lists into a folder of the project's own, checks where each came from, and puts the folder first on this session's `PSModulePath`. Your tests and build tests then import what the project pins, and not whatever else you have installed.

It leaves two things alone. The build tools stay as they're installed, and it uses the repositories already registered on your machine, registering and unregistering nothing.

Use it when a test passes locally and fails in CI, or the other way round. Different dependency versions are a common cause, and this puts your session on the versions CI uses.

---

## Which policy to choose

- **`Default`** suits most projects, and every project whose dependencies come from PSGallery. You still get saved dependencies, the origin check and the record.
- **`SemiStrict`** suits a team that vets what its module depends on, and mirrors those modules into a feed, but is happy to take Pester and ModuleForge from PSGallery. Hosted runners work with no extra setup.
- **`Strict`** suits a build that must not reach PSGallery at all. Your feed, or your runner image, has to hold the build tools too.

Change the policy by editing `BuildRepositories.psd1`, then check it with `(Get-MFProject).Repositories.Problems` before you push.

---

## Related

- [Build Dependencies and Version Pinning](./BuildDependencies.md)
- [What a Module Was Built With](./DependencyRecord.md)
- [Using Private Package Feeds](../tutorials/private-package-feeds.md)
- [`Install-MFProjectDependency`](../functions/Install-MFProjectDependency.md)
