---
layout: default
title: Build Dependencies and Version Pinning
parent: Concepts
nav_order: 7
---

# Build Dependencies and Version Pinning

Your pipelines install modules before they do anything: Pester to test, PSScriptAnalyzer to lint, ModuleForge to build, PlatyPS for docs. Installing "whatever is newest" means a release of any of them can change your build without you changing anything. `BuildDependencies.psd1` pins them, so builds and tests use versions you chose.

---

## Built on what PSResourceGet already does

ModuleForge doesn't invent a dependency format. `BuildDependencies.psd1` is a [RequiredResourceFile](https://learn.microsoft.com/powershell/module/microsoft.powershell.psresourceget/install-psresource), the format `Install-PSResource -RequiredResourceFile` reads natively. Version ranges, prerelease handling, repositories and the install itself are all PSResourceGet's. ModuleForge adds a small script around it, `scripts/Install-MFBuildDependencies.ps1`, for the things CI needs: choosing a source, installing only part of the file, saving a release's dependencies into a folder of their own, and reporting exactly what was installed.

```powershell
@{
    'ModuleForge' = @{
        version = '[1.6.0, 2.0.0)'
        repository = 'PSGallery'
    }
    'Pester' = @{
        version = '[6.3.0, 7.0.0)'
        repository = 'PSGallery'
    }
    'PSScriptAnalyzer' = @{
        version = '[1.25.0, 2.0.0)'
        repository = 'PSGallery'
    }
}
```

`Add-MFProjectWorkflow` adds what an optional workflow needs when it turns that workflow on, such as `Microsoft.PowerShell.PlatyPS` for `DocsUpdate`, keeping the file's comments and any pin you've already set.

Versions use NuGet range syntax:

| Range | Means |
| --- | --- |
| `'1.2.3'` | Exactly 1.2.3 |
| `'[1.2.3, ]'` | 1.2.3 or newer |
| `'[1.2.3, 2.0.0)'` | 1.2.3 or newer, but not 2.0.0 |

Add your own module's dependencies too, such as anything in `RequiredModules`, so your tests can import them, and so Build and Release builds and tests against the version you chose.

The file holds two kinds of module, and from ModuleForge 1.6 the pipelines treat them differently:

| Kind | Which | In Build and Release |
| --- | --- | --- |
| **Build tools** | ModuleForge, Pester, PSScriptAnalyzer, Microsoft.PowerShell.PlatyPS and Microsoft.PowerShell.SecretManagement | Installed on the runner, at their pins, by the bootstrap |
| **Dependencies** | Everything else: what your module needs, or its tests load | Saved into a folder made for the run, and recorded in the released module's manifest |

Name a `repository` on every entry. A second file, `BuildRepositories.psd1`, sets the policy for which repositories are allowed: see [Where Builds Take Modules From](./RepositoryPolicy.md).

### Prereleases

How prereleases are handled is PSResourceGet's, not ModuleForge's, and it's easy to trip over. With PSResourceGet 1.2.1:

| `version` | Without `prerelease` | With `prerelease = 'true'` |
| --- | --- | --- |
| `'1.5.0-prev011'` | Exactly 1.5.0-prev011 | Exactly 1.5.0-prev011 |
| `'[1.3.1, 2.0.0)'` | The newest **stable** version in the range | The newest version in the range, prereleases included |
| `'[1.5.0-prev005, 2.0.0)'` | The newest stable version in the range, and **fails** when there isn't one | The newest version in the range, prereleases included |
| `'[1.5.0-prev011]'` | **Fails**, as there's no stable version in it | Exactly 1.5.0-prev011 |

So:

- **To build with one prerelease**, pin it alone, as `'1.5.0-prev011'`. It needs nothing more.
- **To follow prereleases**, give a range and `prerelease = 'true'`. It takes the newest in the range, so with `'[1.5.0-prev011, 2.0.0)'` it moves on to 1.6.0's prereleases when they're published. `prerelease = $true` works too, and `'false'` is the same as leaving it out.
- **A range that names a prerelease always needs `prerelease = 'true'`.** Without it, PSResourceGet looks only at stable versions, and when the range has none, the install fails, saying only that the module *could not be installed*. `Install-MFBuildDependencies.ps1` adds the reason to that error, and `Invoke-MFPreFlight` warns about the pin before CI runs.

```powershell
'ModuleForge' = @{
    version = '[1.5.0-prev011, 2.0.0)'
    prerelease = 'true'
    repository = 'PSGallery'
}
```

To try a prerelease in one run without changing the file, choose `psgallery-prerelease` when you start the workflow, [below](#dependency_source).

PSResourceGet itself isn't in the file, as it does the installing. PowerShell 7.4 and newer include it, and the script installs it only if it's missing or older than 1.0.

---

## Where it is used

| Pipeline | Installs | Choice |
| --- | --- | --- |
| **Pester tests** | What `testDependencies` asks for (below). Never ModuleForge, as tests load from source | `testDependencies` in `moduleForgeConfig.xml` |
| **Lint** and **Project Rules** | PSScriptAnalyzer | Pinned |
| **Build and Release**, build job | The build tools, then every dependency, saved for the run | Pinned. `dependency_source` can change which ModuleForge builds |
| **Build and Release**, test job | The same again, on a fresh machine, checked against what the build job recorded | Pinned |
| **PSGallery Release** | ModuleForge | `dependency_source` input |
| **Docs update** | ModuleForge and PlatyPS | Pinned, from when `DocsUpdate` was turned on |
| **Build Test** | Pester | Pinned |

Each pipeline then imports exactly the version it resolved, so a newer copy elsewhere on a runner can't take its place. The pull request comments say where each module came from: pinned, the latest from PSGallery and why, or the runner's own.

### In Build and Release

Build and Release is the one place where what's installed ends up in something you ship, so it's stricter than the others. Each of its build and test jobs runs two steps:

```powershell
./scripts/Install-MFBuildDependencies.ps1 -Bootstrap
./scripts/Install-MFBuildDependencies.ps1 -SavePath $env:RUNNER_TEMP/mfModules
```

- **`-Bootstrap`** installs the build tools at their pins: ModuleForge, Pester and PSScriptAnalyzer always, and PlatyPS and SecretManagement if the file lists them. On a runner it then applies the [repository policy](./RepositoryPolicy.md).
- **`-SavePath`** saves every other module the file lists into that folder, at the version it pins and from the repository it names. It checks each one came from where its entry says, and writes down what it saved. The folder goes first on `PSModulePath`, so the build and the build tests use those copies and no others.

What was saved becomes the record in the module's manifest. See [What a Module Was Built With](./DependencyRecord.md).

A brief outage of a feed, such as a 502 from PSGallery or a timeout, is tried twice more before the install fails, so one bad minute doesn't fail a release.

### `dependency_source`

Build and Release, and PSGallery Release, take a `dependency_source` input:

| Value | Installs |
| --- | --- |
| `required-resource-file` *(default)* | The version pinned in `BuildDependencies.psd1` |
| `psgallery-latest` | The latest stable version from PSGallery |
| `psgallery-prerelease` | The latest version from PSGallery, prereleases included. Useful for trying a ModuleForge prerelease before you pin it |

### `testDependencies`

Set in `moduleForgeConfig.xml` with `New-MFProject -TestDependencies` or `Update-MFProject -TestDependencies`:

| Value | Pester workflows install |
| --- | --- |
| `None` | Nothing. Tests use the modules the runner already has |
| `PesterAndScriptAnalyzer` *(default)* | Pester and PSScriptAnalyzer |
| `All` | Everything in `BuildDependencies.psd1` except ModuleForge. Mock what you can rather than relying on this |

---

## How the ModuleForge pin is set

`Add-MFProjectScripts`, which the scaffolds and `New-MFProject` run, writes `BuildDependencies.psd1` if it's missing. It pins ModuleForge to the version running it, up to the next major version: running 1.5.0 writes `[1.5.0, 2.0.0)`. Running a prerelease, such as 1.5.0-prev014, writes `[1.5.0-prev014, 2.0.0)` with `prerelease = 'true'`, so CI can install it, and moves on to the stable release when there is one. The templates it adds are written for that version, so the pipelines and the ModuleForge that runs them stay matched.

To move to a newer ModuleForge, change the pin. `Update-MFProjectTemplate` never changes it, as the pins are yours. Re-running a scaffold with `-Force` rewrites the file, which **resets any pins you changed**.

---

## Private feeds and other repositories

Each entry can name a `repository`. There are two ways that name comes to exist on the runner:

- **A feed that needs no sign-in** can be declared in `BuildRepositories.psd1`, with its address. The pipelines then register it for you. See [Declaring a feed](./RepositoryPolicy.md#declaring-a-feed).
- **A feed that needs a sign-in** must be a PSResource repository **already registered on the runner**, with whatever credentials it needs, before the install step runs. If it isn't, the install fails.

For the second kind, ModuleForge deliberately doesn't manage credentials for you. Every private feed, whether Artifactory, a self-hosted NuGet server, an Azure Artifacts feed or another organization's GitHub Packages, has its own address, authentication and permissions, and those belong to you and your platform. In practice that means:

- **Register the feed** in a step before the install, with `Register-PSResourceRepository`.
- **Give the pipeline access**: a secret mapped into that step, or for a feed on the same platform, a grant to the pipeline's identity. See [Using Private Package Feeds](../tutorials/private-package-feeds.md).
- **Check it works** with a manual run before relying on it.

If the file is missing, or doesn't list a module a pipeline needs, that module comes from PSGallery with a warning, so a project still builds without the file.

---

## Checking the pins from your own machine

`Get-MFProject` reads the file and says how your machine compares:

```powershell
(Get-MFProject).ModuleForgePinStatus
(Get-MFProject).Dependencies | Format-Table Name, Version, Repository, BuildTool, Status, Installed
```

`ModuleForgePinStatus` says whether CI builds with the ModuleForge you have loaded, and warns when the pin would install something else, such as a range that can't reach the prerelease you're running. `Dependencies` gives each entry's `Status` here: `Installed`, `OutsideRange`, `Missing` or `Unknown`.

To put your session on exactly what CI uses, run [`Install-MFProjectDependency`](./RepositoryPolicy.md#saving-dependencies-on-your-own-machine).

---

## Related

- [Where Builds Take Modules From](./RepositoryPolicy.md)
- [What a Module Was Built With](./DependencyRecord.md)
- [`Add-MFProjectScripts`](../functions/Add-MFProjectScripts.md)
- [Using Private Package Feeds](../tutorials/private-package-feeds.md)
- [Required Modules vs External Module Dependencies](./RequiredModules_vs_ExternalModuleDependencies.md)
