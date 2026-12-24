---
layout: default
title: FAQ and Troubleshooting
nav_order: 8
---

# FAQ and Troubleshooting

---

## Versioning

### I need to manually set or increase a version

Add a git tag directly and push it. ModuleForge reads the latest tag to determine the next version, so the tag must be in the exact format `Get-MFGitLatestVersion` and `Get-MFNextSemver` expect:

```text
v{MAJOR}.{MINOR}.{PATCH}              ← stable
v{MAJOR}.{MINOR}.{PATCH}-{label}v{NNN} ← prerelease
```

Examples:

```powershell
# Stable
git tag v1.3.0
git push origin v1.3.0

# Prerelease
git tag v1.3.0-prev001
git push origin v1.3.0-prev001
```

Common reasons to do this: forked repositories without an existing tag history, hotfix branches where the normal workflow can't run, or recovering from a failed/missed release.

> Make sure the tag is on the correct commit before pushing. Once pushed to a public repository, deleting and re-creating tags is disruptive to anyone who has already fetched them.

See [Module Versioning with SemVer](./Concepts/ModuleVersioning_With_SemVer.md) for the full version format rules and the zero-padded counter requirement.

---

### I want my first release to be 0.1, or 2.0, not 1.0

A project's first release is `1.0.0-prev001` by default. To start at another major version, set it before the first release:

```powershell
New-MFProject -ModuleName 'MyModule' -StartVersion 0   # a new project
Update-MFProject -StartVersion 0                       # a project that hasn't released yet
```

The first release is then `0.0.0-prev001`. The setting is kept as `startVersion` in `moduleForgeConfig.xml`, where Build and Release and `Invoke-MFPreFlight` read it. It only decides the first release: once a project has a version tag, versions carry on from that tag, and `Update-MFProject` warns that the setting won't change anything. Before ModuleForge 1.5, the first release was `1.0.1-prev001`.

---

### My prereleases are sorting or resolving incorrectly

This is almost always a case-sensitivity issue. There is a known bug in PSResourceGet where **uppercase characters in prerelease labels** cause incorrect ordering and resolution behaviour on some feeds, including Azure DevOps Artifacts.

ModuleForge defaults to the lowercase label `prev` (producing `1.2.3-prev001`) specifically to avoid this. If you have customised the prerelease label, ensure it is entirely lowercase. See [I want to use a custom prerelease label](#i-want-to-use-a-custom-prerelease-label) below.

---

### I want to use a custom prerelease label

The prerelease label is passed to `Get-MFNextSemver` via the `-PrereleaseLabel` parameter. In the Build and Release workflow, find the `Get-MFNextSemver` call and add the parameter:

```powershell
Get-MFNextSemver -PrereleaseLabel 'beta' ...
```

Keep the label **lowercase** - the PSResourceGet bug with uppercase labels will cause silent failures on some feeds.

Editing the workflow means `Get-MFProjectTemplate` reports it as changed by you, so `Update-MFProjectTemplate` leaves it alone. When ModuleForge has a newer version, `Update-MFProjectTemplate -WriteNew` writes it beside yours as a `.new` file, and you bring your change across by hand.

---

### The changelog is not generating correctly or is missing commits

Commits must start with a prefix this project knows, optionally a scope and `!`, then a colon straight after, with no space before it:

```text
feat: adds Get-Thing                ← recognised
feat(Get-Thing): adds -Force        ← recognised, listed under Get-Thing
feat!: Get-Thing returns objects    ← recognised, listed under Breaking Changes
feat : adds Get-Thing               ← NOT recognised (space before colon)
Added Get-Thing                     ← NOT recognised (no prefix)
```

`chore:`, `test:` and `ci:` are left out of release notes by default, and a commit with `skip-changelog: true` in its body is always left out. To list one of them, or leave another out, change the project's prefixes once, and releases and the docs changelog both follow:

```powershell
Update-MFProject -ChangeLogTypes @{ ci = $true }
```

`Invoke-MFPreFlight`'s Commits check names any commit that won't be in the notes, before you merge, and `Test-MFCommitMessage -Range main..HEAD` checks a branch's commits by themselves. See [Commit Prefixes](./commit-prefixes.md) for the full prefix reference.

---

### Build and Release says my branch can't release

The project's `LimitReleasesToBranches` setting names the branches a release may be built from, and the run was started on another one. It stops before anything is installed or built, so no version number is used up. Run it from a branch the setting names, or change the setting:

```powershell
(Get-MFProject).LimitReleasesToBranches            # what it allows now
Update-MFProject -LimitReleasesToBranches main     # only main
```

Names are matched with their case, and a `*` matches any run of characters, such as `release/*`. A dry run skips the check, as it releases nothing. A project made before ModuleForge 1.6 has no such setting, and builds from any branch until you add one.

---

## CI/CD and Runners

### My module is Windows-only and won't build on Ubuntu

The module does not need to *load* on Linux - the build step is a file compilation and manifest generation process that is platform-neutral. Most Windows-only modules build successfully on `ubuntu-latest` even if they cannot be imported there.

**If your tests use Windows-specific cmdlets**, wrap them with a Pester condition:

```powershell
It 'Does something Windows-specific' -Skip:($IsLinux -or $IsMacOS) {
    # test body
}
```

This lets the CI run on Linux while skipping tests that require Windows APIs, which keeps coverage reporting accurate and avoids false failures.

**To run the tests on Windows**, there's nothing to edit. Since ModuleForge 1.6, the runners are settings:

```powershell
Update-MFProject -PesterCoverageRunner Windows            # every test, and coverage, on Windows
Update-MFProject -PesterAdditionalRunners Windows, macOS  # or keep Linux, and run them there as well
```

See [Deciding What a Pull Request Must Pass](./tutorials/pull-request-checks.md#tests).

**If the build itself requires Windows** (rare - usually only if source files contain Windows-only syntax that PowerShell 7 on Linux rejects during parsing), update `runs-on` in the other workflows in your `.github/workflows/` folder, such as `buildandrelease.yml` and `scriptAnalyzerLintReport.yml`:

```yaml
runs-on: windows-latest
```

On Azure DevOps, it's `vmImage: 'windows-latest'` in each pipeline in `.azuredevops/pipelines`. The changed files then show as changed by you in `Get-MFProjectTemplate`. See [I want to add extra steps to the CI pipeline](#i-want-to-add-extra-steps-to-the-ci-pipeline).

The **CrossPlatform** Project Rules flag code that works on one platform but not another, before it reaches a runner. See [Project Rule Sets](./Concepts/ProjectRuleSets.md#crossplatform).

For guidance on writing cross-platform PowerShell, see the [PowerShell cross-platform considerations](https://learn.microsoft.com/en-us/powershell/scripting/dev-cross-plat/writing-portable-modules) documentation.

---

### My module still supports Windows PowerShell 5.1

It can. **PowerShell 7.6 is only needed where ModuleForge runs**: your machine, and the runners that test, build and release. The module it builds runs wherever your code does.

1. **Let 5.1 import it.** The manifest's `PowerShellVersion` is 7.6 by default. Lower it with `Update-MFProject -MinimumPsVersion 5.1`, or `New-MFProject -MinimumPsVersion 5.1` for a new project.
2. **Tests still run in PowerShell 7**, with Pester 6, as before. They check what your code does, but not that it runs in 5.1. If it has Windows-only code, run the workflows on Windows, as [above](#my-module-is-windows-only-and-wont-build-on-ubuntu). A Windows runner's `shell: pwsh` is still PowerShell 7.
3. **Catch what 5.1 doesn't have with the Compatibility rule set**: syntax such as `??`, and commands and .NET types added since. It runs PSScriptAnalyzer's compatibility rules on every pull request, against the version `MinimumPsVersion` names, so there are no target versions to set:

```powershell
Add-MFProjectRules -RuleSet Compatibility
```

To check against other versions or platforms as well, give a rule its own `TargetVersions` or `TargetProfiles` in `PSScriptAnalyzer/compatibility.psd1`, and those are used instead. See [Project Rule Sets](./Concepts/ProjectRuleSets.md#compatibility). The rule set came with ModuleForge 1.6. Before it, the same rules went in a settings file of your own.

---

### The pull request that adds ModuleForge fails its checks

This is expected, and it only happens once. **Merge it anyway.**

Adding the scaffold on a branch, and merging it with a pull request, is a normal way to start, and the only way when `main` is protected. On that pull request, two checks fail within seconds and most of the rest are skipped:

- **Execute Pester Testing / plan**
- **Execute PSScriptAnalyzer Review / settings**

If you added Project Rules, its **settings** check fails too.

Nothing is wrong with your code, which hasn't been checked yet. Since ModuleForge 1.6, the checks read their settings from `moduleForgeConfig.xml` on the branch you're merging **into**, so that [a pull request can't loosen its own checks](./Concepts/CISecurityModel.md#a-pull-request-cant-loosen-its-own-checks). `main` doesn't have that file until this pull request is merged.

- **Before you merge**, run `Invoke-MFPreFlight` if the pull request has code in it, such as a module you're moving to ModuleForge. It runs the same checks on your machine.
- **If `main` requires those checks**, someone who can bypass the rule has to merge it, or turn the requirement off for this one merge.
- **To release before your next pull request**, first run the **Execute Pester Testing** workflow by hand on `main`, from the Actions tab. Build and Release looks for a passing Pester run, and this pull request's failed.

Your next pull request is checked as normal. If **plan** or **settings** still fails there, it's a different problem: the failed job's log says what.

On Azure DevOps, you normally create the pipelines after the files are on `main`, so nothing runs on this pull request. If you've already set up the pipelines and branch policies, they fail for the same reason.

---

### The Build and Release workflow is blocked - no passing Pester run

Build and Release first checks that Pester passed on the code it's about to release. From 1.7, it checks Lint and Project Rules the same way, when your settings say their findings fail the check, so read `Pester` below as whichever the message names. It looks up runs by commit: the commit being released, and, when that's a pull request's merge commit, the pull request's last commit, which is what the pull request's Pester run tested. The newest finished run on either must have passed. A Pester run on another branch or pull request doesn't count, for or against.

- **`❌ The latest Pester run on <commit> didn't pass`** - fix the failing tests, merge the fix, and run again. If it was the pull request that added ModuleForge, there's nothing to fix: see [the entry above](#the-pull-request-that-adds-moduleforge-fails-its-checks).
- **`❌ No finished Pester run for <commit>`** - Pester hasn't finished on it yet, so wait for it. If the commit was pushed straight to `main`, or Pester never ran on it, run the Pester workflow by hand on `main` from the Actions tab, then run Build and Release.
- **`❌ Project Rules has to pass, but there's no .github/workflows/projectRules.yml`** - a setting asks for a check the project doesn't have. Add it, or change the setting. On Azure DevOps the message says no pipeline runs the file: create the pipeline.

Merging several pull requests before one Build and Release is fine: the newest merge's pull request is the one checked. Its Pester run didn't include the other pull requests' changes unless its branch was up to date with `main`, so turn on GitHub's **Require branches to be up to date before merging** if you want that guaranteed.

Azure DevOps has the same check from 1.7. It keeps a pull request's runs for a limited time, so a release long after the merge can find none: run the pipeline it names on the branch, then start the release again. Before 1.7 it has no such step, so use a branch policy that requires the Pester pipeline to pass before a pull request merges.

> Before ModuleForge 1.5, the check looked at the newest Pester run and the two newest commits on `main`, so merging more than one pull request, or a Pester run on another branch, could stop it. [Update your workflows](./tutorials/updating-scaffold.md) for the new check.

---

### Build and Release's Test job failed, and nothing was released

That's what it's for. Since ModuleForge 1.6, Build and Release builds the package in one job, tests it in a second, and releases it in a third, which only runs when the test job passes. So no tag, release or package exists, and no version number was used. The test job's log says which check failed:

| The step that failed | Its error | What happened | What to do |
| --- | --- | --- | --- |
| Check the package | *has SHA-256 … but the build job handed over …* | The package the test job received isn't the one the build job made | Run Build and Release again. If it repeats, treat it as an incident: see [Verifying a Release](./Concepts/VerifyingARelease.md#for-an-incident) |
| Save dependencies | *What was saved here isn't what … was built with* | A module saved for the test differs from the one the manifest records: another version, other content, or from another repository | A feed served something else between the two jobs. Check the feed, then run again |
| Build test | *Build test: … failed against …* | The built module doesn't do what `buildTest/` expects, such as a command that isn't exported | Fix it and merge. `Invoke-MFPreFlight` runs the same tests before you push |

A difference in a build tool, such as Pester, is a warning in the Save dependencies step, not a failure.

See [How a Release Is Built](./Concepts/HowAReleaseIsBuilt.md) for what each job does, and [Testing the Published Module](./tutorials/build-test.md) for the build tests.

---

### Build and Release stops at a module from another repository

Since ModuleForge 1.6, Build and Release saves what your module depends on into a folder of the run's own, then checks where each module came from. It stops, naming the module, when:

- **A listed module came from another repository than its entry names.** Correct `Repository` in `BuildDependencies.psd1`, or find out why the feed it names didn't supply it.
- **A dependency of a listed module came from another repository than that module.** If that's on purpose, list the dependency in `BuildDependencies.psd1` with its own `Repository`, so it's a choice the project has written down.
- **A module is there that the project doesn't list and nothing needs.**

That's the check that catches a public module with the same name as a private one. A repository the project's policy doesn't allow stops the run earlier, before anything installs: `(Get-MFProject).Repositories` lists the policy, the feeds and any problems.

`Install-MFProjectDependency` runs the same check on your own machine, so you can find it before the pipeline does. See [Where Builds Take Modules From](./Concepts/RepositoryPolicy.md).

---

### Azure DevOps: *TF1600011: The feed with ID 'psPackages' doesn't exist*

Build and Release can't find your feed. Either it has a different name, so set the `feed_name` parameter, or the build service can't see it. Give `<Project> Build Service (<Organization>)` the **Feed Publisher (Contributor)** role in the feed's **Permissions**. Organization-scoped feeds often need this adding by hand. Project and organization feeds both work: the pipeline finds which, before it builds, so this stops the run before it uses up a version number.

---

### Azure DevOps: *Configuring the trigger failed, edit and save the pipeline again*

This shows on the optional Build Test pipeline when its trigger can't find the Build and Release pipeline by name. Check the Build and Release pipeline is named exactly **Build and Release**, or change `source:` in `buildTest.yml` to match, including its folder. Then open the Build Test pipeline, choose **Edit**, and **Save**. See [Testing the Published Module](./tutorials/build-test.md).

---

### Azure DevOps: *Could not find dataspace with category TestManagement*

The Pester pipeline couldn't publish code coverage to the run's Code Coverage tab, because the project's **Test Plans** service is off. It's a warning, not a failure: your tests, the coverage check and the PR comment are unaffected. Turn Test Plans on under **Project settings → Overview → Azure DevOps services**, or ignore it.

---

### I want to add extra steps to the CI pipeline

Edit the relevant workflow YAML in `.github/workflows/`, or `.azuredevops/pipelines/`, directly. The scaffolded files are a starting point - they are yours to modify. Add steps before or after the existing ones as needed.

ModuleForge notices: `Get-MFProjectTemplate` reports the file as changed by you, and `Update-MFProjectTemplate` never overwrites it. When ModuleForge has a newer version, `Update-MFProjectTemplate -WriteNew` writes it beside yours as a `.new` file, for you to bring across what you want. Keeping your changes few, and together, makes that quicker. See [Updating Your Workflows and Templates](./tutorials/updating-scaffold.md).

Build and Release's three jobs depend on each other: the test and release jobs only accept the package the build job made. Before changing that workflow, read [If you change the workflow](./Concepts/HowAReleaseIsBuilt.md#if-you-change-the-workflow).

If your addition would benefit other ModuleForge users, consider [contributing it](https://github.com/adrian-andersson/ModuleForge/blob/main/CONTRIBUTING.md).

---

### Can I add `scripts/` to `.gitignore`?

No. CI runs those scripts from a fresh copy of your repository, so they have to be committed. [The Files ModuleForge Puts in Your Repository](./Concepts/FilesInYourRepository.md) says what each is for, and why it's a copy in your project.

---

### How do I upgrade my workflows and scripts to a newer ModuleForge version?

The CI/CD workflow/pipeline files, the PR template, the helper scripts in `scripts/` (such as `Invoke-MFPester.ps1`), Build Test and Project Rules are **copied into your project**. Updating the ModuleForge module itself doesn't refresh them. Since ModuleForge 1.5, two commands do:

```powershell
Update-PSResource -Name ModuleForge   # then start a new session

Get-MFProjectTemplate                 # what's current, outdated, missing, or changed by you
Update-MFProjectTemplate -WhatIf      # what an update would do
Update-MFProjectTemplate              # update it
```

`Update-MFProjectTemplate` replaces files that are unchanged from an earlier ModuleForge, adds missing ones, and leaves a file you've changed alone. Add `-WriteNew` to write ModuleForge's new version beside each of those as a `.new` file, for you to bring across what you want. It never changes `BuildDependencies.psd1`, so move its ModuleForge pin yourself.

[Updating Your Workflows and Templates](./tutorials/updating-scaffold.md) walks through it.

> **Avoid `-Force` on the scaffold commands to upgrade.** `Add-MFGithubScaffold -Force`, and the others, overwrite your files outright, losing your changes, and `Add-MFProjectScripts -Force` resets the pins in `BuildDependencies.psd1`.

Upgrading across a minor version? [What's New](./whats-new.md) lists anything to check, such as new minimum versions.

---

### I want to use GitLab, Bitbucket, or another CI platform

Only GitHub Actions and Azure DevOps are currently supported. If you need another platform, that is a great candidate for a contribution - open an issue to discuss the approach before starting work.

---

## Local Development

### I need to build the module locally

Use `Invoke-MFBuildPreRelease` from anywhere in your project. It builds the module as `0.0.0-zprev001`, then `zprev002` and on, so a local build can never be mistaken for a release, and `-Import` loads it into your session:

```powershell
Invoke-MFBuildPreRelease -Import
```

`-Version` builds a version of your choosing. PowerShell can't reload classes or enums in a session that has already imported the module, so start a new session to try changes to them. Before ModuleForge 1.5, it built your project's next prerelease, such as `1.2.0-prev004`, and needed a build to count on from.

To check everything the pipelines will, not just the build, run `Invoke-MFPreFlight`. See [Getting Started](./getting-started.md#writing-your-first-function).

---

### A build that fails leaves build/ empty, or half made

A build replaces the module in `build/` as it goes, so one that fails partway leaves nothing usable there. If something of yours reads the last good build, such as a session you test in, turn on `stageBuilds`, from ModuleForge 1.7:

```powershell
Update-MFProject -StageBuilds $true
```

A build is then made in `build/.staging`, and takes the last one's place only once it's finished. It's off unless you turn it on.

---

### Invoke-MFPreFlight takes too long while I'm working

The full preflight runs every test, with code coverage, then builds the module and runs Build Test against it, so on a large project it takes minutes. While you work, run only the tests for what you've changed, and skip the build:

```powershell
Invoke-MFPreFlight -TestScope Changed -Skip Build,BuildTest
```

`-TestScope Changed` finds the files you've changed, including ones not yet committed: since your branch left the default branch, or, on the default branch, since the last release. It runs the test beside each one, any changed test, and any test that names a changed file. Coverage is left out, as a few tests can't measure the whole project, and the Tests result lists any changed file that no test names. Lint and Project Rules still check everything.

`-TestScope Affected` runs those, and the tests for every file that uses a changed one, found from the dependency tree, so a change to a private function also runs the tests of the functions that call it. It takes a couple of seconds more, and catches a change that breaks its callers:

```powershell
Invoke-MFPreFlight -TestScope Affected -Skip Build,BuildTest
```

Run the full preflight before you open the pull request, as that's what the pipelines will run.

---

### Can I keep working while Invoke-MFPreFlight runs?

With `-Snapshot`, from ModuleForge 1.6, yes:

```powershell
Invoke-MFPreFlight -Snapshot
```

It copies the project as it is when it starts, uncommitted changes included, into a git worktree, and checks the copy. So you can edit, stash or switch branches while it runs. Its first result names the commit and the files it copied, as the result is for that state, not for anything changed since. `Invoke-MFPreFlight -RemoveSnapshots` clears any copies a stopped run left behind.

Without `-Snapshot`, a run reads the working tree as it goes, so a change made halfway through gives a result for neither state. See [Checking Your Work with Preflight](./tutorials/preflight.md).

---

### Tests pass on my machine, and fail in the pipeline with a missing or different module

Your machine has every module you've ever installed. A runner has only what the project lists. To test against what the pipelines use:

```powershell
Install-MFProjectDependency
```

It saves the modules `BuildDependencies.psd1` lists, at their pinned versions and from the repositories it names, into a folder of the project's own, and puts that folder first on this session's `PSModulePath`. Tests run in that session then import what the project pins, not whatever else is installed. `(Get-MFProject).Dependencies` shows each pin and whether this machine has it. See [Where Builds Take Modules From](./Concepts/RepositoryPolicy.md#saving-dependencies-on-your-own-machine).

See [`Invoke-MFBuildPreRelease`](./functions/Invoke-MFBuildPreRelease.md) and [`Build-MFProject`](./functions/Build-MFProject.md) for full parameter references.

---

## Testing and Code Coverage

### My tests fail to run with a code coverage or language mode error

Pester's code coverage instrumentation cannot run under **Constrained Language Mode (CLM)**. If your system enforces CLM, run the test script with coverage disabled:

```powershell
./scripts/Invoke-MFPester.ps1 -SkipCodeCoverage
```

Tests still run and still hard-fail on any failure - only the coverage measurement is skipped. The CI workflows run in Full Language Mode, so this is a local-environment concern.

---

### My code coverage dropped after upgrading ModuleForge

This is expected. As of v1.3.0, ModuleForge measures code coverage across **both** your exported functions and `source/private` - previously only the exported functions in `source/functions` were measured. Since 1.5, exported functions can also be in `source/public`, and they're measured too. If your private functions don't yet have tests, the larger denominator lowers the reported percentage even though nothing about your code got worse.

The fix is to add `*.Tests.ps1` files alongside your private functions in `source/private`, exactly as you do for exported functions. They are discovered, run, and counted automatically. See [Writing Pester Tests](./Concepts/Pester.md) for the test pattern.

---

### I want to keep my tests in a separate folder instead of alongside my functions

ModuleForge auto-detects a root-level `tests` folder (matched case-insensitively) and adds it to test discovery, so you can keep integration tests - or all your tests - there. Coverage is measured on the code in `source`, wherever its tests are. You can also point at explicit locations with `Invoke-MFPester.ps1 -TestPath`.

To have `New-MFFunction` put new tests there, rather than beside each function:

```powershell
Update-MFProject -PreferredTestFileLocation TestsFolder
```

---

## Integration with Other Tools

### I want to use PSake, Invoke-Build, Plaster, Artifactory, or my own toolchain

There is no conflict. ModuleForge is designed to be composable - use it as a dependency within your existing build toolchain and call its functions directly:

| Task | Command |
| --- | --- |
| Run Pester with coverage | `./scripts/Invoke-MFPester.ps1` |
| Compile the module | `Build-MFProject` |
| Register a local or private NuGet feed | `Register-MFLocalPsResourceRepository` |
| Add NuGet v3 feed data to the config | `Add-MFRepositoryXmlData` |

For a private Artifactory or self-hosted NuGet feed: register it as a PSResource repository with `Register-PSResourceRepository` (or `Register-MFLocalPsResourceRepository` for convenience), then use `Publish-PSResource` to push to it. Use `Add-MFRepositoryXmlData` if your feed needs NuGet v3 metadata to be embedded in the manifest.

If you build a solid integration pattern, consider contributing it as an example or a pull request.

---

## Publishing and PSResourceGet

### PSResourceGet cannot find my module

PSResourceGet uses the NuGet v3 protocol, which **does not support wildcard searches**. You must specify the exact module name:

```powershell
Find-PSResource -Name 'ExactModuleName' -Repository 'MyRepo'
```

`Find-PSResource -Name '*'` or partial name patterns will not work against NuGet v3 feeds. This is a protocol limitation, not a ModuleForge issue.

If you're looking for a prerelease, add `-Prerelease`. For private feeds, see [Using Private Package Feeds](./tutorials/private-package-feeds.md).

---

### My alias isn't exported from the built module

Manifests list exported aliases by name. ModuleForge finds them in two places in `source/functions` and `source/public`: `[Alias()]` on a function, and `Set-Alias` or `New-Alias` at the top level of a file with a **literal** name. An alias whose name comes from a variable, such as `Set-Alias -Name $name ...`, can't be listed, and the build warns that it won't be exported. Use a literal name, or `[Alias()]`. Aliases in `source/private` are never exported.

---

### I installed a module but PowerShell cannot find or load it on Linux or macOS

This is probably a case mismatch between the module's name and the folder it was installed into. NuGet is case-insensitive, so a module named `MyModule` can end up installed into a folder called `mymodule`, which PowerShell on Linux (where the filesystem is case-sensitive) cannot match when resolving `Import-Module MyModule` or `Get-Module -ListAvailable`.

Run `Resolve-MFModuleCase` from your project root after installing:

```powershell
Resolve-MFModuleCase -ModuleName 'MyModule'
```

This detects the mismatch and renames the installed folder to match the manifest name exactly. The PSGallery publish workflow calls this automatically before publishing; for local installs you may need to call it manually.

See [`Resolve-MFModuleCase`](./functions/Resolve-MFModuleCase.md) for full details. The underlying PSResourceGet issue is tracked at [PSResourceGet #305](https://github.com/PowerShell/PSResourceGet/issues/305).

---

### I cannot update a prerelease using Install-PSResource - it skips the install

This is a known constraint of how PSResourceGet handles prerelease versioning. Prerelease versions share the same installation folder as their base version - `1.0.0-prev001` and `1.0.0-prev002` both install into a folder named `1.0.0`. When you attempt to install a newer prerelease of the same base version, PSResourceGet sees that folder already exists and skips the install entirely.

The fix is to unload the module from the current session first, then reinstall using the `-Reinstall` switch:

```powershell
Remove-Module <ModuleName> -Force -ErrorAction SilentlyContinue
Install-PSResource -Name <ModuleName> -Prerelease -Reinstall
```

The `Remove-Module` step is important - omitting it can make the install appear to succeed while the session continues running the old version from memory.

If you cannot use `-Reinstall` (older PSResourceGet versions), manually deleting or renaming the `1.0.0` (example) folder from the module install path and reinstalling achieves the same result.

This is a consequence of the NuGet versioning model, not a PSResourceGet bug - prerelease qualifiers are part of the version identifier but are not reflected in the on-disk folder name.

---

### PSGallery already has that version - I published the wrong thing

PSGallery does not allow version deletion. You can **unlist** a version (it stops appearing in search results but remains installable by explicit version), but you cannot remove it entirely. Contact the [PowerShell Gallery support](https://www.powershellgallery.com/policies/Contact) if you need to take further action.

This is why the PSGallery workflow checks for a duplicate version before publishing. Verify your intended version carefully before triggering that workflow.

---

## Configuration

### I need to change my moduleForgeConfig settings

Use `Update-MFProject` to update any parameter that was originally set with `New-MFProject`:

```powershell
# Update the description and add a tag
Update-MFProject -Description 'Updated description' -ModuleTags 'powershell', 'automation'

# Update required module dependencies
Update-MFProject -RequiredModules @('Pester', 'PSScriptAnalyzer')
```

Any parameter you don't pass is left unchanged. If you need to make a change that `Update-MFProject` doesn't cover, you can edit `moduleForgeConfig.xml` directly - it is a standard PowerShell CLIXML file.

See [`Update-MFProject`](./functions/Update-MFProject.md) for the full parameter list.

---

### Should I use the manifest's `DefaultCommandPrefix` or add the prefix to function names manually?

Add the prefix directly to your function names (e.g. `Get-MFSomething`) rather than relying on `DefaultCommandPrefix` in the manifest.

Two reasons. Pester tests call functions by their exact name, so if the prefix is only applied at import time by the manifest, your tests have to account for that, adding friction and a potential source of confusion. `DefaultCommandPrefix` can also produce surprises when files are dot-sourced directly (as ModuleForge does during builds and tests) or when a caller imports the module with a different `-Prefix`. Putting the prefix in the name makes it explicit everywhere, keeps tests straightforward, and removes a class of import-time ambiguity.

---

### I want to add something to the runner environment in the scaffolded workflows

Edit the workflow YAML files in `.github/workflows/`, or `.azuredevops/pipelines/`, directly, and add whatever steps or environment setup you need. The scaffolded files are a starting point, not a locked-down configuration. See [I want to add extra steps to the CI pipeline](#i-want-to-add-extra-steps-to-the-ci-pipeline) for how ModuleForge treats your changes when it updates them.

If your addition is generic enough to be useful to other ModuleForge users, consider [raising an issue](https://github.com/adrian-andersson/ModuleForge/issues) or opening a pull request.

---

## Getting Help

### I hit a bug, have an issue, or want to request a feature

[Open an issue on GitHub](https://github.com/adrian-andersson/ModuleForge/issues). Include the ModuleForge version, the PowerShell version (`$PSVersionTable`), and enough context to reproduce the problem.

`(Get-MFVersion).Version` gives the version with its prerelease label, such as `1.6.0-prev018`, which `Get-Module` leaves out. Before ModuleForge 1.6, use `Get-Module ModuleForge | Select-Object Version, @{ n = 'Prerelease'; e = { $_.PrivateData.PSData.Prerelease } }`.
