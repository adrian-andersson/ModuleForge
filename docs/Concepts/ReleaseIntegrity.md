---
layout: default
title: Release Integrity and Checksums
parent: Concepts
nav_order: 12
---

# Release Integrity and Checksums

Every module built with the ModuleForge GitHub Actions workflows (including ModuleForge itself) publishes SHA256 checksums for the two files that make up the installed module; the manifest (`.psd1`) and the module script (`.psm1`). These checksums appear in the GitHub release notes alongside the `.nupkg` artifact for each Build and Release.

---

## What Is Published

At the end of each release workflow, before the package is pushed to GitHub Packages, the workflow computes SHA256 hashes of the built `.psd1` and `.psm1` files and appends them to the release notes:

```
### 🔐 SHA256 Checksums
ModuleName.psd1: a3f1...
ModuleName.psm1: 7c82...
```

The hashes are computed from the same files that were packed into the `.nupkg`.

---

## Why It Matters

When a user installs the module from GitHub Packages or PSGallery, the files on their machine should be identical to the files that were built and hashed at release time. Publishing the hashes in the release notes creates a verifiable chain:

```
Source commit
  → Build-MFProject produces .psm1 and .psd1
  → SHA256 hashes computed and published to release notes
  → Files packed into .nupkg and pushed to feed
  → User installs from feed
  → User can verify installed files match release hashes
```

If the hash of an installed file matches the hash in the release notes, the file is the one that release built. If it does not, the file has changed since the build, most often after it was installed. The hashes show a file is unchanged, not who made it: see [Traceable, not unforgeable](#keeping-private-repositories-private), below.

---

## Verifying an Installed Module

To check an installed module against a release, find the module folder and compute the hashes locally:

```powershell
$modulePath = (Get-Module -Name 'ModuleName' -ListAvailable | Select-Object -First 1).ModuleBase
Get-FileHash -Path (Join-Path $modulePath 'ModuleName.psd1') -Algorithm SHA256
Get-FileHash -Path (Join-Path $modulePath 'ModuleName.psm1') -Algorithm SHA256
```

Compare the output against the checksums in the corresponding GitHub release. A match confirms the installed files are unmodified from what was built and released.

---

## The Build Summary

Build and Release also shows a **build summary** on the run's summary page: the version, the functions and aliases it exports, the package size, and the SHA256 hashes. On GitHub it's the run's **Summary** tab; on Azure DevOps, the run's **Extensions** tab. You can produce the same summary yourself from any built package with [`Get-MFBuildSummary`](../functions/Get-MFBuildSummary.md).

---

## Which ModuleForge Built It, and From What

Every built module records where it came from, in the comment header at the top of the `.psm1` and in a `ModuleForge` section of the manifest's `PrivateData`:

| Value | Is |
| --- | --- |
| `Version` | The ModuleForge version that built it |
| `Psd1SHA256`, `Psm1SHA256` | SHA256 hashes of that ModuleForge's own `.psd1` and `.psm1`. Compare them with ModuleForge's release checksums to confirm which build of ModuleForge it was |
| `BuildDate` | When it was built, with its UTC offset |
| `Source` | For builds in GitHub Actions or Azure Pipelines only: the platform, repository, commit, branch, run ID, attempt and run URL. Local builds leave it out |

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

> **Traceable, not unforgeable.** Anyone can write values into a manifest. Provenance tells you where an honest build came from, and lets you check it. Proving a package hasn't been tampered with takes a signature.

Modules built with ModuleForge 1.4.1 or earlier record the version as `PrivateData.ModuleForgeBuildVersion` instead, with the hashes beside it.
