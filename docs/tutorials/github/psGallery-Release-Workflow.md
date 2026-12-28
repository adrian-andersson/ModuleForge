---
layout: default
title: Publishing your private modules to PSGallery
parent: GitHub
grand_parent: Tutorials
nav_order: 3
---
# Publishing your private modules to PSGallery

The `psgalleryRelease.yml` workflow publishes a tagged release from your GitHub Packages feed directly to [PSGallery](https://www.powershellgallery.com/). It is an optional workflow for GitHub projects. You can run it by hand, choosing which release to publish and when, or have each stable release publish itself.

> **PSGallery is permanent.** Once a version is published it cannot be deleted, only unlisted. Publish intentionally.

So the workflow never rebuilds anything. It publishes the package Build and Release already made and tested, and only after checking the installed files against that release's checksums.

---

## Step 1 - Get the workflow file

The `psgalleryRelease.yml` workflow is one of ModuleForge's optional GitHub workflows. Turn it on by name, from your project root:

```powershell
Add-MFProjectWorkflow -Name PSGalleryRelease
```

It adds `.github/workflows/psgalleryRelease.yml`, or, in a project from before ModuleForge 1.5, renames its `psgalleryRelease.yml.example`, keeping any changes you made to it.

Commit the new file to `main` before continuing:

```text
ci: releases can be published to PSGallery
```

---

## Step 2 - Add a PSGallery API key secret

The workflow reads your PSGallery API key from a repository secret named `PSGALLERY`.

**To get your API key:**

1. Log in at [powershellgallery.com](https://www.powershellgallery.com/)
2. Go to your account settings - the **API Keys** section is on the right side of the page
3. Create a key scoped to **Push new packages and package versions** for your module (or all packages)

**To add it to your repository:**

1. Go to your repository → **Settings** → **Secrets and variables** → **Actions**
2. Click **New repository secret**
3. Name: `PSGALLERY`
4. Value: your API key
5. Save

Only the step that publishes is given the key.

### Have someone approve each publish

A version on PSGallery can't be taken back. To have a person say yes to each one, keep the key in a GitHub **environment**, rather than in the repository's secrets. From ModuleForge 1.7, the workflow has the line ready to uncomment:

1. Go to **Settings** → **Environments** → **New environment**, and name it `psgallery`.
2. Turn on **Required reviewers**, and add who may approve. Under **Deployment branches and tags**, allow only the branches you release from.
3. Add `PSGALLERY` as a secret of the environment, then delete the repository secret of the same name. A workflow on any branch can read a repository secret.
4. In `psgalleryRelease.yml`, uncomment `environment: psgallery`, and commit it.

Each run then waits for a reviewer before it's given the key, whether you started it or [Promote to Stable did](#publishing-each-stable-release-by-itself). GitHub offers required reviewers on public repositories, and on private ones with a paid plan.

The workflow is then one you've changed, so `Update-MFProjectTemplate` keeps yours when a new version comes: see [Updating Your Workflows and Templates](../updating-scaffold.md).

---

## Step 3 - Run the workflow

Navigate to **Actions → PSGallery Release → Run workflow**.

### Inputs

#### `release_selector` (required)

Which release to publish, when `tag` is empty.

| Option | What it selects |
| --- | --- |
| `latest-stable` *(default)* | The most recent release that is **not** marked as a prerelease |
| `latest-prerelease` | The most recent release that **is** marked as a prerelease |

> If you publish a prerelease version to PSGallery, it will appear there as a prerelease - hidden unless someone asks for prereleases, with `Find-PSResource -Prerelease` or `Find-Module -AllowPrerelease`. Use `latest-stable` unless you specifically intend to publish a prerelease to PSGallery.

Before ModuleForge 1.6 there was a third option, `latest-release`, which took the newest release of either kind, and was the default. It's gone, as it could publish a prerelease you hadn't meant to.

#### `tag` (optional)

The exact release to publish, such as `v1.2.0`. It's used instead of `release_selector`, so you can publish a release that's no longer the newest. Build and Release fills it in when a stable release publishes itself.

#### `run_id` (optional)

Leave it empty. Build and Release fills it in with its own run, so the workflow reads that run's `release.json`. When you run the workflow by hand, it finds the run from the tag.

#### `dependency_source` (optional)

Controls which version of ModuleForge the workflow itself uses, the same choice the Build and Release workflow has.

| Option | What it installs |
| --- | --- |
| `required-resource-file` *(default)* | The version pinned in your project's `BuildDependencies.psd1` |
| `psgallery-latest` | The latest stable ModuleForge from PSGallery |
| `psgallery-prerelease` | The latest ModuleForge from PSGallery, prereleases included |

Leave it at the default unless you are testing a ModuleForge prerelease. Before ModuleForge 1.4.0 this input was `moduleforge_release_toggle`.

---

## Publishing each stable release by itself

Once you trust the workflow, a setting has Promote to Stable start it:

```powershell
Update-MFProject -PublishStableToPSGallery $true
```

Build and Release then starts PSGallery Release as its last step, giving it the tag it just released and its own run. It does so only when all of these are true:

- the Release choice was **Promote to Stable**. A prerelease never publishes itself
- it wasn't a dry run
- `allow_unreleased_changes` wasn't ticked, as that releases commits no prerelease tested
- the repository is public. A private repository publishes itself only with `Update-MFProject -AllowPSGalleryPublishForPrivateRepo $true`, so a private module can't reach a public gallery by a setting copied from another project

Otherwise the run's summary says it didn't publish, and why. You can still run PSGallery Release by hand.

The setting is in `moduleForgeConfig.xml`, so it's reviewed in a pull request like any other change. See [Making the Most of Releases](../releases.md) for where it fits in a release.

---

## What the workflow does

1. **Chooses the release** - the one `tag` names, or the newest that matches `release_selector`
2. **Installs ModuleForge and PSResourceGet** - ModuleForge at the version `dependency_source` chooses, through `scripts/Install-MFBuildDependencies.ps1`
3. **Registers your GitHub Packages feed** as a PSResource repository using the built-in `GITHUB_TOKEN`
4. **Finds the specific version** in GitHub Packages by matching the release tag, and installs it on the runner
5. **Resolves module case** - calls `Resolve-MFModuleCase` to handle NuGet's case-insensitive install behaviour, ensuring the module folder name matches the manifest exactly for PSGallery compatibility
6. **Checks the installed files against the release notes** - `Test-MFReleaseChecksum` hashes the installed manifest and root module, and compares them with the SHA256 Checksums in that release's notes. A difference stops the run
7. **Checks them against the release identity** - `release.json`, from the Build and Release run that made the release, with `scripts/release-checks/Test-MFReleaseIdentity.ps1`. A difference stops the run. If that run's artifact has expired, it warns, and the release notes' checksums are the check
8. **Checks for duplicates** - queries PSGallery to confirm the version does not already exist; throws if it does, preventing accidental republishing
9. **Publishes to PSGallery** using `Publish-PSResource` with your `PSGALLERY` API key, from the exact folder it checked

Steps 6 and 7 are why a publish can be trusted: what reaches PSGallery is, file for file, what Build and Release built, tested and recorded. See [Release Integrity](../../Concepts/ReleaseIntegrity.md) and [Verifying a Release](../../Concepts/VerifyingARelease.md).

---

## Troubleshooting

**"No matching release found"** - No release exists that matches the selector. Check that at least one release has been created via the Build and Release workflow. With the default, `latest-stable`, there must be a stable release: a project that has only prereleases has nothing to publish yet.

**"No release tagged …"** - The `tag` you gave doesn't match a release. Tags are matched with their case, and start with `v`.

**"scripts/… is missing, so the module cannot be checked against its release"** - The workflow is newer than your project's `scripts/` folder. Run `Update-MFProjectTemplate`.

**"ModuleForge … has no Test-MFReleaseChecksum"** - The workflow is newer than the ModuleForge it installs. [Move the ModuleForge pin](../updating-scaffold.md#6-move-the-moduleforge-pin) to 1.7.0 or newer.

**The checksums don't match** - The installed files aren't the ones the release recorded. Don't publish around it. Run the workflow once more, in case the install was at fault, then follow [Verifying a Release](../../Concepts/VerifyingARelease.md#for-an-incident).

**"Version X already exists on PSGallery"** - The version tag you selected has already been published. You cannot republish the same version. Increment the version with a new Build and Release run before publishing again.

**"Module not found after install"** - The case resolution step failed. Check that `moduleForgeConfig.xml` is present and `moduleName` matches the module's manifest name exactly.

**Promote to Stable didn't publish** - The run's summary says why. Most often the repository is private, `allow_unreleased_changes` was ticked, or the setting hasn't reached the branch that was released.

**Workflow passes but module doesn't appear on PSGallery** - PSGallery indexing can take several minutes. Wait a few minutes and search again. If the module is a prerelease, use `Find-PSResource -Name YourModule -Prerelease` to find it.

---

## Verifying without publishing

To do a dry run - install and check the module without pushing to PSGallery - comment out the `Publish-PSResource` call in `psgalleryRelease.yml` temporarily and inspect the verbose output from the install step. Revert the comment before merging.
