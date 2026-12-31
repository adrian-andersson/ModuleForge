---
layout: default
title: CI Security Model
parent: Concepts
nav_order: 13
---

# CI Security Model

A CI pipeline runs code from pull requests, and it holds tokens that can push code, publish packages and comment on pull requests. The scaffolded workflows and pipelines are built so those two things never meet: **a job that runs your code gets no token worth stealing, and a job that holds a useful token never runs your code.**

This page explains the pattern, so you can keep it when you change the templates.

---

## Pull requests: code and comments are separate jobs

Pester, the PSScriptAnalyzer lint and Project Rules all run code from the pull request: your functions, your tests, and for Project Rules, your custom rules. Each is split in two:

| Job | Runs pull request code | Access |
| --- | --- | --- |
| **Runs the tests or rules** | Yes | Read-only. On GitHub, `contents: read` and nothing else. On Azure DevOps, no access token in that step |
| **Posts the comment** | Never. It doesn't check out the repository | Only what commenting needs: `pull-requests: write` on GitHub. On Azure DevOps, a separate job on a separate agent |

The results pass from one job to the other as data. The comment job treats that data as untrusted, because pull request code wrote it: it reads it from environment variables, and never pastes it into script text, where it could run as code.

Jobs that only compare numbers, such as the code coverage check, get no token at all.

### A pull request can't loosen its own checks

Which checks fail a pull request is set in `moduleForgeConfig.xml`: the coverage targets, and whether lint and Project Rules findings fail. That file is in the repository, so a pull request could change it. The workflows read it from the branch the pull request **merges into**, so a pull request is always held to the settings already agreed, and a change to them applies only once it's merged, where a reviewer has seen it.

Project Rules also lists the exceptions a pull request makes, in its comment: new suppressions, newly skipped tests, and settings loosened. See [Deciding What a Pull Request Must Pass](../tutorials/pull-request-checks.md).

---

## Build and Release: three jobs, one package

Build and Release has the highest stakes: it holds the token that tags and publishes, and it has to run your module to test it. From ModuleForge 1.6 it's three jobs, each on its own machine:

| Job | Runs | Access on GitHub |
| --- | --- | --- |
| **Build** | ModuleForge and your repository's `scripts/`. It reads `source/` as text, and never imports the module | Read-only |
| **Test** | Your module, its dependencies and your build tests, against the finished package | Read-only |
| **Release** | Nothing from the repository. It checks nothing out and installs nothing | Write: it tags, releases and publishes |

One package passes between them, with its SHA-256 as a job output. The test job and the release job each hash the package themselves and stop if it isn't the one the build job made. So the code that runs third-party modules can't publish, the job that publishes runs none of that code, and what's released is the file that was tested.

Azure DevOps gives every job of a run the same build service identity, so there the build and test jobs can't be read-only. The package is still built, tested and released on three separate agents, and checked by its hash on each.

[How a Release Is Built](./HowAReleaseIsBuilt.md) goes through each job, and what to keep if you change the workflow.

---

## Build Test: the published module never gets write access

Build Test installs the module you just published and runs its tests, so it runs your module's code. It also writes its result into your release notes, which needs write access to the repository. The same split keeps those apart:

| Job | Runs your module | Access |
| --- | --- | --- |
| **Tests the published module** | Yes | Read-only: `contents: read`, and `packages: read` to install from your feed |
| **Writes the release notes** | Never. It checks out only `moduleForgeConfig.xml`, to see whether the setting is on | `contents: write`, to edit the release |

The test job passes its results on as outputs, and the release notes job treats them as untrusted, since your module's code ran in that job: it only uses values of the expected shape. Versions must look like versions, counts must be whole numbers, and the result must be one of the known values. Anything else is shown as `unknown` or `0`, and nothing is copied into the notes as text.

---

## Docs Update: generating and pushing are separate jobs

The optional Docs Update workflow imports the module it just installed, to generate help pages from it, and then pushes a branch and opens a pull request, which needs a token of yours with write access. So it's split the same way:

| Job | Runs your module | Access |
| --- | --- | --- |
| **Generates the pages** | Yes | Read-only. It hands the changes on as a patch |
| **Opens the pull request** | Never | `DOCS_PAT`, the token you added, to push the branch and open the pull request |

The second job treats the patch as untrusted, as code from your module made it. It refuses a patch that touches `.github/`, so generated docs can never change a workflow.

---

## Release Handover: deciding is not doing

The optional [Release Handover](../tutorials/release-handover.md) starts Build and Release when a pull request merges, if someone asked for a release on the pull request. Its three jobs keep reading, deciding and starting apart:

| Job | Does | Access on GitHub |
| --- | --- | --- |
| **prepare** | On the pull request: removes the `release` label and posts a new release comment. It checks nothing out | Comments and labels only |
| **decide** | On the merge: reads the label and the reactions, checks who added them, and works out the Release choice with the merged code | Read-only |
| **start** | Starts Build and Release, and says so on the pull request. It runs no repository code | Starting a workflow, and commenting |

Only someone with write access counts, so the handover gives nobody more than running Build and Release by hand. The decision only counts if it's made after the last commit: a new commit removes the label and replaces the comment.

A workflow changed in a pull request runs its new code once the pull request merges, as any workflow triggered by a push does. So a `CODEOWNERS` entry for `.github/` matters more once the handover is on.

---

## Checkout keeps the token off disk

By default, a GitHub checkout leaves the job's token in the repository's git config, where anything the job runs afterwards can read it. The scaffolded workflows turn that off (`persist-credentials: false`), and Azure DevOps does the same with `persistCredentials: false`.

A step that needs a token gets it through its environment, never on a command line, so it's masked in the log and never pasted into script text. On Azure DevOps, the access token is mapped only into the steps that call the Azure DevOps API, such as the one that creates the tag.

The same goes for anything a pull request can influence: a branch name, a title, a comment, a test result. The templates pass those to scripts as environment variables too. Text pasted into a script is code. Text read from a variable is data.

---

## Where modules come from

A build is only as trustworthy as what it installs. From ModuleForge 1.6:

- **A repository policy.** `BuildRepositories.psd1` says where a build may take modules from. Under `Strict`, only the build tools may come from PSGallery. It's then unregistered on the runner, so nothing can fall back to it, and a module that arrives while the build tests run fails them. See [Where Builds Take Modules From](./RepositoryPolicy.md).
- **Private feeds have a token each.** A feed's token goes only to that feed's address, and only to the steps that install or save modules. The file says which secret holds it, never the token. See [Using Private Package Feeds](../tutorials/private-package-feeds.md#a-feed-that-needs-a-token).
- **Dependencies are saved for the run.** Build and Release saves each one at its pinned version, from the repository its entry names, into a folder of its own, and checks where each really came from. A module already on the runner can't stand in.
- **Actions are pinned to a commit.** The templates refer to each GitHub Action by its full commit SHA, with the version in a comment, so a tag that's moved later can't change what runs.

---

## What gets published

- **No credentials in the manifest.** The project URI usually comes from your git remote, which can contain a token. ModuleForge strips any user name, password or token from it before it goes into the manifest, and warns when it removes a password or token, as one was stored somewhere it shouldn't be.
- **Checksums for every release.** Releases list SHA256 hashes of the `.psd1` and `.psm1` inside the package, and the manifest records which ModuleForge build produced it. See [Release Integrity and Checksums](./ReleaseIntegrity.md).
- **What it was built with.** The manifest lists every dependency and build tool the release was built and tested with, each with a hash of its content. See [What a Module Was Built With](./DependencyRecord.md).
- **Explicit exports.** Manifests list exported functions and aliases by name, never `*`, so a module exports only what you wrote as public.
- **PSGallery gets only what was released.** The PSGallery workflow checks the module it installed against the release's hashes before it publishes, and stops if they differ.

---

## Tokens you add

Some optional workflows need a token: publishing to PSGallery, a docs workflow that opens pull requests, or triggering another repository's pipeline. For each one:

- **Give it the narrowest scope that works,** limited to one repository where the platform allows it. A fine-grained GitHub token for "Actions: read and write on one repository" is much safer than a classic token with `repo`.
- **Map it only into the step that uses it,** not the whole job.
- **Set an expiry,** and let the step fail clearly, or warn, when it lapses.
- **Treat custom rule folders, workflow files and `scripts/` as sensitive.** A change to them changes what runs in CI. Consider `CODEOWNERS` for `.github/`, `.azuredevops/`, `scripts/` and `PSScriptAnalyzer/`.

---

## Worth adding yourself

The templates decide what a job may do. Who may merge, who may release and who may change the pipelines are the platform's settings, and yours to set. Each platform has a page that goes through them, with links to the platform's own documentation: [Locking Down Your GitHub Repository](../tutorials/github/github-securing-your-repository.md), and [Locking Down Your Azure DevOps Project](../tutorials/azureDevOps/azureDevOps-securing-your-repository.md). Two of them, in short:

**Limit which branches can release.** By default, Build and Release runs from any branch someone picks. One setting stops a release from the wrong branch by mistake:

```powershell
Update-MFProject -LimitReleasesToBranches main
```

It's read from the branch being released, so it guards against mistakes, and not against someone who can change that branch's files. For that, use the platform's own controls, below.

**GitHub Environments.** The templates don't use [Environments](https://docs.github.com/actions/deployment/targeting-different-environments/using-environments-for-deployment) yet. For the PSGallery release workflow in particular, an environment lets you restrict releases to `main`, require a reviewer, and keep the PSGallery API key in a secret only that environment can read. A PSGallery publish can't be undone, so it's the strongest case for one.

---

## Related

- [How a Release Is Built](./HowAReleaseIsBuilt.md)
- [Where Builds Take Modules From](./RepositoryPolicy.md)
- [Verifying a Release](./VerifyingARelease.md)
- [Release Integrity and Checksums](./ReleaseIntegrity.md)
- [Project Rules](./ProjectRules.md)
- [How ModuleForge Tests Itself](./IntegrationTesting.md)
