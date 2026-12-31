---
layout: default
title: What a Module Was Built With
parent: Concepts
nav_order: 12.3
---

# What a Module Was Built With

From ModuleForge 1.6, a module released by Build and Release carries a record of what it was built and tested with: every dependency, every build tool, and the machine. Each module is named with its version, where it came from, and SHA-256 hashes of its content.

The record is in the manifest, so it travels with the module to every machine it's installed on.

---

## Why record it

"It worked when we released it" is a statement about more than your code. Your module ran its tests against one version of each dependency, built by one version of each tool, on one version of PowerShell. A version range in `BuildDependencies.psd1` says what's *allowed*. It doesn't say what was *used*.

The record answers the questions that come up later:

- **A dependency is found to be compromised.** Which of our releases were built or tested with that version? Read the manifests: the answer is in each one.
- **A release behaves differently from the last one, and the code barely changed.** Compare the two records. A dependency or a build tool that moved shows up at once.
- **An auditor asks what's in the software.** The record is a list of the modules and their hashes, made by the build itself.

---

## Where it is

In the manifest's `PrivateData.ModuleForge`, beside the [build provenance](./ReleaseIntegrity.md#which-moduleforge-built-it-and-from-what):

| Key | Holds |
| --- | --- |
| `Dependencies` | What the module needs when it runs, and everything those need |
| `BuildToolDependencies` | What built and tested it, such as Pester and PSScriptAnalyzer, and anything else `BuildDependencies.psd1` lists |
| `Environment` | The PowerShell version and edition, the OS, the architecture and the runner image |

Read it from an installed module, or from any `.psd1`:

```powershell
$modulePath = (Get-Module -Name 'ModuleName' -ListAvailable | Select-Object -First 1).ModuleBase
$record = (Import-PowerShellDataFile -Path (Join-Path $modulePath 'ModuleName.psd1')).PrivateData.ModuleForge

$record.Dependencies | ForEach-Object { [PSCustomObject]$_ } | Format-Table Name, Version, Repository, Direct
$record.Environment
```

`Import-PowerShellDataFile` reads the manifest as data, so nothing in it runs.

---

## What an entry holds

Each list is flat: one entry for each module at each version, whether your project names it or something else pulled it in.

```powershell
BuildToolDependencies = @(
    @{
        Name = 'Microsoft.PowerShell.PlatyPS'
        Version = '1.0.4'
        Repository = 'PSGallery'
        RepositoryUri = 'https://www.powershellgallery.com/api/v2'
        Psd1SHA256 = '8c58517de358a82c50c44235c035b77241ff5342672553aa7c5e1d956f6098c5'
        Psm1SHA256 = '426404f12f349b991b206271e3e1e23aa5b74ba4acee35e3a7aa8a9739dc70ba'
        ContentSHA256 = '3f7327b0c6592bf97a987987aadf4902b4dca39be3759866caa3bb029e0677af'
        DependsOn = @()
        Direct = $true
        Installed = $true
    }
)
Environment = @{
    PSVersion = '7.6.11'
    PSEdition = 'Core'
    OS = 'Ubuntu 26.04.1 LTS'
    Platform = 'Unix'
    Architecture = 'X64'
    RunnerImage = 'ubuntu26 20261214.36.1'
}
```

That entry is from ModuleForge's own manifest, which is built the same way.

| Value | Is |
| --- | --- |
| `Name`, `Version` | The module, and the exact version used, prerelease label included |
| `Repository` | The name of the repository it came from |
| `RepositoryUri` | That repository's address, for PSGallery and the Microsoft Artifact Registry only. Any other feed is named, never located, as its address can name an organization |
| `Psd1SHA256`, `Psm1SHA256` | Hashes of its manifest and root module, the same two files its own release notes list if ModuleForge built it. `Psm1SHA256` is empty for a module with no `.psm1`, such as a compiled one |
| `ContentSHA256` | One hash over every file in the module, so a change to any file changes it |
| `DependsOn` | What it needs, as `Name@Version`, from its manifest's `RequiredModules` and `ExternalModuleDependencies`. Each has an entry of its own |
| `Direct` | `$true` for a module your project names itself. `$false` for one that came along because another module needs it |
| `Installed` | `$true` when the module was saved, and so hashed. `$false` for one something needs that wasn't there, which is then listed with the version asked for and no hashes |

---

## How it gets there

Build and Release does it in three steps, in the build job:

1. **Save.** After installing the build tools, it saves every module `BuildDependencies.psd1` lists that isn't a build tool into a folder made for the run, each at the version the file pins and from the repository it names. Nothing already on the runner can stand in for one. It writes what it saved to a build setup file, `mfBuildSetup.json`.
2. **Build.** That folder goes first on `PSModulePath`, so the build uses what was saved.
3. **Record.** [`Add-MFDependencyRecord`](../functions/Add-MFDependencyRecord.md) writes the setup file's lists into the manifest inside the finished package. First it checks the package against the build folder: every file the build made must be in the package unchanged, and nothing else. Then only the manifest changes, by gaining the three keys.

The package's hash is taken after that, so the hashes in the release notes cover the record. Change one entry in an installed manifest and the manifest no longer matches its release.

---

## It's checked again before release

The record would be worth less if it only said what the build job *saw*. So the test job, on another machine, saves the dependencies again and compares each one with the record before it runs the build tests:

```text
### ✅ Dependencies, against the record in the package's manifest

3 of 3 recorded modules are the same here as when the package was built, by the SHA-256 of their content.
```

For `Dependencies`, any difference stops the run before anything is released:

- a module in the record that wasn't saved here, or one saved here that isn't in the record. That's what a version range gives when a newer version is published between the two jobs
- a module whose content differs from the record, or that came from another repository

The same differences in `BuildToolDependencies` are warnings, as build tools can come from the runner, and the two jobs may get different runner images. A [signed release](../tutorials/signing-releases.md) is checked a third time, on Windows, where the signed package is tested.

Two files are left out of a module's `ContentSHA256`, as they're about the install and not the module: `PSGetModuleInfo.xml`, and the package's own `.nuspec`, which some installs leave behind and others don't.

So the record describes what the module was **tested** with, and not only what it was built with.

---

## What it isn't

**It isn't a lock file.** Installing your module still resolves `RequiredModules` the way PowerShell always has, to whatever version satisfies it on that machine. The record says what you tested, so you know how far a user's machine is from it. It doesn't pin theirs.

**It isn't a signature.** Anyone who can edit the manifest can edit the record. What protects it is the hash of the manifest in the release notes, which live somewhere else. See [Verifying a Release](./VerifyingARelease.md).

**It isn't there for local builds.** `Build-MFProject` on its own writes the provenance, and no record. To build locally against saved dependencies, as CI does, see [`Install-MFProjectDependency`](./RepositoryPolicy.md#saving-dependencies-on-your-own-machine).

A module built with `Build-MFProject -NoBuildProvenance` has no `ModuleForge` section, so no record is written, and the run warns.

---

## Related

- [Release Integrity and Checksums](./ReleaseIntegrity.md)
- [How a Release Is Built](./HowAReleaseIsBuilt.md)
- [Where Builds Take Modules From](./RepositoryPolicy.md)
- [Build Dependencies and Version Pinning](./BuildDependencies.md)
