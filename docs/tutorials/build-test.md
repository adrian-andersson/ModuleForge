---
layout: default
title: Testing the Published Module
parent: Tutorials
nav_order: 5
---
# Testing the Published Module (Build Test)

Your Pester tests load your functions straight from `source/`. That is the right way to unit test, but it can't see what the build changes: the manifest's export lists, the compiled `.psm1`, and how the package installs. A function can pass every unit test and still be missing from the published module.

The tests in your project's `buildTest` folder close that gap. They run against the built module, installed as a user would install it.

**From ModuleForge 1.6, Build and Release runs them itself.** Its **test** job installs the finished package from a local repository holding only that package, and runs every test in `buildTest/` against it. A package that fails is never tagged or published. There's nothing to enable: a project with 1.6's Build and Release has it, on GitHub and Azure DevOps.

**For more testing, after the release, you turn on the Build Test workflow yourself.** It's optional and off until you enable it. It installs the version just published, by name, from your real package feed, so it proves the package arrived there and installs from it, and it checks the installed files against the hashes the release recorded.

| | Build and Release's test job | The Build Test workflow |
| --- | --- | --- |
| **When** | Before anything is tagged or released | After the release |
| **Tests** | The finished package, from a local repository | The published version, from your package feed |
| **If it fails** | Nothing is released | The release is already out. Its notes say the test failed |
| **To get it** | Nothing. It's part of Build and Release | Enable it, as [below](#enable-the-build-test-workflow) |

The first is the one that protects a release. The second is worth adding when the feed matters as much as the package: a private feed with its own permissions, or a module other pipelines install straight after a release.

---

## What it checks

The scaffolds add `buildTest/Module.Build.Tests.ps1`. Against the installed module, it checks:

- the module imports, and is the version its manifest says,
- every function in `source/functions` or `source/public` is exported, and no others,
- every alias declared there is exported, and no others. That means `[Alias()]` on a function, or `Set-Alias` / `New-Alias` with a literal name at the top of a file,
- every about topic in `source/about` ships, beside the manifest, and `Get-Help` finds each `en-US` one.

It works out what *should* be exported by reading your source itself, not by asking ModuleForge. So if a ModuleForge build ever drops something, this test notices. That is not hypothetical: an early 1.4 prerelease stopped exporting aliases made with `Set-Alias`, and this check caught it.

It understands a `DefaultCommandPrefix`, so `Get-Thing` is expected as `Get-<Prefix>Thing`.

---

## Enable the Build Test workflow

The test job inside Build and Release needs no enabling. To also test after the release, turn the Build Test workflow on by name, for each platform the project uses:

```powershell
Add-MFProjectWorkflow -Name BuildTest
```

It adds `buildTest.yml` to `.github/workflows`, `.azuredevops/pipelines`, or both. A project from before ModuleForge 1.5 may still have `buildTest.yml.example`, which it renames instead, keeping any changes you made to it.

### GitHub

1. Run `Add-MFProjectWorkflow -Name BuildTest`.
2. Commit `buildTest.yml`, and merge it to `main`.

That's all. It starts when a **Build and Release** run finishes successfully, and reads your repository's own GitHub Packages feed with the built-in token, so it needs no secrets.

> **After a release the [Release Handover](./release-handover.md) started, check it ran.** A Build and Release run the handover started may not start Build Test, which is [a known gap](./release-handover.md#a-known-gap-the-workflows-after-the-release). If it hasn't run, start it by hand from the Actions tab. The release itself was still tested, by Build and Release's test job.

It tests exactly the version that run released. Build and Release leaves a small file, `release.json`, as an artifact, and Build Test reads it from the run that started it, installs that version, and checks the installed `.psd1` and `.psm1` against the hashes in the file. Before 1.6 it tested the newest version on the feed, which could be another release when two runs finished close together. Started by hand, it still tests the newest.

If you renamed your Build and Release workflow, change the `workflows:` entry near the top of `buildTest.yml` to match.

### Azure DevOps

1. Run `Add-MFProjectWorkflow -Name BuildTest`, commit `buildTest.yml`, and merge it to `main`.
2. Create a pipeline for it, as you did for the others.
3. Make sure your Build and Release pipeline is named exactly **Build and Release**. Build Test finds it by name, in its `resources` section. If yours has another name or is in a folder, rename it, or change `source:` in `buildTest.yml` to match, including the folder, such as `'\MyModule\Build and Release'`.
4. If your feed isn't named `psPackages`, change the `feed_name` default in `buildTest.yml`.

It then starts when a Build and Release run finishes successfully. It needs no branch policy, as it tests what was published, not a pull request.

---

## Results in your release notes

Build Test adds a **Build Test** section to the tested version's GitHub release notes, whether its tests pass or fail:

> ## Build Test
>
> ✅ **Passed**: 26 of 26 tests passed against the published module.
>
> - Built with ModuleForge 1.5.0-prev007
> - Tested 2026-11-30 11:53 UTC, run 46413247592, linked to the run

A failure says how many tests failed, and how many test files failed to load. A run that doesn't reach its tests says **Did not finish**, and the run's log says why.

Running Build Test again replaces its section, and leaves the rest of the notes alone, including anything you've added. The section is written by a separate job that never runs your module's code: see the [CI Security Model](../Concepts/CISecurityModel.md#build-test-the-published-module-never-gets-write-access).

It's on by default. To keep your release notes as Build and Release wrote them:

```powershell
Update-MFProject -BuildTestReleaseNotes $false
```

**Azure DevOps** has no release notes, so Build Test shows the same summary on the run's **Extensions** tab instead.

> **Enabled Build Test before ModuleForge 1.5?** The release notes section comes with the new workflow template. [Update your workflows](./updating-scaffold.md) to get it.

---

## Add your own tests

Every `*.Tests.ps1` in `buildTest/` runs. Add files beside `Module.Build.Tests.ps1` that use your module the way a user would: import it by name and call its commands. Don't dot-source anything from `source/`, as the point is to test what was installed.

```powershell
# buildTest/MyModule.Build.Tests.ps1
BeforeAll {
    Import-Module MyModule -Force
}

Describe 'Published MyModule' {
    It 'Get-Greeting works once installed' {
        Get-Greeting -Name 'World' | Should -Be 'Hello, World!'
    }
    It 'reads its bundled resource file' {
        Get-WelcomeMessage | Should -Not -BeNullOrEmpty
    }
}
```

Good candidates are the things unit tests can't reach: resource files read through `$PSScriptRoot`, classes and enums used through your commands, validation attributes, and aliases.

If a `.mfignore` file leaves some of `source/public` out of the build on purpose, `Module.Build.Tests.ps1` reports those functions as missing, because it reads them from the source. Put your own checks in files of your own rather than editing it: ModuleForge keeps `Module.Build.Tests.ps1` up to date with `Update-MFProjectTemplate`, and an edited copy is left as it is, missing its updates until you merge them by hand from the `.new` file that `Update-MFProjectTemplate -WriteNew` writes.

### Modules your module needs

The build tests import your module, so every module in its `RequiredModules` has to be there. Build and Release saves them from `BuildDependencies.psd1`, so before any test runs, the build test checks that every required module is listed in that file, and fails, naming it, if one isn't. Add it, with a version and a repository:

```powershell
'ImportExcel' = @{
    version = '[7.8.0, 8.0.0)'
    repository = 'PSGallery'
}
```

---

## Run it locally

`Invoke-MFPreFlight` builds the module, as `0.0.0-zprevNNN`, and runs `buildTest/` against the build, in a new process, as its BuildTest check:

```powershell
Invoke-MFPreFlight -Skip Tests,Lint,ProjectRules
```

Or by hand: build the module, put the build folder first on `PSModulePath`, and run the folder:

```powershell
Invoke-MFBuildPreRelease
$env:PSModulePath = "$(Resolve-Path ./build)$([IO.Path]::PathSeparator)$env:PSModulePath"
Invoke-Pester ./buildTest
```

---

## Troubleshooting

| Symptom | Cause |
| --- | --- |
| **GitHub:** Build Test never runs | It isn't turned on, which `Get-MFProjectTemplate` shows as NotEnabled, or the `workflows:` entry doesn't match your Build and Release workflow's name |
| **Azure DevOps:** the Build Test pipeline shows *Configuring the trigger failed, edit and save the pipeline again* | Usually the Build and Release pipeline name didn't match `source:` when the trigger was set up. Check the name, then open the Build Test pipeline, choose **Edit**, and **Save** |
| **Azure DevOps:** *No feed named 'psPackages'* | The feed has another name, or the build service can't see it. Set `feed_name`, and give `<Project> Build Service` the **Feed Reader** role on the feed |
| A test file fails to load and the run fails, with no failed tests | A `BeforeAll` or discovery error. Build Test fails on these deliberately, rather than reporting a pass |
| Build and Release's **Test** job fails, and nothing was released | A build test failed against the package. That's the job doing its work: fix it, merge, and run Build and Release again. No version was used up |
| The **Test** job stops at *Save dependencies*, saying what was saved isn't what the version was built with | A dependency changed between the build job and the test job, such as a newer version published into a pinned range. Run Build and Release again, so both jobs see the same version. See [What a Module Was Built With](../Concepts/DependencyRecord.md#its-checked-again-before-release) |
| The build test fails naming a module in `RequiredModules` | It isn't in `BuildDependencies.psd1`. See [Modules your module needs](#modules-your-module-needs) |
| Functions reported missing that you excluded on purpose | See the `.mfignore` note above |
| **GitHub:** no Build Test section in the release notes | `buildTestReleaseNotes` is off in `moduleForgeConfig.xml`, your workflow predates 1.5, or there's no release for the tested version. The **Write the Build Test section** job's log says which |

---

## Related

- [How ModuleForge Tests Itself](../Concepts/IntegrationTesting.md): the same idea, taken further
- [Using Private Package Feeds](./private-package-feeds.md)
- [Writing Pester Tests](../Concepts/Pester.md)
