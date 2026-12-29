---
layout: default
title: Locking Down Your GitHub Repository
parent: GitHub
grand_parent: Tutorials
nav_order: 5
---
# Locking Down Your GitHub Repository

ModuleForge's workflows decide what a job may do. They don't decide who may merge, who may release, or who may change the workflows themselves. Those are GitHub's settings, and they're yours to set.

This page is the short list of what to set, in the order that matters, with a link to GitHub's own page for each. None of it is required to use ModuleForge. All of it is worth ten minutes on a module other people install.

---

## What's already done for you

- **Jobs that run your code can't write.** Each job in each workflow declares its own permissions, and the ones that run pull request code are read-only. See the [CI Security Model](../../Concepts/CISecurityModel.md).
- **A release never pushes a commit.** Build and Release creates a version tag and a release, and publishes the package. It doesn't commit to `main`, or to any branch.
- **Nothing is released by a merge alone.** A person runs Build and Release, or asks for a release on the pull request, with the [Release Handover](../release-handover.md).

So the settings below aren't there to make the workflows safe. They're there so nobody can go around them.

---

## 1. Protect `main` with a ruleset

The [getting started tutorial](./github-tutorial-01-getting-started.md#protect-the-main-branch) sets this up: a branch ruleset on `main` that requires a pull request, allows only merge commits, requires the Pester check, blocks force pushes and restricts deletions.

Add these to it once more than one person works on the module:

> **Working alone? Leave the first three off.** GitHub doesn't let you approve your own pull request, so with any of them on, a merge can wait for a review nobody can give, and you have to bypass the ruleset. That bypass covers the Pester check too, so a failed test is easy to merge past. Keep **Required approvals** at 0: changes still go through a pull request, and its checks still have to pass. Turn the three on when a second person can review.

| Rule | Why |
| --- | --- |
| **Required approvals**, at least 1, under *Require a pull request before merging* | Nobody merges their own change unread |
| **Require approval of the most recent reviewable push** | A commit added after the approval needs approving too |
| **Require review from code owners** | Turns the `CODEOWNERS` file, below, into a rule |
| **Require conversation resolution before merging** | A review comment can't be merged past |

**Keep the bypass list short.** Anyone on it can push straight to `main`, and a change pushed that way has no Pester run, so Build and Release stops at its Pester check anyway. A workflow's token isn't on the list unless you add it, so with the ruleset in place no workflow can push to `main`, whatever its permissions.

GitHub's pages: [About rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/about-rulesets), and [Available rules for rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets).

### Delete merged branches automatically

Under **Settings → General → Pull Requests**, turn on **Automatically delete head branches**. GitHub then deletes a pull request's branch once it's merged, so the branches left are the ones still in use, and nobody carries on working on one that's already merged. The commits are in `main`, and **Restore branch** on the pull request brings the branch back.

GitHub's page: [Managing the automatic deletion of branches](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-the-automatic-deletion-of-branches).

---

## 2. Protect the version tags

ModuleForge takes the version from the tags. The newest `v1.2.3` tag decides what the next release is called, Promote to Stable rebuilds the commit the last prerelease's tag is on, and the release notes are the commits between two tags. So a version tag that's moved or deleted changes what the next release is, and what an earlier one appears to have been. The ruleset on `main` doesn't cover tags: they need one of their own.

Under **Settings → Rules → Rulesets**, choose **New ruleset → New tag ruleset**, set its enforcement to **Active**, and target the pattern `v*`. Then choose:

| Rule | Set it | Why |
| --- | --- | --- |
| **Restrict updates** | On | A version tag can't be moved to another commit |
| **Restrict deletions** | On, as it is by default | A released version's tag can't be removed |
| **Block force pushes** | On, as it is by default | The same, for a forced push of the tag |
| **Restrict creations** | **Off** | Build and Release creates each version's tag, with the workflow's own token. That token isn't on the bypass list, so with this rule on, every release stops at "Create new tag" |

Leave the bypass list empty. Nothing in ModuleForge moves or deletes a version tag: a rerun of a failed release finds its tag already there, on the same commit, and leaves it.

**What this doesn't stop.** With creations allowed, anyone with write access can still push a new tag, such as `v9.0.0`, and the next release would count from it. Build and Release won't release onto a tag that's already on another commit, but it does read the tags that are there. GitHub can't tell a tag made by a workflow from one made by a person with the same access, so this comes down to who has write access, as in step 4.

**Immutable releases** are GitHub's stronger form: once a release is published, its tag can't be moved or deleted and its files can't be changed, while its notes can still be edited, which Build Test and the downstream results rely on. ModuleForge hasn't been tested with them on. Build and Release publishes the release and then attaches the package, and GitHub's advice is to attach every file before publishing, so try it in a test repository before turning it on for a real one.

GitHub's pages: [Creating rulesets for a repository](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/creating-rulesets-for-a-repository), [Available rules for rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets), and [Immutable releases](https://docs.github.com/en/code-security/supply-chain-security/understanding-your-software-supply-chain/immutable-releases).

---

## 3. Add a `CODEOWNERS` file

A change to a workflow, a script or a rule changes what runs in CI, and what counts as passing. A `CODEOWNERS` file names who must review a change to those paths. Create `.github/CODEOWNERS`:

```text
# What runs in CI, and what a pull request must pass
/.github/                 @your-org/module-maintainers
/scripts/                 @your-org/module-maintainers
/PSScriptAnalyzer/        @your-org/module-maintainers
/moduleForgeConfig.xml    @your-org/module-maintainers

# What a build installs, and where from
/BuildDependencies.psd1   @your-org/module-maintainers
/BuildRepositories.psd1   @your-org/module-maintainers
```

Use a team, or `@username` for one person. The file does nothing by itself: it takes effect once the ruleset requires review from code owners, in step 1.

This matters most with the Release Handover on, as a workflow changed in a pull request runs its new code when that pull request merges.

GitHub's page: [About code owners](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/about-code-owners).

---

## 4. Say where releases come from

Build and Release's form lets whoever runs it pick any branch. One setting stops a release from the wrong one:

```powershell
Update-MFProject -LimitReleasesToBranches main
```

A run from any other branch then stops before it builds. Dry runs still work from anywhere.

Two things to know about who can release:

- **Anyone with write access can run Build and Release**, and can ask for a release with the handover. GitHub has no finer permission for running a workflow. So who has write access is who can release: keep that list to the people who should.
- **The setting is read from the branch being released.** It guards against a mistake, not against someone who can change that branch's files. The ruleset and `CODEOWNERS` are what guard `moduleForgeConfig.xml`.

---

## 5. Tighten the Actions settings

Under **Settings → Actions → General**:

| Setting | Set it to | Why |
| --- | --- | --- |
| **Workflow permissions** | Read access for the `contents` and `packages` permissions | ModuleForge's workflows ask for what each job needs, so the default can be the least. A workflow you add later then starts with read-only too |
| **Approval for running fork pull request workflows from contributors** | Require approval, at least for first-time contributors | In a public repository, a stranger's pull request then runs nothing until you've looked at it |
| **Actions permissions** | Only the actions you use, if your organization wants an allow list | The templates pin each action to a commit SHA already. An allow list adds a second check |

GitHub's page: [Managing GitHub Actions settings for a repository](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/enabling-features-for-your-repository/managing-github-actions-settings-for-a-repository).

---

## 6. Guard the PSGallery key

If the project [publishes to PSGallery](./psGallery-Release-Workflow.md), the `PSGALLERY` secret is the most valuable thing in the repository: a version published with it can be unlisted, never taken back.

- **Scope the API key** on PSGallery to this one package, with only the push permission, and give it an expiry.
- **Consider a GitHub Environment** for the publish. The template doesn't use one, so this is a change to `psgalleryRelease.yml`, which `Update-MFProjectTemplate` then keeps as yours. An environment can hold the secret, limit it to `main`, and require a reviewer before the job runs.

GitHub's page: [Managing environments for deployment](https://docs.github.com/en/actions/deployment/targeting-different-environments/using-environments-for-deployment).

---

## 7. Turn on secret scanning

ModuleForge's [SecretsScan](../../Concepts/ProjectRuleSets.md#what-secretsscan-covers-and-what-it-doesnt) rule set is for finding problems in your module's PowerShell code. It isn't a replacement for a scan of the whole repository: it doesn't read `source/resource/`, data files, tests, workflows or the git history. GitHub's secret scanning isn't limited to PowerShell files, and reads the whole git history on every branch, with issues and pull requests. Use both.

- **Secret scanning** runs automatically, free, on public repositories.
- **Push protection** stops a commit that holds a recognised secret before it reaches the repository.

In a private repository, both need GitHub Secret Protection, which is paid.

GitHub's pages: [Secret scanning](https://docs.github.com/en/code-security/secret-scanning/introduction/about-secret-scanning), and [Push protection](https://docs.github.com/en/code-security/secret-scanning/introduction/about-push-protection).

---

## 8. Keep the pinned actions current

The templates pin each GitHub Action to a commit SHA, and `Update-MFProjectTemplate` moves those pins when ModuleForge does. For a workflow you've changed, which the update keeps as yours, Dependabot can open the pull requests instead. Add `.github/dependabot.yml`:

```yaml
version: 2
updates:
  - package-ecosystem: "github-actions"
    directory: "/"
    schedule:
      interval: "monthly"
```

GitHub's page: [Keeping your actions up to date with Dependabot](https://docs.github.com/en/code-security/dependabot/working-with-dependabot/keeping-your-actions-up-to-date-with-dependabot).

---

## A checklist

- [ ] A ruleset on `main`: pull requests only, merge commits only, Pester required, no force pushes
- [ ] Merged branches deleted automatically
- [ ] A tag ruleset on `v*`: no updates, no deletions, no force pushes, and creations left allowed
- [ ] Approvals required, and code owner review, once there's a team
- [ ] `.github/CODEOWNERS` covering `.github/`, `scripts/`, `PSScriptAnalyzer/`, `moduleForgeConfig.xml` and the two build files
- [ ] `limitReleasesToBranches` set
- [ ] Write access held only by people who may release
- [ ] Workflow permissions read-only by default, and fork pull requests needing approval
- [ ] The PSGallery key scoped to one package, with an expiry
- [ ] Secret scanning and push protection on

---

## Related

- [CI Security Model](../../Concepts/CISecurityModel.md): what each job can and can't do
- [Deciding What a Pull Request Must Pass](../pull-request-checks.md): the checks a ruleset can then require
- [Releasing from a Pull Request](../release-handover.md)
- [Where Builds Take Modules From](../../Concepts/RepositoryPolicy.md)
