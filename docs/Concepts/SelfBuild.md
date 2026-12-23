---
layout: default
title: ModuleForge Builds Itself
parent: Concepts
nav_order: 10
---

# ModuleForge Builds Itself

One of the original design goals for ModuleForge was that it should use itself to build, test, and release itself. Every release of ModuleForge (except the very first one) is produced by a previous release of ModuleForge.

---

## How It Works

The version that does the building is, by default, **the newest ModuleForge in its own GitHub Packages feed**: the prerelease before the one being built. The version being built is whatever is in the current source. So within a series, each prerelease is built by the one before it, and a problem in the builder shows up at the very next build.

ModuleForge's own Build and Release has one extra `dependency_source` choice for this, `github-packages-latest`, which is its default. If a prerelease turns out to be a broken builder, the run is started again with `required-resource-file`, which uses the stable version pinned in `BuildDependencies.psd1`. Your own projects don't have that choice, and build with the version they pin.

Every release walks through the same loop:

1. **Edit ModuleForge** - make source changes on a branch.
2. **Open a PR** - the Pester, lint and Project Rules workflows run automatically. Tests must pass, coverage must meet its target, and the Project Rules must be clean.
3. **Decide on the pull request whether it releases** - ModuleForge uses its own [Release Handover](../tutorials/release-handover.md). A `release` label or a 🚀 on the pull request's release comment means Build and Release runs when it merges. Several pull requests often merge before one that releases.
4. **Build a prerelease to the private feed** - ModuleForge builds a prerelease of itself, tests the package in a job of its own, and publishes it to GitHub Packages. Steps 1 to 4 repeat for as many prereleases as the series needs.
5. **Integration and user acceptance testing** - each new prerelease automatically starts builds in separate test repositories, on GitHub and Azure DevOps, which build a module with it, start one from nothing, and test the installed results. See [How ModuleForge Tests Itself](./IntegrationTesting.md). Then install the prerelease and confirm it does what the change intended.
6. **Publish the final prerelease to PSGallery** - the validated prerelease is published to the public gallery, which in turn starts a test repository that installs it from there.
7. **Promote to Stable, built *by* that prerelease** - Build and Release runs **Promote to Stable**, which rebuilds the final prerelease's commit as the stable version, with the final prerelease as the builder. This is the real bootstrap check: the code that ships as stable has to build itself, cleanly, before it's released.
8. **Push the stable release to PSGallery.**

The critical step is #7: the stable release is built by the prerelease it promotes, from the same source. The tool has to prove itself as the builder before it is trusted as the stable release.

The loop in short:

```
Edit source
  → PR: Pester + lint + Project Rules, and a decision to release or not
  → Build prerelease, with the prerelease before it → private feed, as many times as needed
  → Integration testing (automatic) + user acceptance testing
  → Publish the final prerelease → PSGallery
  → Promote to Stable, built by that prerelease (bootstrap check)
  → Push stable → PSGallery
```

---

## Two kinds of prerelease

Look at ModuleForge's version list on PSGallery and you'll see gaps, such as `prev003` then `prev007`. That's deliberate.

**Every** prerelease goes to GitHub Packages and to the GitHub release's assets. Those are for the maintainer and the test repositories, and there can be several in a day. **Only selected ones** are promoted to PSGallery, for people who opt in with `-Prerelease`. A prerelease reaches the Gallery when it's worth a wider look, and always before a stable release.

The PSGallery release doesn't rebuild anything. It installs the package that was already built and tested, checks it against the release's checksums, and republishes that exact package. So a version on PSGallery has the same hashes as the same version's GitHub release.

This is artifact promotion through channels, the way PowerShell itself does it (daily builds, previews, then GA), and .NET (nightly feeds, then previews on nuget.org), and many NuGet projects (a CI feed, then nuget.org). You can copy the pattern for your own module with the [PSGallery Release workflow](../tutorials/github/psGallery-Release-Workflow.md): release prereleases to your own feed as often as you like, and promote only the ones other people should try.

---

## Why This Matters

If ModuleForge cannot build and release itself, something in the workflow it scaffolds for other modules is broken. A successful release is implicit end-to-end validation of the full pipeline: test execution, code coverage reporting, module compilation, NuGet packaging, and PSGallery publication all have to work correctly for the release to land.

This is commonly known as dogfooding -> every function in the build chain is exercised on real source code with every release, not just in a test fixture.

---

## The Bootstrapping Constraint

Because the builder is always the *previous* release, changes to the build functions themselves are not self-tested (outside of Pester) until after they ship. During active development on core pipeline functions, the running version of ModuleForge may not yet have the capability being tested.

You can see it in ModuleForge's own release notes. They're written by the builder, so a change to how release notes are written shows up one release late. `1.5.0-prev007` added scopes to the changelog, and every change in it used one, but it was built by `1.5.0-prev006`, which didn't understand scopes and left them all out. Its notes were filled in by hand, and every release after it gets them automatically. The [test repositories](./IntegrationTesting.md) don't have this delay, as they build with the version being tested. Nor does the stable release, as it's built by its own final prerelease, so its notes, covering the whole series, are written by the code that ships.

This is a known trade-off, not a gap in the design -> it is the same constraint any self-hosting tool faces. To try and reduce the risks, ModuleForge has a comprehensive Pester suite and around 90% code coverage across both its exported and private functions.

See [Writing Pester Tests](./Pester.md) for what that scope includes and excludes.

See [From Bartender to ModuleForge](./Origin.md) for more background on why self-building was a deliberate design goal from the start.
