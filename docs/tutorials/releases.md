---
layout: default
title: Making the Most of Releases
parent: Tutorials
nav_order: 3
---
# Making the Most of Releases

The Build and Release form asks you to make a choice every time you run it, and it isn't obvious when to change it. This page is the practical version: what to pick, and when. The [Build and Release Guide](../build-and-release.md) has the full reference.

**The short version: leave the form at Next Prerelease for almost every run.** You start a series at most once per release, and Promote to Stable once, when you ship.

> This page describes Build and Release as ModuleForge 1.6 scaffolds it. If your run is a single job, with no **Test** job before **Release**, or your form has no **allow unreleased changes**, [update your workflows](./updating-scaffold.md). [Updating an older workflow](../build-and-release.md#updating-an-older-workflow) maps the oldest form's inputs to the new choices.

---

## The form

| Input | Default | When to change it |
| --- | --- | --- |
| **Release** | Next Prerelease | Once to start a series, on the first feature (`minor`) or breaking change (`major`) since the last stable release. Once more, to **Promote to Stable**, when you ship |
| **Advanced: dependency source** | `required-resource-file` | Rarely. To try a newer ModuleForge before you pin it, use `psgallery-prerelease` |
| **Advanced: include source metadata** | On | Leave it on. It records the branch and commit in the package |
| **Advanced: feed name** *(Azure DevOps only)* | `psPackages` | Only if your feed has another name. Change the default in the pipeline file instead, so you never have to remember |
| **Advanced: allow unreleased changes** | Off | Rarely. To Promote to Stable with commits merged since the last prerelease, such as a docs-only change. See [below](#mistakes-worth-avoiding) |
| **Advanced: dry run** | Off | To see the next version, and build and test the package, without tagging or publishing anything |

The pull request template asks for the same choice, under **Release**. If whoever opened it ticked one, that's your answer. The pull request's **Commit Summary** comment works it out from the commits too, and names the version a release would get.

Not sure, and not at the pull request? Ask the project:

```powershell
(Get-MFProject).NextRelease
```

It gives the choice the commits since the last release call for, or **No release needed** when none of them would go in the release notes.

---

## The rhythm

Each release follows the same loop: a series of prereleases you test, then one stable release.

```mermaid
flowchart TD
    A(["Merge a pull request"]) --> W{"Something worth\ntesting as a build?"}
    W -->|"Not yet: more pull requests\nto come, or nothing for the notes"| A
    W -->|"Yes"| B{"First feature or breaking change\nsince the last stable release?"}
    B -->|"No: fixes, or the series\nis already started"| N["Next Prerelease"]
    B -->|"A new feature"| M["New Prerelease Series: minor"]
    B -->|"A breaking change"| J["New Prerelease Series: major"]
    N --> T["Install and test the prerelease"]
    M --> T
    J --> T
    T --> R{"Ready to ship?"}
    R -->|"Not yet"| A
    R -->|"Yes"| S["Promote to Stable"]
```

Here's how that looks over one release, starting from `1.2.3`:

| You did | Release | Result |
| --- | --- | --- |
| Merged a bug fix | Next Prerelease | `1.2.4-prev001` |
| Merged another fix | Next Prerelease | `1.2.4-prev002` |
| Merged a new function | **New Prerelease Series: minor** | `1.3.0-prev001` |
| Merged a fix to the new function | Next Prerelease | `1.3.0-prev002` |
| Tested it, ready to ship | **Promote to Stable** | `1.3.0`, rebuilt from `1.3.0-prev002`'s commit |

Two things make Next Prerelease the right default:

- **During a series, it continues it:** `1.3.0-prev001` becomes `1.3.0-prev002`.
- **After a stable release, it starts a patch series:** `1.3.0` becomes `1.3.1-prev001`. So bug fixes never need anything else.

Not sure what a choice will give you? Turn on **dry run**. The run's summary page shows the latest version, what you chose and the next version. It builds the package and runs your build tests against it, then stops before anything is tagged or published. The package is attached to the run, so you can download it and look.

### Not every merge needs a build

A prerelease is for testing something. Merging three related pull requests and then building one prerelease gives you one thing to test, and one entry in your feed, where three builds would give you three versions nobody installed.

Build and Release checks Pester, and anything else that has to pass, on the newest merge's pull request, so several merges before one build is fine. If two branches touch the same code, bring the second up to date with `main` before merging it, so its tests ran against the first.

And when a merge holds nothing for the release notes, such as a `chore` or a test-only change, there's nothing to release. `Get-MFProject` and `Invoke-MFPreFlight` say so.

### What a run does with your choice

From ModuleForge 1.6, every run is three jobs:

1. **Build** makes the package and hashes it.
2. **Test** installs that package on a fresh machine and runs your `buildTest/` tests against it.
3. **Release** tags and publishes it, once the tests pass.

So a prerelease that reaches your feed has already been installed and tested once, as a package. If the build tests fail, nothing is tagged and no version number is used up. [How a Release Is Built](../Concepts/HowAReleaseIsBuilt.md) has the detail.

### Let the pull request decide

If you'd rather not come back to the Actions tab after each merge, the optional **Release Handover** moves the decision to the pull request. Someone with write access adds a `release` label, or a 🚀 on the release comment, and Build and Release starts when the pull request merges, with the choice the Commit Summary recommends. It only ever runs a prerelease: Promote to Stable stays yours. See [Releasing from a Pull Request](./release-handover.md).

---

## Mistakes worth avoiding

- **Starting a new series on every build.** Each New Prerelease Series starts a *new* version: `1.3.0-prev001`, then `1.4.0-prev001`, then `1.5.0-prev001`. Choose it once, on the first build with the new feature, then go back to Next Prerelease.
- **Looking for a version choice when you ship.** The version was decided when the series started, so shipping is always **Promote to Stable**: `1.3.0-prev002` becomes `1.3.0`.
- **Promoting a version that's already stable.** There's no prerelease to promote, so the run stops and says so. Run Next Prerelease first. If your project really wants stable releases without a prerelease series, the [Build and Release Guide](../build-and-release.md#stable-releases-without-a-prerelease-series) shows how to turn them on.
- **Merging between the last prerelease and Promote to Stable.** Promote to Stable releases what the last prerelease tested, so if anything has been merged since, it stops and lists those commits. Run Next Prerelease, test that, then promote it. If what was merged can't affect the module, such as a docs or CI change, tick **allow unreleased changes** to promote anyway.
- **Running Build and Release before Pester has finished.** Build and Release first checks Pester passed on what it's releasing: the merged pull request's last commit, or the commit itself. Merge, wait for the pull request's Pester run, then run it. See [the FAQ](../faq.md#the-build-and-release-workflow-is-blocked---no-passing-pester-run).
- **Starting a new run after a failure.** If a run fails partway, use **Re-run failed jobs** on the same run instead. It finishes the version that run started, rather than using up another one. Before ModuleForge 1.7, do it the same day: on GitHub, the package the build job hands on was kept for one day. From 1.7 it's kept as long as your repository keeps artifacts, 90 days unless you change it.
- **Releasing from the wrong branch.** The form lets you pick any branch. If releases should only come from `main`, say so once, with `Update-MFProject -LimitReleasesToBranches main`, and a run from anywhere else stops before it builds. A project made with 1.7 or newer starts with its default branch. Dry runs still work from any branch.
- **Building a prerelease after every merge.** It works, but it fills your feed with versions nobody tested. Build when there's something to test.

---

## After the run

Each run adds a release to your repository's **Releases** page on GitHub, with:

- release notes built from your commit messages, which is why [commit prefixes](../commit-prefixes.md) matter,
- SHA256 checksums of the module's files as they are in the package, see [Release Integrity](../Concepts/ReleaseIntegrity.md),
- the `.nupkg` package, the same file the test job tested,
- if [Build Test](./build-test.md#results-in-your-release-notes) is enabled, its result, added once it has tested the published module. `Update-MFProject -BuildTestReleaseNotes $false` turns that off.

The module inside the package also carries a record of [what it was built and tested with](../Concepts/DependencyRecord.md), in its manifest, and the run leaves a `release-identity` artifact that the workflows after it read.

A prerelease's notes and a stable release's cover different ranges, and their titles say which:

- **Prerelease Change Log**: what's new since the last release, prerelease or stable, such as *Changes since v1.2.0-prev002*.
- **Complete Series Change Log**: everything since the last stable release, across the whole prerelease series, such as *Everything since v1.1.0, the last stable release, across 3 prereleases*. So the release most people install describes all of its changes, not just the last prerelease's.

Each lists breaking changes first, then new features, bug fixes and the rest. Changes with a scope, such as `feat(Get-Thing):`, are grouped under the scope, and in a stable release's notes, the changes to a scope from every prerelease in the series are grouped together:

```markdown
## Breaking Changes
- Get-LaunchCredential
  - reports the API key's length as ApiKeyCharacters, not ApiKeyLength

## New Features
- Get-LaunchSiteReport
  - the report says when it was made

## Documentation Changes
- Get-LaunchSiteReport's help says what the report holds
```

To credit each change to its author, and link the pull request it came in through, turn on attribution:

```powershell
Update-MFProject -ChangelogAttribution $true
```

Each entry then ends like this, with the pull request linked:

```markdown
- the report says when it was made _[by: Ada Lovelace in: [#10](https://github.com/owner/repo/pull/10)]_
```

It shows the author's name from git, never an @mention, so nobody is notified each time the notes are posted. Links are built from the `ProjectUri` in your config, for GitHub and Azure DevOps repositories, and a change made straight on `main` links to its commit. Only a commit's subject is shown; the link leads to the full message.

To write a past release's notes again, `Get-MFGitChangeLog -FromTag v1.2.0-prev001 -ToTag v1.2.0-prev002` gives exactly that range, and `Get-MFGitChangeLog -FromLastStable -ToTag v1.2.0` a past stable release's whole series. Only tags that are semantic versions, such as `v1.2.0` or `v1.2.0-prev002`, count as releases; others, such as `v1.2` or `v1.2.0.0`, are ignored.

Prereleases are named **Prerelease vX** and marked as pre-release there; a stable release is named **Release vX** and becomes **Latest**. The package goes to your feed either way. Every run also starts its summary page with a release plan: the latest version, your choice, and the version it built.

On Azure DevOps there's no Releases page: the run tags the commit with the version, pushes the package to your Artifacts feed, and shows a build summary, with the version, exports and checksums, on the run's **Extensions** tab. [Using Private Package Feeds](./private-package-feeds.md) covers installing it, and [Publishing to PSGallery](./github/psGallery-Release-Workflow.md) covers making a release public.

---

## Two audiences, two feeds

Prereleases and stable releases don't have to go to the same place, and a public module usually shouldn't send them there.

| Feed | Gets | For |
| --- | --- | --- |
| **Your own feed**: GitHub Packages or Azure Artifacts | Every release, prerelease or stable | You, your team and your test pipelines |
| **PSGallery** | Only the releases you choose | Everyone else |

So build prereleases to your own feed as often as the work needs, and promote to PSGallery only what other people should try: usually the final prerelease of a series, and then the stable release. The Gallery's version list then has gaps, such as `prev003` then `prev007`, and that's fine. Each version there is one somebody chose to publish.

The [PSGallery Release workflow](./github/psGallery-Release-Workflow.md) doesn't rebuild. It republishes the exact package your release made, after checking it against the release's checksums, so a version has the same hashes wherever it's installed from.

To have every **Promote to Stable** go to PSGallery by itself:

```powershell
Update-MFProject -PublishStableToPSGallery $true
```

---

## Related

- [Build and Release Guide](../build-and-release.md): every choice, and what it produces
- [How a Release Is Built](../Concepts/HowAReleaseIsBuilt.md): the three jobs behind every run
- [Releasing from a Pull Request](./release-handover.md)
- [Module Versioning with SemVer](../Concepts/ModuleVersioning_With_SemVer.md): which changes are patch, minor or major
- [Commit Prefixes](../commit-prefixes.md)
