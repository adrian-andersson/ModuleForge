---
layout: default
title: How ModuleForge Tests Itself
parent: Concepts
nav_order: 11
---

# How ModuleForge Tests Itself

ModuleForge has a large Pester suite, and [builds and releases itself](./SelfBuild.md). Neither proves the thing that matters most: that a module **built with** a new ModuleForge works once it's published and installed.

So every ModuleForge build is also tested from the outside, by separate projects that use ModuleForge the way you do: they scaffold with it, build with it, publish with it, install the result from a real package feed, and test what they installed. This runs automatically for every build.

It earns its keep. During 1.4, a prerelease stopped exporting aliases made with `Set-Alias`. Every ModuleForge unit test passed. A test project's Build Test caught it, because it was the first thing to install a module built by that prerelease and try to call the alias.

---

## What's tested

| Test project | Proves |
| --- | --- |
| A module on **GitHub Actions** | A prerelease builds, publishes and installs a working module, before it's published anywhere public |
| The same module on **Azure DevOps** | The Azure DevOps scaffold and pipelines work, end to end |
| A **new project, from nothing** | A project ModuleForge has just created passes every `Invoke-MFPreFlight` check, and builds a module that works, from the first commit |
| [A public module, from PSGallery](https://github.com/adrian-andersson/ModuleForge.Test.Public) | The version you install from PSGallery works, through the same path you use |

The modules are AstroCmdlets from the [advanced tutorial](../tutorials/github/github-tutorial-02-full-ModuleForge-Featureset.md), so they use classes, an enum, a validation class, a private function, a resource file and an alias: the places a build is most likely to go wrong. The public one is a worked example you can read and copy.

Together with ModuleForge's own unit tests, this proves for each build that:

- projects it scaffolds have working pipelines, on GitHub and on Azure DevOps,
- a project it starts from nothing is right from the first commit,
- it builds a module that installs from GitHub Packages, Azure Artifacts and PSGallery,
- the installed module exports exactly what its source declares, including aliases,
- classes, enums, validation attributes, private functions and resource files all work once installed.

---

## When it runs

```mermaid
flowchart TD
    C["A ModuleForge prerelease is built"] --> T["The GitHub, Azure DevOps and new-project tests run, with that exact version"]
    T --> H{"All passed?"}
    H -->|"Yes, and it's ready"| I[("Published to PSGallery, by hand")]
    I --> J["The public test installs it from PSGallery"]
```

- **Every build, automatically.** Each test runs with the exact version just built, never "whatever is newest", so every result belongs to one build.
- **Every PSGallery release.** Publishing to PSGallery is a decision, not a side effect, as a PSGallery version can never be deleted. Once one is published, the public test installs it from there. If that fails, the version is unlisted.

---

## Reading the results

Every ModuleForge release on the [releases page](https://github.com/adrian-andersson/ModuleForge/releases) ends with a **Downstream testing** table, filled in as the tests finish:

| Check | Result | Notes | Updated (UTC) |
| --- | --- | --- | --- |
| AZDTest / Build | ✅ | automatic: Built and published | 12-08 10:25 |
| AZDTest / Build Test | ✅ | automatic: 28 tests passed | 12-08 10:26 |
| Docs / Update PR | ✅ | automatic: Docs PR #129 opened | 12-08 10:25 |
| Test.NewProject / From scratch | ✅ | automatic: 19 checks passed | 12-08 10:25 |
| Test.Private / Build | ✅ | automatic: Built and published | 12-08 10:25 |
| Test.Private / Build Test | ✅ | automatic: 29 tests passed | 12-08 10:26 |

So before you install a prerelease, or move your project to a new version, you can see how it did. A row only appears once its test has run, so the public test's rows appear only after a PSGallery release.

---

## Doing the same for your own modules

You probably don't need all of this. For most modules, the build tests give the most important part: checking the finished package, not just your source. From ModuleForge 1.6, Build and Release runs your `buildTest/` tests against the package [before it releases it](./HowAReleaseIsBuilt.md#the-build-tests-run-before-the-release), and the optional [Build Test](../tutorials/build-test.md) workflow runs them again afterwards, against the module as your feed serves it.

It becomes worth more when other things depend on your module, such as a shared library several teams build on, or when it needs to work on more than one platform. The idea carries over:

1. **Test what you published, not what you built.** Install from the real feed, by name, in a clean job, and test that.
2. **Add a consumer.** A separate repository that uses your module the way its users do, and has its own tests. It catches what your own tests are too close to see.
3. **Pass the exact version along.** Have your release start the consumer's pipeline, with the version it just published, so every result is tied to one build. On GitHub, a `repository_dispatch` event does this, and on Azure DevOps, the [Runs API](https://learn.microsoft.com/rest/api/azure/devops/pipelines/runs/run-pipeline).
4. **Never let a failed trigger fail the release that started it.** The release has happened either way.
5. **Keep promotion manual.** Automate the testing, and decide yourself when something goes public.
6. **Report results back to the release**, so every result is on one page. ModuleForge's own `downstreamStatus.yml` and `.github/scripts` show one way, with commit statuses.

---

## Related

- [ModuleForge Builds Itself](./SelfBuild.md)
- [Testing the Published Module (Build Test)](../tutorials/build-test.md)
- [CI Security Model](./CISecurityModel.md)
