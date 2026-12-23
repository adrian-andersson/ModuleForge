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

Two things are different from GitHub, and the steps below cover both:

- **Build and Release doesn't check Pester passed.** A required branch policy does that job, so without one, untested code can be released.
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
| **Build validation: Pester** | Required | This is the test gate. Build and Release has none of its own here |
| **Build validation: Project Rules** | Optional, or Required if the project's settings make findings fail | See [Deciding What a Pull Request Must Pass](../pull-request-checks.md) |

Microsoft's page: [Branch policies and settings](https://learn.microsoft.com/en-us/azure/devops/repos/git/branch-policies).

---

## 2. Leave the bypass permissions alone

A policy only holds for those who can't bypass it. On **Project Settings → Repositories → your repository → Security**, and on the `main` branch's own security page, check these for the build service and for your contributors:

| Permission | Should be |
| --- | --- |
| **Bypass policies when pushing** | Not set, or Deny |
| **Bypass policies when completing pull requests** | Not set, or Deny |
| **Force push (rewrite history, delete branches and tags)** | Not set, or Deny |

The build service needs **Contribute**, **Create tag**, **Read** and **Contribute to pull requests**, as the [prerequisites](./azureDevOps-preRequisites.md#part-3---grant-build-service-pr-permissions) set them, and nothing above. If someone has granted it a bypass permission to get a pipeline working, take it away again: with it, any pipeline in the project could push to `main`.

**Force push** also covers deleting tags. ModuleForge takes the version from the tags, so a deleted or moved version tag changes what the next release is called.

Microsoft's pages: [Set branch permissions](https://learn.microsoft.com/en-us/azure/devops/repos/git/branch-permissions), and [Set Git repository permissions](https://learn.microsoft.com/en-us/azure/devops/repos/git/set-git-repository-permissions).

---

## 3. Name reviewers for the pipeline files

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

## 4. Say who can release, and from where

**From where.** Build and Release's form lets whoever runs it pick any branch. One setting stops a release from the wrong one:

```powershell
Update-MFProject -LimitReleasesToBranches main
```

A run from any other branch then stops before it builds. Dry runs still work from anywhere. The setting is read from the branch being released, so it guards against a mistake. The reviewers in step 3 are what guard `moduleForgeConfig.xml`.

**Who.** Unlike GitHub, Azure DevOps can limit who runs one pipeline. On **Pipelines → Build and Release → Manage security**, **Queue builds** decides who can run it. Contributors have it by default. To keep releases to a smaller group, set it to Deny for Contributors there, and Allow for the group that releases.

If the project uses the Release Handover, the build service needs **Queue builds** and **Edit queue build configuration** on that same page, and the handover counts a 🚀 only from someone with **Contribute** on the repository. So with the handover on, anyone who can contribute can release a prerelease. Leave the `release` tag off, which is the default, unless your team accepts that Azure DevOps doesn't record who added it.

Microsoft's page: [Pipeline permissions and security roles](https://learn.microsoft.com/en-us/azure/devops/pipelines/policies/permissions).

---

## 5. Limit what a pipeline's token can reach

Under **Project Settings → Pipelines → Settings**, turn these on:

| Setting | Why |
| --- | --- |
| **Limit job authorization scope to current project for non-release pipelines** | A pipeline's token then reaches this project only, not every project in the organization |
| **Protect access to repositories in YAML pipelines** | The token reaches only the repositories the pipeline names |

With the first one on, pipelines run as `{ProjectName} Build Service ({OrganizationName})`, the account the prerequisites grant. If it was off when you followed them, you granted `Project Collection Build Service` instead: move the grants to the project's own account when you turn it on.

Microsoft's pages: [Job access tokens](https://learn.microsoft.com/en-us/azure/devops/pipelines/process/access-tokens), and [Secure your Azure Pipelines](https://learn.microsoft.com/en-us/azure/devops/pipelines/security/overview).

---

## 6. Guard the feed

Build and Release publishes to your Azure Artifacts feed, and everyone who installs the module trusts what's in it.

- **The build service** needs **Feed Publisher (Contributor)**, as the prerequisites set. Not Feed Owner.
- **People** who only install need **Feed Reader**. Keep Contributor to the build service, so a package only ever arrives through Build and Release, tested and with its checksums.

Microsoft's page: [Manage feed permissions](https://learn.microsoft.com/en-us/azure/devops/artifacts/feeds/feed-permissions).

---

## 7. Turn on secret scanning, if you have it

ModuleForge's SecretsScan rule set reads the PowerShell code in `source/`, as it is now. GitHub Advanced Security for Azure DevOps adds secret scanning across the repository, and push protection, which checks a push for exposed credentials before it lands. It's a paid add-on, so this one depends on your organization.

Microsoft's page: [Configure GitHub Advanced Security for Azure DevOps](https://learn.microsoft.com/en-us/azure/devops/repos/security/configure-github-advanced-security-features).

---

## A checklist

- [ ] Branch policies on `main`: Pester required, a minimum number of reviewers, only *Basic merge (no fast-forward)*
- [ ] No bypass or force push permission for the build service, or for contributors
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
