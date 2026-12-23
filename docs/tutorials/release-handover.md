---
layout: default
title: Releasing from a Pull Request
parent: Tutorials
nav_order: 3.5
---
# Releasing from a Pull Request

Normally a release is two visits: you merge the pull request, then you go to Actions or Pipelines and run Build and Release. The **Release Handover** makes it one. You decide on the pull request, while you're reviewing it, and Build and Release starts by itself when the pull request merges.

It's new in ModuleForge 1.6, and a new project's scaffold comes with it. Using it is optional: if nobody asks for a release on a pull request, nothing is released.

> **ModuleForge releases itself this way.** On Azure DevOps the file does nothing until you create its pipeline and let it start Build and Release: read [the Azure DevOps section](#on-azure-devops) before turning it on there.

---

## How it works

```mermaid
flowchart TD
    A(["A pull request is opened, or gets a new commit"]) --> C["The handover posts a release comment"]
    C --> D{"Someone with write access adds\nthe release label, or a 🚀"}
    D -->|"No"| M1(["Merged: nothing is released"])
    D -->|"Yes"| M2(["Merged"])
    M2 --> R["The handover works out the Release choice\non the merged commit"]
    R --> B["Build and Release starts,\nas a run of its own"]
```

1. **On every pull request**, the handover posts a **release comment**: *🚀 Release when merged*.
2. **To release on merge**, someone with write access either adds the `release` label to the pull request, or reacts to that comment with 🚀.
3. **When the pull request merges**, the handover checks who asked, works out the Release choice from the merged code, and starts Build and Release.
4. **Build and Release runs as usual**, as a run of its own. Its name says which pull request it's for and who asked.

If nobody asks, merging releases nothing, exactly as before.

---

## Turning it on

**A project made with ModuleForge 1.6 or newer already has it.** `New-MFProject -Scaffold GitHub`, or `Add-MFGithubScaffold` in a project with no workflows yet, adds `.github/workflows/releaseHandover.yml` with the others. To go without it, delete that file.

**A project from before 1.6**, or one that deleted it, turns it on by name:

```powershell
Add-MFProjectWorkflow -Name ReleaseHandover
Update-MFProjectTemplate
```

The first adds `.github/workflows/releaseHandover.yml`. The second brings Build and Release and `scripts/` up to date, as the handover needs Build and Release's `handover` input and two scripts. Commit and merge both.

Then, in either kind of project:

- **If your default branch isn't `main`**, change the `push` trigger in `releaseHandover.yml` to it.
- **Consider a `CODEOWNERS` entry for `.github/`**, so a change to a workflow needs a review. A workflow changed in a pull request runs its new code when the pull request merges.

The `release` label is created the first time the handover runs.

---

## What it will and won't do

**It only ever runs a prerelease.** The choice is the one the pull request's Commit Summary recommends: **Next Prerelease**, or a **New Prerelease Series** for the first feature or breaking change since the last stable release. It's worked out again on the merged commit, so it's right even if `main` moved while the pull request was open.

These stay manual, on purpose:

| Stays manual | Why |
| --- | --- |
| **Promote to Stable** | Shipping to everyone is a decision of its own. Run Build and Release by hand, and leave the label off |
| **Publishing to PSGallery** | A publish there can't be undone |
| **Dry runs** | They work from the pull request's branch before merging. Run Build and Release from that branch, with `dry_run` ticked |
| **Any other Release choice** | Run it by hand after merging |

---

## Who counts, and when

The handover gives nobody more than they already have.

- **Only someone with write access counts.** They could run Build and Release by hand anyway. A label or a 🚀 from anyone else is ignored, and the run's summary says so.
- **The decision must come after the last commit.** Each new commit removes the `release` label and replaces the release comment, which removes its reactions. So nobody's "yes" to an earlier version of the code carries over to a later one.
- **A label added before the release comment doesn't count,** including one added when the pull request was opened. It's removed when the comment is posted, and the comment says so. Add it again.
- **Any number of people asking still means one release.**

---

## When it doesn't release

If someone asked and nothing was released, the handover says why, in a comment on the pull request:

| It says | Because |
| --- | --- |
| Nothing counted | The label or 🚀 came from someone without write access, or before the release comment for the last commit |
| Nothing since the last version goes in the release notes | The merge held only commits the notes leave out, such as `chore` or `test`. There's nothing to release |
| `limitReleasesToBranches` allows only… | The pull request merged into a branch the project doesn't release from |
| Build and Release has no handover input | Build and Release is older than ModuleForge 1.6. Run `Update-MFProjectTemplate` |

Two more cases to know:

- **A pull request from a fork** gets no release comment. GitHub gives a fork's pull request a read-only token, so the handover can't comment or label. Release it by hand after merging.
- **A draft pull request** gets its release comment when it's marked ready for review.
- **A pull request into a branch other than `main`** gets no release comment, so there's nothing to label or react to, and merging it releases nothing. To release from another branch, name it in both `branches` lists at the top of `releaseHandover.yml`, the one for pull requests and the one for pushes, and in `limitReleasesToBranches` if you've set it.

### The workflows after the release

Build Test and Docs Update normally start when a Build and Release run completes. GitHub doesn't start them after a run the handover started: a workflow started with the repository's own token can't set off another by finishing. So after a handover release, Build and Release starts them itself, as its last steps, where the project has them. Its run summary says which it started, and each tests or documents exactly the version that run released.

A `buildTest.yml` or `docsUpdate.yml` you've changed, and kept from before 1.6.0, doesn't take the run's ID. Build and Release then starts it without one, with a warning: Build Test tests the newest version on the feed, and Docs Update documents the latest release. `Update-MFProjectTemplate -WriteNew` writes the current template beside yours, to bring the change across.

The PSGallery publish was never affected, as Build and Release has always started it directly.

---

## A walk through

1. Open a pull request with a `feat:` commit. Once its checks have run, it has three comments worth reading: the Pester results, the Commit Summary, and the release comment.
2. The Commit Summary says what a release would be, such as **New Prerelease Series: minor**, to `v1.3.0-prev001`.
3. Review the pull request. When you approve it, react to the release comment with 🚀.
4. Merge. The handover comments on the pull request:

   > **🚀 Release Handover**
   >
   > Started **New Prerelease Series: minor**, to v1.3.0-prev001, as asked for by …

5. Build and Release runs: build, test, release. The prerelease is on your feed a few minutes later.

If the last pull request of the day shouldn't release, don't react. Tomorrow's can, and its release will include today's commits.

---

## On Azure DevOps

A project made with ModuleForge 1.6 or newer already has `.azuredevops/pipelines/releaseHandover.yml`, from its scaffold. It does nothing until you take the steps below, so to go without it, create no pipeline for it, or delete the file. A project from before 1.6 adds the file by name:

```powershell
Add-MFProjectWorkflow -Name ReleaseHandover -Platform AzureDevOps
Update-MFProjectTemplate
```

Either way, Azure DevOps needs more setting up, as it doesn't run a new pipeline file by itself:

1. **Create a pipeline for the file**, as you did for the others.
2. **Add it to the default branch's branch policies as a build validation, set to Optional.** It then runs on every pull request, and never blocks one.
3. **Let the build service start Build and Release.** On Build and Release's own security page (**Pipelines → Build and Release → Manage security**), set **Queue builds** and **Edit queue build configuration** to **Allow** for the project's build service, `<Project> Build Service (<organization>)`. Azure DevOps leaves both unset, and unset means it can't. If the project doesn't limit job authorization scope to the current project, the identity is `Project Collection Build Service (<organization>)` instead.
4. **If your default branch isn't `main`**, change the trigger in the file.

It works the same way, with these differences:

| On GitHub | On Azure DevOps |
| --- | --- |
| A 🚀 reaction on the release comment | A **reply** to the release comment, holding a 🚀. Azure DevOps comments have no such reaction |
| Someone with write access | Someone with **Contribute** on the repository |
| The `release` label counts | The `release` tag doesn't count, unless you turn it on, below |
| A new commit deletes the old release comment | Azure DevOps can't delete a thread, so the old one gets a reply linking the new one, and is closed. A 🚀 there no longer counts |

**Why the tag is off by default.** Azure DevOps doesn't record who adds a tag to a pull request, or when. So the handover can't tell whether the person had Contribute, or whether they tagged it after the last commit. If your team accepts that, turn it on:

```powershell
Update-MFProject -AllowAZDTagRelease $true
```

The tag is then put down to whoever **completed** the pull request, who vouches for a tag someone else may have added.

A service identity, such as a build service, never counts as asking, on either platform.

---

## Related

- [Making the Most of Releases](./releases.md)
- [Build and Release Guide](../build-and-release.md)
- [Commit Strategy and PR Process](../Concepts/CommitStrategy_And_PRProcess.md)
- [CI Security Model](../Concepts/CISecurityModel.md#release-handover-deciding-is-not-doing)
