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
| `Strict` | May come from PSGallery, so a hosted runner builds with no setup | MAR or a declared feed. Never PSGallery |

MAR is the Microsoft Artifact Registry, where Microsoft publishes its own PowerShell modules. The **build tools** are ModuleForge, Pester, PSScriptAnalyzer, Microsoft.PowerShell.PlatyPS, Microsoft.PowerShell.SecretManagement and Microsoft.PowerShell.PSResourceGet. Everything else is what your module depends on, or what its tests load.

**`Strict` is a line between the tools that build your module and the modules it runs with.** The tools never reach your users, so they may come from PSGallery. Nothing else may, and the build checks that nothing did.

A project without the file has the `Default` policy, and builds as it always has.

> **`Strict` changed in ModuleForge 1.7.** It now means what 1.6 called `SemiStrict`, and `SemiStrict` still works, as an old name for it. In 1.6, `Strict` kept the build tools off PSGallery as well. If you relied on that, name your own feed for each of them in `BuildDependencies.psd1`: they come from there, but nothing stops someone changing it back.

### What the policy does on a runner

On a GitHub Actions or Azure Pipelines runner, Build and Release's build and test jobs start with the bootstrap, `scripts/Install-MFBuildDependencies.ps1 -Bootstrap`. It installs the build tools, then applies the policy:

- **Under `Strict`, PSGallery is unregistered** once the build tools are installed, so nothing later in the job can fall back to it.
- **Under `Strict`, a repository called PSGallery or MAR that isn't the real one stops the install.** Under `Default` it's a warning.

**Under `Strict`, the build tests are watched too.** Your module and its dependencies run during them, and either could install something. So the modules on the runner are listed before the tests and again after. If one arrived in between, the run fails before anything is released, and names it:

```text
Under the Strict policy, no module may arrive while the build test runs, and one did: ImportExcel 7.8.10 in /home/runner/.local/share/powershell/Modules
```

It doesn't matter what installed it, as nobody checked where it came from. If your module needs it, list it in `BuildDependencies.psd1`, from a feed you trust. The optional [Build Test workflow](../tutorials/build-test.md) makes the same check.

The pull request workflows, Pester, lint and Project Rules, install what they need as they did before. Every install checks the two files against the policy's rules first, so a dependency that breaks them stops those workflows too.

On your own machine, nothing is registered or unregistered. The two files are still checked.

### What breaks the rules

`scripts/Get-MFBuildRepository.ps1` reads both files and names every problem. Under `Strict`, each of these stops the build before anything installs:

- a dependency that names no repository
- a dependency that names a repository the file doesn't declare
- PSGallery for anything but a build tool

Under any policy, so does a misspelt key, a feed named twice, a feed called PSGallery or MAR, a feed whose address isn't plain HTTPS, or a dependency from a feed that has expired. A misspelling is never silently ignored.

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
    Policy = 'Strict'
    Feeds  = @(
        @{ Name = 'Community'; Uri = 'https://feeds.example.org/powershell/v3/index.json' }
        @{ Name = 'Vetted'; Uri = 'https://registry.example.org'; Type = 'ContainerRegistry'; Priority = 20 }
        @{ Name = 'Team'; Uri = 'https://nuget.pkg.github.com/example/index.json'; Token = 'MF_FEED_TOKEN_1'; Expires = '2030-01-31' }
    )
}
```

| Key | Is |
| --- | --- |
| `Name` | The repository name `BuildDependencies.psd1` refers to. `PSGallery` and `MAR` are taken |
| `Uri` | Where it is. HTTPS, with no user name, password or query string |
| `Type` | `NuGet`, the default, or `ContainerRegistry` |
| `Priority` | A whole number from 0 to 100, where lower wins. 30 by default, ahead of MAR at 40 and PSGallery at 50. Every dependency names its repository, so this only decides a lookup that names none |
| `Token` | For a feed that needs a sign-in, **the name of the secret** that holds its token: `MF_FEED_TOKEN_1` to `MF_FEED_TOKEN_5`. Never the token itself. Needs ModuleForge 1.7 |
| `Expires` | The last day the feed can be used, such as when its token or the agreement behind it ends. Needs ModuleForge 1.7 |

On a runner, a declared feed is registered when it's missing. One already registered under the same name at another address stops the install.

**Nothing secret belongs in this file.** The tokens go in your pipeline's secrets: see [A feed that needs a token](../tutorials/private-package-feeds.md#a-feed-that-needs-a-token). A container registry can't have one yet, as PSResourceGet can't sign in to one that way.

**`Expires` warns you before a build breaks.** From 30 days before, each build and `Get-MFProject` warn, naming what still comes from the feed. After that day, a build stops if anything still does. `ExpiryWarningDays`, beside `Policy`, changes the 30.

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
- **`Strict`** suits a team that vets what its module depends on, and keeps those modules in a feed of its own. It still takes Pester and ModuleForge from PSGallery, so hosted runners work with no extra setup.

**Moving to `Strict`** usually takes three steps: copy each PSGallery module your project depends on into your feed, [declare the feed](#declaring-a-feed), and change each one's `repository` in `BuildDependencies.psd1`.

Change the policy by editing `BuildRepositories.psd1`, then check it with `(Get-MFProject).Repositories.Problems` before you push.

---

## Related

- [Build Dependencies and Version Pinning](./BuildDependencies.md)
- [What a Module Was Built With](./DependencyRecord.md)
- [Using Private Package Feeds](../tutorials/private-package-feeds.md)
- [`Install-MFProjectDependency`](../functions/Install-MFProjectDependency.md)
