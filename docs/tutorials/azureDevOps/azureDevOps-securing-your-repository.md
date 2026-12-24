---
layout: default
title: Locking Down Your Azure DevOps Project
parent: Azure DevOps
grand_parent: Tutorials
nav_order: 3
---
# Locking Down Your Azure DevOps Project

ModuleForge's pipelines decide what a job does. They don't decide who may merge, who may release, or who may change the pipelines themselves. Those are Azure DevOps's settings, and they're yours to set.

This page is the short list of what to set, in the order that matters, with a link to Microsoft's own page for each. Azure DevOps leaves more of this to you than GitHub does, so it matters more here.

---

## What's already done for you

- **A release never pushes a commit.** Build and Release creates a version tag and publishes the package. It doesn't commit to `main`, or to any branch.
- **Nothing is released by a merge alone.** A person runs Build and Release, or asks for a release on the pull request, with the [Release Handover](../release-handover.md#on-azure-devops).
- **The access token reaches only the steps that need it**, such as the one that creates the tag. See the [CI Security Model](../../Concepts/CISecurityModel.md).

Two things are worth knowing, and the steps below cover both:

- **Build and Release checks Pester passed only from ModuleForge 1.7.** Before that, a required branch policy is all that keeps untested code from being released. Set one either way, as it stops the code reaching `main` at all.
- **Every job of a run has the same build service identity**, and the [prerequisites](./azureDevOps-preRequisites.md) give it **Contribute** on the repository, so that it can tag. A branch policy is what stops any pipeline from pushing commits to `main` with it.

---

## 1. Put branch policies on `main`

The [getting started tutorial](./azureDevOps-tutorial-01-getting-started.md) adds two build validations: Pester as **Required**, and the lint report as **Optional**. With a required policy on the branch, every change must come through a pull request, and a direct push is refused, for people and for the build service alike.

On **Repos → Branches → `main` → Branch policies**, add:

| Policy | Set it to | Why |
| --- | --- | --- |
| **Require a minimum number of reviewers** | At least 1, with *Allow requestors to approve their own changes* off, once there's a team | Nobody merges their own change unread |
| **Check for comment resolution** | Required | A review comment can't be merged past |
| **Limit merge types** | Only *Basic merge (no fast-forward)* | A squash or a rebase loses each commit's prefix and scope from the release notes |
| **Build validation: Pester** | Required | This is the test gate. From 1.7, Build and Release checks again before it releases |
| **Build validation: Project Rules** | Optional, or Required if the project's settings make findings fail | See [Deciding What a Pull Request Must Pass](../pull-request-checks.md) |

Microsoft's page: [Branch policies and settings](https://learn.microsoft.com/en-us/azure/devops/repos/git/branch-policies).

---

## 2. Leave the bypass permissions alone

A policy only holds for those who can't bypass it. On **Project Settings → Repositories → your repository → Security**, and on the `main` branch's own security page, check these for the build service and for your contributors:

| Permission | Should be |
| --- | --- |
| **Bypass policies when pushing** | Not set, or Deny |
| **Bypass policies when completing pull requests** | Not set, or Deny |
| **Force push (rewrite history, delete branches and tags)** | Not set, or Deny. Deny for the build service, for the tags, in step 3 |

The build service needs **Contribute**, **Create tag**, **Read** and **Contribute to pull requests**, as the [prerequisites](./azureDevOps-preRequisites.md#part-3---grant-build-service-pr-permissions) set them, and nothing above. If someone has granted it a bypass permission to get a pipeline working, take it away again: with it, any pipeline in the project could push to `main`.

Microsoft's pages: [Set branch permissions](https://learn.microsoft.com/en-us/azure/devops/repos/git/branch-permissions), and [Set Git repository permissions](https://learn.microsoft.com/en-us/azure/devops/repos/git/set-git-repository-permissions).

---

## 3. Protect the version tags

ModuleForge takes the version from the tags. The newest `v1.2.3` tag decides what the next release is called, Promote to Stable rebuilds the commit the last prerelease's tag is on, and on Azure DevOps the tag is the only record in the repository of what was released. So a version tag that's moved or deleted changes what the next release is, and what an earlier one appears to have been. Branch policies don't cover tags: two repository permissions do.

On **Project Settings → Repositories → your repository → Security**:

| Permission | For | Should be | Why |
| --- | --- | --- | --- |
| **Create tag** | The build service | Allow | Build and Release creates each version's tag. The [prerequisites](./azureDevOps-preRequisites.md) set this |
| **Create tag** | Contributors | Allow by default. Not set, if only releases should make tags | Anyone who can create a tag can push `v9.0.0`, and the next release would count from it. Azure DevOps has no rule for tag names, so this is all tags or none |
| **Force push (rewrite history, delete branches and tags)** | Contributors, and the build service | Not set for Contributors. Deny for the build service | Deleting a tag needs it, and so does moving one to another commit |

Two things Microsoft's pages say that are easy to miss:

- **Whoever creates a tag can delete it**, without being given Force push. Build and Release's tags are created by the build service, so any pipeline in the project runs as the account that made them. That's why Force push is **Deny** for the build service above, not just not set. Microsoft's page doesn't say whether a Deny overrides the creator's right, so check it: see below. Nothing in ModuleForge deletes or moves a version tag. A rerun of a failed release finds its tag already there, on the same commit, and leaves it.
- **Tags have a level of their own**, **All tags**, which takes the repository's permissions unless it's given its own. Check nobody has been given Force push there.

Then try it, on a tag made for the test, not a version tag. With an account that only contributes, delete a tag someone else created: it should be refused. Then, if you can, delete a tag the build service created from a small pipeline of your own: that should be refused too, once Force push is Deny for it.

Microsoft's pages: [Use Git tags](https://learn.microsoft.com/en-us/azure/devops/repos/git/git-tags), and [Set Git repository permissions](https://learn.microsoft.com/en-us/azure/devops/repos/git/set-git-repository-permissions).

---

## 4. Name reviewers for the pipeline files

Azure DevOps has no `CODEOWNERS` file. The same thing is a branch policy: **Automatically included reviewers**, with a path filter.

A change to a pipeline, a script or a rule changes what runs in CI, and what counts as passing. Add a policy on `main` that makes a maintainers group a **Required** reviewer for these paths:

```text
/.azuredevops/*
/scripts/*
/PSScriptAnalyzer/*
/moduleForgeConfig.xml
/BuildDependencies.psd1
/BuildRepositories.psd1
```

This matters most with the Release Handover on, as a pipeline changed in a pull request runs its new code once that pull request merges.

Microsoft's page: [Branch policies and settings](https://learn.microsoft.com/en-us/azure/devops/repos/git/branch-policies), under automatically included reviewers.

---

## 5. Say who can release, and from where

**From where.** Build and Release's form lets whoever runs it pick any branch. One setting stops a release from the wrong one:

```powershell
Update-MFProject -LimitReleasesToBranches main
```

A run from any other branch then stops before it builds. Dry runs still work from anywhere. The setting is read from the branch being released, so it guards against a mistake. The reviewers in step 4 are what guard `moduleForgeConfig.xml`.

**Who.** Unlike GitHub, Azure DevOps can limit who runs one pipeline. On **Pipelines → Build and Release → Manage security**, **Queue builds** decides who can run it. Contributors have it by default. To keep releases to a smaller group, set it to Deny for Contributors there, and Allow for the group that releases.

If the project uses the Release Handover, the build service needs **Queue builds** and **Edit queue build configuration** on that same page, and the handover counts a 🚀 only from someone with **Contribute** on the repository. So with the handover on, anyone who can contribute can release a prerelease. Leave the `release` tag off, which is the default, unless your team accepts that Azure DevOps doesn't record who added it.

Microsoft's page: [Pipeline permissions and security roles](https://learn.microsoft.com/en-us/azure/devops/pipelines/policies/permissions).

---

## 6. Limit what a pipeline's token can reach

Under **Project Settings → Pipelines → Settings**, turn these on:

| Setting | Why |
| --- | --- |
| **Limit job authorization scope to current project for non-release pipelines** | A pipeline's token then reaches this project only, not every project in the organization |
| **Protect access to repositories in YAML pipelines** | The token reaches only the repositories the pipeline names |

With the first one on, pipelines run as `{ProjectName} Build Service ({OrganizationName})`, the account the prerequisites grant. If it was off when you followed them, you granted `Project Collection Build Service` instead: move the grants to the project's own account when you turn it on.

Microsoft's pages: [Job access tokens](https://learn.microsoft.com/en-us/azure/devops/pipelines/process/access-tokens), and [Secure your Azure Pipelines](https://learn.microsoft.com/en-us/azure/devops/pipelines/security/overview).

---

## 7. Guard the feed

Build and Release publishes to your Azure Artifacts feed, and everyone who installs the module trusts what's in it.

- **The build service** needs **Feed Publisher (Contributor)**, as the prerequisites set. Not Feed Owner.
- **People** who only install need **Feed Reader**. Keep Contributor to the build service, so a package only ever arrives through Build and Release, tested and with its checksums.

Microsoft's page: [Manage feed permissions](https://learn.microsoft.com/en-us/azure/devops/artifacts/feeds/feed-permissions).

---

## 8. Turn on secret scanning, if you have it

ModuleForge's [SecretsScan](../../Concepts/ProjectRuleSets.md#what-secretsscan-covers-and-what-it-doesnt) rule set is for finding problems in your module's PowerShell code. It isn't a replacement for a scan of the whole repository: it doesn't read `source/resource/`, data files, tests, pipelines or the git history. GitHub Advanced Security for Azure DevOps adds secret scanning across the repository, and push protection, which checks a push for exposed credentials before it lands. It's a paid add-on, so this one depends on your organization. Without it, run an open source scanner, such as [gitleaks](https://github.com/gitleaks/gitleaks), in a pipeline of your own.

Microsoft's page: [Configure GitHub Advanced Security for Azure DevOps](https://learn.microsoft.com/en-us/azure/devops/repos/security/configure-github-advanced-security-features).

---

## A checklist

- [ ] Branch policies on `main`: Pester required, a minimum number of reviewers, only *Basic merge (no fast-forward)*
- [ ] No bypass or force push permission for the build service, or for contributors
- [ ] Force push set to Deny for the build service, so the version tags it creates can't be deleted or moved
- [ ] Automatically included reviewers for `.azuredevops/`, `scripts/`, `PSScriptAnalyzer/`, `moduleForgeConfig.xml` and the two build files
- [ ] `limitReleasesToBranches` set
- [ ] **Queue builds** on Build and Release held by the people who may release
- [ ] Job authorization scope limited to the current project
- [ ] The feed's Contributor role held only by the build service

---

## Related

- [CI Security Model](../../Concepts/CISecurityModel.md): what each job can and can't do
- [GitHub and Azure DevOps](../../Concepts/GitHubAndAzureDevOps.md): where the two differ, and why
- [Deciding What a Pull Request Must Pass](../pull-request-checks.md)
- [Releasing from a Pull Request](../release-handover.md#on-azure-devops)
- [Where Builds Take Modules From](../../Concepts/RepositoryPolicy.md)
