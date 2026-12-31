---
layout: default
title: How a Release Is Built
parent: Concepts
nav_order: 11.5
---

# How a Release Is Built

From ModuleForge 1.6, Build and Release is three jobs: **build**, **test** and **release**. Each runs on its own machine, and one package passes between them, checked by its hash at every step.

This page explains why it's built that way, and what each job may and may not do, so you can keep the pattern when you change the workflow. For which Release choice to pick, see the [Build and Release Guide](../build-and-release.md).

---

## The problem it solves

A release pipeline does three things that don't mix well:

- **It runs code it didn't write.** The build reads your source files as text, but the build tests import your module, and your module imports its dependencies. Those are third-party modules, and code that has run on a machine can change anything later steps on that machine use.
- **It decides what ships.** Whatever file is published is what your users install.
- **It holds the token that publishes.** Pushing a tag and publishing a package need write access.

In one job, all three happen on one machine. A dependency that misbehaves during the tests could change the package after it was tested, or read the token that publishes. Splitting the run into jobs keeps them apart.

---

## The three jobs

```mermaid
flowchart LR
    B["Build\nversion, build, package\nhash the package"] -->|"package + SHA-256"| T["Test\ncheck the hash\nrun buildTest/"]
    T -->|"passed"| R["Release\ncheck the hash\ntag and publish"]
    B -->|"package + SHA-256"| R
```

| Job | What it does | What it runs | Access on GitHub |
| --- | --- | --- | --- |
| **Build** | Checks the branch and the Pester run. Works out the version. Installs the build tools and saves what the module depends on. Builds and packages. Writes [what it was built with](./DependencyRecord.md) into the manifest. Hands the package on as an artifact, with its SHA-256 as a job output | ModuleForge, and the scripts in your repository's `scripts/` folder. Your `source/` files are read as text: the module isn't imported | Read-only: `contents`, `packages` and `actions` |
| **Test** | Checks the package against the hash. Saves the dependencies again, on this machine, and checks they're the ones the manifest records. Installs the package as a user would, and runs `buildTest/` against it | Your module, its dependencies and your build tests | Read-only: `contents` and `packages` |
| **Release** | Checks the package against the same hash. Creates the tag, the release and the package on your feed. Uploads the [release identity](#the-release-identity) | Nothing from the repository. It checks nothing out and installs nothing | Write: `contents`, `packages`, and `actions` to start the PSGallery workflow |

### Three files, from ModuleForge 1.7

The release job is in files of its own, so a project can change how it releases without changing how it builds:

| File | Holds |
| --- | --- |
| `buildandrelease.yml` | The build and test jobs. It's the one you run |
| `releaseModule.yml` | What happens to the package between the tests and the release. By default, nothing. With [signing](../tutorials/signing-releases.md) turned on, it's signed and tested again |
| `finaliseRelease.yml` | The release itself: the tag, the release and the feed. Every way of releasing ends here, so the token that can write is used in one file |

It's still one run. The other two can't be started by hand. The `ReleaseBehaviour` setting chooses which `releaseModule.yml` a project has, and Build and Release stops before it builds when the file isn't the one the setting asks for.

Three things follow from that table:

- **The package is hashed before the module ever runs.** The build job finishes the package and hashes it. Only then does the test job import it, on another machine.
- **The job that runs third-party code can only read.** If a dependency did something it shouldn't during the build tests, it has no token that can tag, release or publish.
- **The job that can publish runs nothing from the repository.** It has the package, the hash, and the API. The tag is created through the API on the commit the build job built, as nothing is checked out.

---

## The hash handover

The package travels between jobs as a run artifact, `release-package`. Its SHA-256 travels separately, as a job output, which only the build job can set.

Each later job downloads the artifact, hashes the package itself, and compares. If they differ, the job stops and says so:

```text
❌ MyModule.1.3.0-prev002.nupkg has SHA-256 9b1c..., but the build job handed over 4e07....
Nothing was tested or released
```

So "what was built", "what was tested" and "what was released" are the same file, and the run proves it, where a pipeline of one job only assumes it.

The run's artifact digest, which GitHub shows beside the artifact, differs from the package's SHA-256. The artifact is a zip that holds the package, so its digest is the zip's.

---

## The build tests run before the release

Before 1.6, Build and Release was one job, and the build tests ran only after the package was published, in the optional Build Test workflow. Now the test job runs them against the finished package before anything is tagged, so a package that fails them is never released.

The test job starts from nothing: a fresh machine, the commit that was built checked out for `buildTest/` and the scripts, and the package. It registers a local repository holding only that package, and installs the module from it, as a user would from your feed. Nothing from the build job's machine is there to help it pass.

It also saves the module's dependencies again and compares each one's content with the record in the manifest. If a dependency changed between the two jobs, such as a newer version published into a pinned range, or a file changed in its repository, the run stops: what the tests would run isn't what the module was built with. See [What a Module Was Built With](./DependencyRecord.md).

The optional [Build Test workflow](../tutorials/build-test.md) still has its place. It runs after the release, and installs the module by name from your real feed, as your users will. So it tests the feed too: that the package arrived, installs, and is the one the release recorded.

---

## The release identity

The build job also writes `release.json`, a small file that says exactly which release this is:

- the tag and version, and the commit that was built
- the package's file name and SHA-256
- the SHA-256 of the `.psd1` and `.psm1` inside the package, and of the change log
- from ModuleForge 1.7, the SHA-256 of every file in the module, one hash over all of them, the SBOM's name and hash, and when it's signed, its certificate's thumbprint and the hash of the package before it was signed
- the repository, run and attempt that made it

The release job checks it against what the build job reported, and once the release exists, uploads it as the run's `release-identity` artifact. From 1.7 it's attached to the release as well, so an installed copy can be [checked against it](./VerifyingARelease.md) for as long as the release is there.

The workflows that run after a release read it from the run that started them: Build Test, Docs Update and the PSGallery release. Before 1.6 they picked the newest release from the list, which can be another release when two runs finish close together. Now each one works on the release its own run made, and can check the package it installs against the hashes in the file.

Nothing in it is secret. Any user name or password in the repository's address is left out.

---

## Dry runs

A dry run does everything except the release job. It builds, hashes, tests, and leaves the package as an artifact you can download. Where the release would be [signed](../tutorials/signing-releases.md), it signs and tests that too. So a dry run answers "would this release work?", and not only "does it build?".

---

## On Azure DevOps

The Azure DevOps pipeline has the same three jobs, in the same order, with the same checks: the hash, the dependency record, the build tests before the release, and a release job that checks out nothing.

One thing differs. Azure DevOps gives every job of a run the same build service identity, so the build and test jobs can't be made read-only the way GitHub's can. What the split gives there is the package: built and hashed on one agent, tested on another, released by a third. The build and test jobs keep the token off disk with `persistCredentials: false`, the release job checks nothing out, and the token is mapped only into the steps that call the Azure DevOps API.

See [GitHub and Azure DevOps](./GitHubAndAzureDevOps.md) for the other differences.

---

## If you change the workflow

Keep these, and the pattern holds:

- **Don't give the build or test job write access,** and don't move a publishing step into them.
- **Don't check out the repository in the release job,** or install modules there. If the release needs a new fact, have the build job work it out and pass it as an output.
- **Treat what the earlier jobs pass on as data.** The release job reads their outputs from environment variables, and never pastes them into script text.
- **Keep the hash check first** in the test and release jobs, before anything uses the package.

To add your own step that changes the package, put it in a job of its own between build and test, and hand the result on with a new hash. Then what was changed is also what was tested. Signing works the same way, after the tests, with a second test of what it signed.

---

## Related

- [Build and Release Guide](../build-and-release.md)
- [CI Security Model](./CISecurityModel.md) - the same split, on pull requests
- [What a Module Was Built With](./DependencyRecord.md)
- [Release Integrity and Checksums](./ReleaseIntegrity.md)
- [Verifying a Release](./VerifyingARelease.md)
