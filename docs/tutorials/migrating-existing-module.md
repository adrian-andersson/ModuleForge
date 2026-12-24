---
layout: default
title: Bringing an Existing Module to ModuleForge
parent: Tutorials
nav_order: 7
---
# Bringing an Existing Module to ModuleForge

You have a module that works, with its own layout, manifest, and perhaps a release history. This guide moves it to ModuleForge, so it builds, tests and releases like a new ModuleForge project, without losing the versions you've already published.

**The short version:** on a branch, run `New-MFProject` in your repository, put each function in its own file in the right folder, copy your manifest's settings into the project, then start your next release at a new major version.

---

## Before you start

- **Your working tree is clean**, and you're on an up-to-date main branch. Make a branch for the move: `git switch -c feature/moduleforge`.
- **Know what you've published.** Note the newest version on your package feed or PSGallery. ModuleForge must never release a version you've already published, as feeds refuse it.
- **Check your tags.** ModuleForge works out each version from git tags shaped like a semantic version, such as `v2.4.1` or `2.4.1`. Every other tag is ignored. `git tag --list` shows them all, and with ModuleForge installed, `Get-MFGitLatestVersion` shows the newest one it reads.

---

## Choose the version you'll start at

**We recommend starting at a new major version**, one above what you've published: if you're on `2.4.1`, start at `3.0.0`. The move changes how your module is built: ModuleForge writes its manifest, lists its exports by name, and compiles every file into one `.psm1`. That's worth a major version, and it can't clash with anything you've published.

How you start there depends on your tags.

Chose one method below that best suits your needs

### Method 1: No version tags yet - Configure StartVersion

Set the start version when you create the project, as in the next step:

```powershell
New-MFProject -ModuleName 'MyModule' -Description 'What my module does' -StartVersion 3
```

Your first release is then `3.0.0-prev001`. `Update-MFProject -StartVersion 3` changes it, any time before the first release.

`-StartVersion` also takes a full version, such as `2.5.0`, if you'd rather carry on a minor version. The first release is then `2.5.0-prev001`. Pick one you haven't published.

### Method 2: Version tags that match what you've published - Continue on as is

> I.e. Your git repo and releases already used tags for versions

If your module used Semver compatible tags, there's nothing to set: ModuleForge carries on from your newest tag. To start the new major version, mark the move as a breaking change, as in [Commit](#commit-and-release) below, and your first Build and Release suggests **New Prerelease Series: major**.

If your module used a different versioning system, suggest you try seeding a tag

### Method 3: Releases you published, but never tagged - Seed a Tag

Seed a tag, so ModuleForge knows where you are. Tag the last commit before the move with the newest version you've published:

```powershell
git switch main
git tag v2.4.1
git push origin v2.4.1
git switch feature/moduleforge
```

The tag needs the exact shape `vMAJOR.MINOR.PATCH`. Your first release's notes then start from that tag, and the next version follows on from it, as with tags you already had.

### Method 4: Tags that will get in the way

Most repositories with many tags are fine, as tags that aren't semantic versions are ignored. Tags get in the way when they look like versions, but aren't your releases:

- **a version tag above what you published**, such as `v10.0.0` from an experiment. ModuleForge carries on from the highest, so your next release would be `10.0.1` or `11.0.0`.
- **a newest version tag that's a prerelease of another shape**, such as `v3.0.0-beta1`. ModuleForge's prereleases are numbered `prev001`, `prev002` and on, and a different shape sorts differently.

Delete a stray tag if nobody depends on it: `git tag -d v10.0.0` and `git push origin --delete v10.0.0`.

If there are many, or other people rely on them, it can be simpler to **start a new repository and retire the old one**. Copy your code into a new repository, without the old tags, move it to ModuleForge there, and archive the original, with a README that points to the new one. Only do this if the tags are a real problem: the old repository's history and links stay where they are.

---

## Create the project in your repository

From your repository's root, on your branch:

```powershell
New-MFProject -ModuleName 'MyModule' -Description 'What my module does' -Scaffold GitHub -StartVersion 3
```

Use `-Scaffold AzureDevOps` on Azure DevOps, and leave out `-StartVersion` if your tags decide the version. `-ProjectRules` and `-AddConventions` add the optional extras, as in [Getting Started](../getting-started.md#scaffold-a-new-module).

It adds the `source` folders, `scripts`, `buildTest`, `BuildDependencies.psd1`, `BuildRepositories.psd1`, `moduleForgeConfig.xml` and the workflows, beside your files. Your files are left where they are, for now.

> **Workflows of your own?** If you already have CI, compare it with ModuleForge's before removing anything. Your own steps can go in ModuleForge's workflows. See [the FAQ](../faq.md#i-want-to-add-extra-steps-to-the-ci-pipeline).

---

## Move your code into the source folders

ModuleForge builds the module from `source`. Each function goes in its own file, named after the function:

| What it is | Where it goes |
| --- | --- |
| Functions you export | `source/public/`, in subfolders if you like, such as `source/public/reports/` |
| Functions only the module uses | `source/private/` |
| Classes | `source/classes/` |
| Enums | `source/enums/` |
| Validation attributes, such as `[ValidateThingAttribute()]` | `source/validationClasses/` |
| Data files, templates and other assets | `source/resource/` |
| Binaries, such as .dll files | `source/bin/` |
| About topics, `about_*.help.txt` | `source/about/en-US/` |

Move files with `git mv`, so git keeps their history: `git mv ./Public/Get-Thing.ps1 ./source/public/Get-Thing.ps1`.

Then remove what ModuleForge now writes for you:

- **Your `.psm1`.** The build makes one from every file, in the right order. Code your `.psm1` ran when it loaded, such as a module variable or `Set-Alias`, can go at the top level of a source file, and is built into the `.psm1` as written.
- **Your `.psd1`.** The build writes the manifest, exporting every function in `source/public`, and the aliases they declare. Copy its settings into the project first, as below.
- **`Export-ModuleMember`**, for the same reason.

`Get-MFDependencyTree` shows which files use which, a quick check that everything was found.

> **Only `.ps1` files are built.** A file under `source` with another extension, or none, is left out without an error. [Check it](#check-it), below, lists any the build would leave out.

### Copy your manifest's settings

`Update-MFProject` keeps them in `moduleForgeConfig.xml`, and the build puts them in each manifest:

```powershell
Update-MFProject -ModuleAuthors 'Jane Doe' -CompanyName 'Contoso' -ModuleTags 'reports','excel' `
    -ProjectUri 'https://github.com/contoso/MyModule' -LicenseUri 'https://github.com/contoso/MyModule/blob/main/LICENSE' `
    -RequiredModules @('ImportExcel')
```

`Get-Help Update-MFProject -Full` lists the rest, such as `-IconUri`, `-ExternalModuleDependencies` and `-DefaultCommandPrefix`. [RequiredModules vs ExternalModuleDependencies](../Concepts/RequiredModules_vs_ExternalModuleDependencies.md) explains the difference between those two.

**List each required module in `BuildDependencies.psd1` too**, with the version to build against and the repository it comes from. That file is what the pipelines install, and Build and Release stops when the manifest requires a module it doesn't list:

```powershell
'ImportExcel' = @{
    version = '[7.8.10, 8.0.0)'
    repository = 'PSGallery'
}
```

Each release then records the exact version it was built with. See [Build Dependencies](../Concepts/BuildDependencies.md) and [What a Module Was Built With](../Concepts/DependencyRecord.md).

**Does your module still support Windows PowerShell 5.1?** Set `Update-MFProject -MinimumPsVersion 5.1`. See [the FAQ](../faq.md#my-module-still-supports-windows-powershell-51) for what else that means.

---

## Bring your tests across

ModuleForge's tests load your source files directly, not a built module, so they're quick and measure coverage.

- **A test for each file.** `New-MFFunction -Name Get-Thing -Only Test` makes one for a file you already have, beside it, with the files it depends on already loaded. Pipe your functions to it to make several. A function that already has a test is refused, and the rest carry on:

  ```powershell
  Get-ChildItem source/public -Recurse -Filter *.ps1 | Where-Object Name -notlike '*.Tests.ps1' | New-MFFunction -Only Test
  ```

- **Tests you already have** can go beside each function, as `Get-Thing.Tests.ps1`, or in a `tests` folder at the root, which is found too. A test that imports your module's `.psd1` needs changing to load the files it tests, as the tests `New-MFFunction` makes do.
- **Tests of the built module**, such as checking what it exports, belong in the `buildTest` folder. Build and Release runs them against the finished package, and releases it only when they pass. See [Testing the Published Module](./build-test.md).

### Set a coverage target you can meet

A new project fails a pull request when coverage is below 75%. A module that arrives with few tests won't reach that on its first day, and a check that always fails teaches everyone to ignore it. Set the target at what you have now, in this branch, and raise it as tests are added:

```powershell
./scripts/Invoke-MFPester.ps1                # what coverage is now
Update-MFProject -CoverageTarget 40          # a target you meet today
```

Or keep the target and make it advice for now, with `Update-MFProject -CoverageMustPass $false`. [Deciding What a Pull Request Must Pass](./pull-request-checks.md) covers the rest, such as a target for each file.

---

## Check it

```powershell
Invoke-MFPreFlight
```

It runs the tests, lint, Project Rules, a build and the build tests, as the pipelines will. Fix anything Failed. Its **NextRelease** line says which Release choice to make, and **ReleaseNotes** previews the notes. `Invoke-MFBuildPreRelease -Import` builds the module and imports it, so you can try it as someone who installs it would.

Its **Audit** step is the one to read closely after a move. It lists:

- **files the build leaves out**, such as a script without the `.ps1` extension
- **files with no test**
- **private functions nothing calls**, often helpers the old module no longer used
- **commands the code calls that nothing provides**. A helper that was defined in your old `.psm1`, or came from a module you haven't listed, shows up here before it fails for a user

See [Checking Your Work with Preflight](./preflight.md#audit-loose-ends).

---

## Commit and release

Commit the move as a breaking change, so it heads your release notes:

```powershell
git add -A
git commit -m "feat!: builds and releases with ModuleForge" -m "BREAKING CHANGE: the module is built by ModuleForge, which writes its manifest and exports"
```

Your older commits have no prefix, so they're left out of the release notes, which only cover what's new since the newest tag anyway. From now on, give each commit a prefix: see [Commit Prefixes](../commit-prefixes.md).

Push, and open a pull request. **On GitHub, its Pester and lint checks fail, which is expected this once**: they read their settings from `main`, which doesn't have them until this merges. Once `Invoke-MFPreFlight` passes on your machine:

1. Merge the pull request anyway.
2. Run the **Execute Pester Testing** workflow by hand on `main`, from the Actions tab, and wait for it to pass. Build and Release needs a passing run, and this is the first one that can read your settings.

[The FAQ](../faq.md#the-pull-request-that-adds-moduleforge-fails-its-checks) explains why. Then run **Build and Release**:

- **With no tags**, leave **Release** at **Next Prerelease**. The first release is your start version, such as `3.0.0-prev001`.
- **With tags**, pick **New Prerelease Series: major**, as the pull request's Commit Summary and `Invoke-MFPreFlight` suggest.

Test the prerelease, then **Promote to Stable**. [Making the Most of Releases](./releases.md) covers the rhythm from there.
