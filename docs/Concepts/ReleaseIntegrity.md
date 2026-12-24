---
layout: default
title: Release Integrity and Checksums
parent: Concepts
nav_order: 12
---

# Release Integrity and Checksums

Every module released by a ModuleForge Build and Release (including ModuleForge itself) publishes SHA256 checksums for the two files that make up the installed module: the manifest (`.psd1`) and the module script (`.psm1`). On GitHub they're in the release notes, alongside the `.nupkg`. On Azure DevOps they're in the run's build summary.

---

## What Is Published

The build job hashes the `.psd1` and `.psm1` as they are **inside the finished package**, and the release job adds them to the end of the release notes:

```
### 🔐 SHA256 Checksums
ModuleName.psd1: a3f1...
ModuleName.psm1: 7c82...
Every file, as one hash: 51de...
```

From ModuleForge 1.7, the last line covers everything in the module, `resource/` and `bin/` included, so any change to any file changes it.

The same hashes, with the hash of each file and of the package itself, are in `release.json`, the [release identity](./HowAReleaseIsBuilt.md#the-release-identity). It's attached to the release from 1.7, and is an artifact of the run before that.

They're taken from the package, and not from the build folder, because the last thing the build job does to the manifest is write in [what the module was built with](./DependencyRecord.md). The published hash of the manifest covers that record.

---

## Why It Matters

When a user installs the module from GitHub Packages or PSGallery, the files on their machine should be identical to the files that were built and hashed at release time. Publishing the hashes in the release notes creates a verifiable chain:

```
Source commit
  → Build job: Build-MFProject produces .psm1 and .psd1, and packages them
  → Build job: writes what it was built with into the manifest, then hashes the package and both files
  → Test job: checks the package's hash, then runs the build tests against it
  → Release job: checks the same hash, then publishes the package, and the hashes in the release notes
  → User installs from feed
  → User can verify installed files match release hashes
```

If the hash of an installed file matches the hash in the release notes, the file is the one that release built and tested. If it does not, the file has changed since the build, most often after it was installed. The hashes show a file is unchanged, not who made it: see [Traceable, not unforgeable](#keeping-private-repositories-private), below.

---

## Verifying an Installed Module

To check an installed module against a release, find the module folder and compute the hashes locally:

```powershell
$modulePath = (Get-Module -Name 'ModuleName' -ListAvailable | Select-Object -First 1).ModuleBase
Get-FileHash -Path (Join-Path $modulePath 'ModuleName.psd1') -Algorithm SHA256
Get-FileHash -Path (Join-Path $modulePath 'ModuleName.psm1') -Algorithm SHA256
```

Compare the output against the checksums in the corresponding release. A match confirms the installed files are unmodified from what was built and released.

[Verifying a Release](./VerifyingARelease.md) takes this further, for an audit or an incident: what a match proves, how to trace a module back to its commit and run, and what the hashes don't cover.

### Checked again before PSGallery

The [PSGallery Release workflow](../tutorials/github/psGallery-Release-Workflow.md) runs the same comparison itself. It installs the release from GitHub Packages, hashes the installed files, and compares them with the release notes and with `release.json` before it publishes. If they differ, nothing is published. A PSGallery version can only be unlisted, never taken back, so this is the one place the check is automatic.

---

## The Build Summary

Build and Release also shows a **build summary** on the run's summary page: the version, the functions and aliases it exports, the package size, and the SHA256 hashes. On GitHub it's the run's **Summary** tab; on Azure DevOps, the run's **Extensions** tab. You can produce the same summary yourself from any built package with [`Get-MFBuildSummary`](../functions/Get-MFBuildSummary.md).

---

## The SBOM

From ModuleForge 1.7, each release also has `bom.json`, a software bill of materials in the [CycloneDX](https://cyclonedx.org/) format. It lists what's in the release for tools that read one, such as a vulnerability scanner or a company inventory:

| Listed | As |
| --- | --- |
| Your module | The subject, with the package's SHA-256 |
| What it needs when it runs, and what those need | `required` |
| What only built and tested it, such as Pester and ModuleForge | `excluded`, CycloneDX's word for something that isn't there at runtime. Your scanner may want to leave these out |
| Each file under `bin/` | A file inside your module, with its hash. For a .NET assembly, its name, version and who signed it |

It holds nothing new: it's the manifest's [record of what the module was built with](./DependencyRecord.md), in a format other tools know. Modules from PSGallery have an address a scanner can look up. A module from any other feed has only the feed's name, so your feed's address isn't published.

Nothing records where a file under `bin/` came from, so each is marked as of unknown origin.

A [signed copy](../tutorials/signing-releases.md) has an SBOM of its own, which names the release it's a copy of as its ancestor, with that version and its package's SHA-256. It's under `pedigree`, CycloneDX's word for what something was made from.

---

## Which ModuleForge Built It, and From What

Every built module records where it came from, in the comment header at the top of the `.psm1` and in a `ModuleForge` section of the manifest's `PrivateData`:

| Value | Is |
| --- | --- |
| `Version` | The ModuleForge version that built it |
| `Psd1SHA256`, `Psm1SHA256` | SHA256 hashes of that ModuleForge's own `.psd1` and `.psm1`. Compare them with ModuleForge's release checksums to confirm which build of ModuleForge it was |
| `BuildDate` | When it was built, with its UTC offset |
| `Source` | For builds in GitHub Actions or Azure Pipelines only: the platform, repository, commit, branch, run ID, attempt and run URL. Local builds leave it out |
| `Dependencies`, `BuildToolDependencies`, `Environment` | From ModuleForge 1.6, for a module released by Build and Release: every module it was built and tested with, each with its version, repository and hashes, and the PowerShell and OS used. See [What a Module Was Built With](./DependencyRecord.md) |

```powershell
$provenance = (Import-PowerShellDataFile -Path (Join-Path $modulePath 'ModuleName.psd1')).PrivateData.ModuleForge
$provenance.Version
$provenance.Source.Commit
$provenance.Source.RunUrl
```

The `Source` values are the ones you can check against your CI platform: the commit against the repository, and the run URL leads to the run's logs and release plan. Together they trace an installed module back to the exact source and run that built it, after the package metadata is gone.

### Keeping private repositories private

A published module can't be unpublished, and the repository, branch and run URL name your organization, project and repository. So by default, a module only names them when the repository is public. The project's `sourceProvenance` setting decides how much goes in:

| Setting | Records |
| --- | --- |
| `Auto` *(default)* | Everything for a public GitHub repository. Otherwise only the platform, commit, run ID and attempt, which mean nothing without access to the repository. Azure Pipelines doesn't say whether a repository is public, so `Auto` is always the shorter form there |
| `Full` | Everything, always |
| `Minimal` | Only the platform, commit, run ID and attempt |
| `None` | No `Source` at all. The ModuleForge version, hashes and build date are still recorded |

```powershell
Update-MFProject -SourceProvenance Minimal
```

To leave out provenance entirely, header and manifest section alike, build with `Build-MFProject -NoBuildProvenance`.

> **Traceable, not unforgeable.** Anyone can write values into a manifest. Provenance tells you where an honest build came from, and lets you check it. Proving a package hasn't been tampered with takes a [signature](../tutorials/signing-releases.md).

Modules built with ModuleForge 1.4.1 or earlier record the version as `PrivateData.ModuleForgeBuildVersion` instead, with the hashes beside it.

---

## Related

- [Verifying a Release](./VerifyingARelease.md)
- [Signing Your Releases](../tutorials/signing-releases.md)
- [What a Module Was Built With](./DependencyRecord.md)
- [How a Release Is Built](./HowAReleaseIsBuilt.md)
- [CI Security Model](./CISecurityModel.md)
