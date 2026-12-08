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

The version that does the building is, by default, the **last stable release of ModuleForge, installed from PSGallery**, as pinned in ModuleForge's own `BuildDependencies.psd1`. The version being built is whatever is in the current source. Every release walks through the same loop:

1. **Edit ModuleForge** - make source changes on a branch.
2. **Open a PR** - the Pester and PSScriptAnalyzer (lint) workflows run automatically: tests are a hard-fail gate, linting and coverage are advisory.
3. **Build a prerelease to the private repo** - once merged, ModuleForge builds a prerelease of itself and publishes it to a private PSResource feed, GitHub Packages. Steps 1 to 3 repeat for as many prereleases as the series needs.
4. **Integration and user acceptance testing** - each new prerelease automatically starts builds in separate test repositories, on GitHub and Azure DevOps, which build a module with it, start one from nothing, and test the installed results. See [How ModuleForge Tests Itself](./IntegrationTesting.md). Then install the prerelease and confirm it does what the change intended.
5. **Publish the final prerelease to PSGallery** - the validated prerelease is published to the public gallery, which in turn starts a test repository that installs it from there.
6. **Promote to Stable, built *by* that prerelease** - Build and Release runs **Promote to Stable** with `dependency_source: psgallery-prerelease`, chosen by hand. It rebuilds the final prerelease's commit as the stable version, with the final prerelease, from PSGallery, as the builder. This is the real bootstrap check: the code that ships as stable has to build itself, cleanly, before it's released.
7. **Push the stable release to PSGallery.**

The critical step is #6: the stable release is built by the prerelease it promotes, from the same source. The tool has to prove itself as the builder before it is trusted as the stable release.

The loop in short:

```
Edit source
  → PR: Pester + lint
  → Build prerelease → private feed, as many times as needed
  → Integration testing (automatic) + user acceptance testing
  → Publish the final prerelease → PSGallery
  → Promote to Stable, built by that prerelease (bootstrap check)
  → Push stable → PSGallery
```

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
