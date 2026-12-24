---
layout: default
title: Verifying a Release
parent: Concepts
nav_order: 12.6
---

# Verifying a Release

Two people ask the same question for different reasons.

An **auditor** asks: is this copy the code in the repository, and was it tested? An **incident responder** asks: has this installed module been changed?

The same few steps answer both. They take minutes, need nothing but PowerShell, and work on any module released by a ModuleForge Build and Release.

---

## What you compare

Every release publishes SHA-256 hashes of the module's manifest (`.psd1`) and root module (`.psm1`), as they are inside the package. You hash the same two files on the machine in question, and compare.

From ModuleForge 1.7, a release also has `release.json`, with the hash of **every** file in the module, and one hash over all of them. With it you can check a whole installed module, `resource/` and `bin/` included.

The hashes live away from the machine being checked:

| Platform | Where the release's hashes are |
| --- | --- |
| **GitHub** | At the end of the release's notes, under **SHA256 Checksums**. From 1.7, `release.json` is attached to the release too. Before, it's only in the `release-identity` artifact of the run that made it |
| **Azure DevOps** | In the build summary on the run's **Extensions** tab, and in `release.json`, in the run's `release-identity` artifact. For a [signed copy](../tutorials/signing-releases.md), look in the Sign Release run that made it: the Sign job's summary, and the same artifact. All of them last as long as the run is kept, so retain the runs of releases you may need to verify |

That separation is the point. To change a module and make it still verify, someone has to change the files on the machine **and** the published hashes, which means breaking into two systems.

---

## The steps

### 1. Find the installed files and their version

```powershell
$module = Get-Module -Name 'ModuleName' -ListAvailable | Select-Object -First 1
$module.Version
$module.PrivateData.PSData.Prerelease
$module.ModuleBase
```

If several versions are installed, check each folder. An investigation should look at the one that was actually loaded.

### 2. Hash them

```powershell
Get-FileHash -Path (Join-Path $module.ModuleBase 'ModuleName.psd1') -Algorithm SHA256
Get-FileHash -Path (Join-Path $module.ModuleBase 'ModuleName.psm1') -Algorithm SHA256
```

### 3. Compare with that version's release

Open the release for exactly that version, prerelease label included, and compare the two hashes. Case doesn't matter.

- **Both match:** these are the files that release built. Go on to step 4 to check the rest of the module, or step 5 to find out what it was built from.
- **One differs:** that file has changed since the release was built. You know which file, and the release's package holds the original to compare it with.

### 4. Check every other file

Where the release has a `release.json`, download it, and compare every file in the module with it. In PowerShell 7:

```powershell
$release = Get-Content -Path ./release.json -Raw | ConvertFrom-Json -AsHashtable
$added = 'PSGetModuleInfo.xml', 'ModuleName.nuspec'
$found = Get-ChildItem -Path $module.ModuleBase -File -Recurse -Force | ForEach-Object {
    $name = [IO.Path]::GetRelativePath($module.ModuleBase, $_.FullName).Replace('\', '/')
    if($name -notin $added){ [PSCustomObject]@{ Name = $name; SHA256 = (Get-FileHash -LiteralPath $_.FullName).Hash.ToLower() } }
}
$found | Where-Object { $release.Files[$_.Name] -ne $_.SHA256 }        #Changed, or not in the release
$release.Files.Keys | Where-Object { $_ -notin $found.Name }           #Missing
```

Nothing listed means every file is as released. The two names in `$added` are files the install itself puts there.

In a clone of a ModuleForge project, `./scripts/release-checks/Test-MFReleaseIdentity.ps1 -Path ./release.json -ModuleBase $module.ModuleBase` does the same, and checks the manifest and header against the release as well.

### 5. Trace it to the source and the run

The manifest names where the module came from. Read it as data, so nothing in it runs:

```powershell
$built = (Import-PowerShellDataFile -Path (Join-Path $module.ModuleBase 'ModuleName.psd1')).PrivateData.ModuleForge
$built.Source.Commit
$built.Source.RunUrl
$built.Version
$built.Dependencies | ForEach-Object { [PSCustomObject]$_ } | Format-Table Name, Version, Repository, ContentSHA256
```

- **`Source.Commit`** is the commit that was built. The release's tag points at the same commit.
- **`Source.RunUrl`** is the run that built it, with its logs, its release plan and its test results. A private repository records only the commit and run ID by default: see [Keeping private repositories private](./ReleaseIntegrity.md#keeping-private-repositories-private).
- **`Version`** is the ModuleForge that built it, with that ModuleForge's own hashes beside it.
- **`Dependencies`** and **`BuildToolDependencies`** are [what it was built and tested with](./DependencyRecord.md), each with a hash of its content.

Because step 3 matched the manifest's hash, all of this is as the release wrote it. A matching manifest covers everything in it.

---

## What a match tells you

| Question | Answered by |
| --- | --- |
| Is this the file the release built? | The hashes match the release |
| Which source was it built from? | `Source.Commit`, the same commit the release's tag points at |
| Was it tested before release? | The run at `Source.RunUrl`. Its test job ran the build tests against this exact package, checked by its hash, before the release job ran. The build job also checked that Pester passed on the commit, on GitHub, and from 1.7 on Azure DevOps |
| With which dependencies? | `Dependencies` in the manifest, which the test job compared with what it had saved before it ran the tests |
| Built by which tool? | `Version`, `Psd1SHA256` and `Psm1SHA256` of the ModuleForge that built it, which you can check against ModuleForge's own releases in the same way |

---

## For an incident

An odd sign becomes an answer quickly. A `.psm1` whose modified time differs from its `.psd1`, an edit recorded in a log, or a module behaving strangely: hash the two files and compare.

A mismatch is proof that the file was changed after release, and it names the file. A match rules those two files out just as quickly. With `release.json`, step 4 does the same for the whole module, so you can look elsewhere.

Check the dependencies the same way. Each entry in `Dependencies` has the `ContentSHA256` of the module as it was when yours was tested. A dependency installed on the machine at the same version should, if ModuleForge built it too, match its own release's hashes.

---

## What the hashes don't cover

Be plain about this with whoever you're reporting to:

- **Someone with write access to the repository could edit the release notes.** The hashes show a file is the one the release recorded. They don't prove who made the release. [Signing the release](../tutorials/signing-releases.md) does, for the scripts it signs: a changed file no longer matches its signature, whatever the release notes say. `release.json` itself isn't signed.
- **Before 1.7, only two files are listed.** A module that ships other files, such as scripts under `resource/` or a compiled assembly, has no published hash for them. The package's own SHA-256, in `release.json`, covers every file, if you still have the `.nupkg` to hash.
- **The run's artifact digest isn't the package's hash.** GitHub shows a digest beside a run's artifact. The artifact is a zip that holds the package, so the two differ. Compare the `.nupkg`'s own SHA-256 with `Package.SHA256` in `release.json`.
- **A local build has nothing to compare with.** `Build-MFProject` on a developer's machine records which ModuleForge built it and when, with no `Source`. Only a release has published hashes.

---

## It's manual on purpose

There's no command that finds the right release notes and compares for you. Finding a release across GitHub and Azure DevOps, in private repositories, with the right sign-in, is the hard part, and an audit or an incident doesn't need it automated. The steps above use only `Get-FileHash` and `Import-PowerShellDataFile`, so they work on a machine you don't trust enough to install anything on.

One place does automate it. Before the [PSGallery Release workflow](../tutorials/github/psGallery-Release-Workflow.md) publishes, it installs the release and checks the installed files against the release notes' hashes, with `Test-MFReleaseChecksum`. A PSGallery publish can't be taken back, so it publishes only the copy that matches.

---

## Related

- [Release Integrity and Checksums](./ReleaseIntegrity.md)
- [What a Module Was Built With](./DependencyRecord.md)
- [How a Release Is Built](./HowAReleaseIsBuilt.md)
- [CI Security Model](./CISecurityModel.md)
