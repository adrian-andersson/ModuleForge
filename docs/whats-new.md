---
layout: default
title: What's New
nav_order: 9
---

# What's New

The headline features of each ModuleForge release. Every release, including prereleases, has full, automatically generated release notes on the **[GitHub releases page](https://github.com/adrian-andersson/ModuleForge/releases)**, built from its commit messages.

---

## 1.5.0

Released on 10 December 2026, after twenty prereleases. It's about the day-to-day of working on a module, for people and AI assistants alike. Install it with `Install-PSResource ModuleForge`. [Upgrading from 1.4.1](#upgrading-from-141) lists what to change in a project.

**Keep your workflows, scripts and rules up to date**
- **`Get-MFProjectTemplate`** checks every file ModuleForge gave your project, the workflows, pull request template, `scripts/`, Build Test and Project Rules, and says whether each is current, outdated, missing, or changed by you.
- **`Update-MFProjectTemplate`** updates the outdated ones and adds the missing ones. A file you've changed is left alone, with ModuleForge's new version written beside it as a `.new` file, to compare. No more re-scaffolding with `-Force` and hand-merging. See [Updating Your Workflows and Templates](./tutorials/updating-scaffold.md).
- **`Add-MFProjectWorkflow -Name BuildTest`** turns on an optional workflow by name: `BuildTest`, `ProjectRules`, `DocsUpdate` or `PSGalleryRelease`, or switches between the short and detailed pull request templates. Turning on `DocsUpdate` pins PlatyPS in `BuildDependencies.psd1`, as only that workflow needs it.
- **`.example` files left from an earlier ModuleForge are reported**, as Leftover, by `Get-MFProjectTemplate`, `Get-MFProject` and `Invoke-MFPreFlight`, each with what to do: delete it, or turn its workflow on with `Add-MFProjectWorkflow`, which keeps your changes. `Update-MFProjectTemplate` warns about them, and leaves deleting them to you.

**Check everything before a pull request**
- **`Invoke-MFPreFlight`** runs what the pull request and release pipelines will, locally, each in a new process: the tests, lint, Project Rules, a build, and Build Test against it. It also checks your commit subjects will be in the release notes, warns when templates are out of date, says which Release choice to make, and previews the release notes. `-FailOnError` makes it usable in a git hook. A progress bar shows which check it's on and how far through it is, and each result has a Duration.
- **It says why tests failed**: each failed test's file, line and error, with the Expected and But was values, and any test file that didn't run, such as one that fails to load. It also warns when a newer ModuleForge is on PSGallery, with the command to update.
- **`Invoke-MFPreFlight -TestScope Changed`** runs only the tests for the files you've changed, for a quick check while you work: `Invoke-MFPreFlight -TestScope Changed -Skip Build,BuildTest`. See [the FAQ](./faq.md#invoke-mfpreflight-takes-too-long-while-im-working).
- **`Invoke-MFPreFlight -TestScope Affected`** also runs the tests for everything that uses a changed file, found from the dependency tree, so a change to a private function runs the tests of the functions that call it too. Both list any changed script under `source` that no test names.
- **`Invoke-MFBuildPreRelease -Import`** builds the module as `0.0.0-zprev001`, then `zprev002` and on, and imports it into your session, so you can try your changes straight away, with a version no release can have. Validation attributes load too, as they would for any import.
- **`Get-MFProject`** shows where the project stands in about a second: its settings, the latest and last stable versions, the next Release choice, and its templates, listing only those that need a look.

**Pull request comments that say more**
- **A Commit Summary on every pull request**, from the lint workflow: how many commits have each prefix, any with no prefix the project knows, to check, the Release choice they call for, and a preview of their release notes. Its Release choice counts only the commits with a prefix it knows, and says how many it couldn't. It runs `scripts/Get-MFCommitSummary.ps1`, without installing ModuleForge.
- **The Pester comment leads with what failed**: each failed test, its file and its error, with the Expected and But was values, then any test files that couldn't run, with skipped tests listed below. Its badge now says it's about coverage, so a run with failed tests no longer reads as good news.
- **One comment each, updated with each push**, on GitHub and Azure DevOps: Pester, lint, Project Rules and the Commit Summary. Each one's Runtime Info is collapsed, so the results lead. On Azure DevOps, coverage is in the Pester comment, rather than a comment of its own.

**Ready for AI assistants**
- **`Add-MFConventions`**, or `New-MFProject -AddConventions`, adds `CONVENTIONS.md`: the project's rules, with samples, for contributors and AI assistants, plus a **Project facts** block that ModuleForge keeps up to date from your settings. It adds an `AGENTS.md` pointing to it, which many AI tools read first.
- **`Get-Help about_ModuleForge`** sets out the workflow, from inside the module.
- **`Test-MFCommitMessage`** checks a commit message before you commit it: whether the release notes will list it, and under which heading, or why not, with a fix for a prefix they don't know, such as `feature:` to `feat:`.
- **`-AsJson`** on `Invoke-MFPreFlight`, `Get-MFProject`, `Get-MFProjectTemplate` and `scripts/Invoke-MFPester.ps1` gives every field as JSON, for a script or an assistant to read without a table cutting anything off. `Get-MFProject`'s includes the version tags and the commits behind the next Release choice.
- **`Invoke-MFPreFlight` says where lint and Project Rules findings are**: each one's file, line and rule, in the Detail, so they can be fixed without running the analyzer again.
- **A shorter `CONVENTIONS.md`** for new projects, about 700 words fewer, linking to these docs for how ModuleForge's workflows, upgrades and releases work, rather than explaining them in every project.
- **`Write-MFModuleDocs -LlmsTxt`** also writes `llms.txt`, listing every function with its synopsis, and `llms-full.txt`, every function page in one file, for AI tools to read your module's docs.
- See [Working with AI](./working-with-ai.md).

**About topics for your module**
- Put `about_*.help.txt` files in `source/about/en-US/`, and they ship with the module, where `Get-Help` finds them. New projects get the folder, and Build Test checks each topic ships.

**Stable release notes that describe the whole series**
- A stable release's notes list everything since the last stable release, across all of its prereleases, under **Complete Series Change Log**. Before, Promote to Stable listed only what was new since the last prerelease, which was often nothing.
- A prerelease's notes stay what's new since the last release, under **Prerelease Change Log**, and each says where it starts. On GitHub, prereleases are named **Prerelease vX**.
- **`Get-MFGitChangeLog -FromLastStable`**, **`-FromTag`** and **`-ToTag`** give any range, such as a past release's notes to write again. See [Making the Most of Releases](./tutorials/releases.md#after-the-run).

**`New-MFFunction`**
- Makes a function, private function, class, enum or validator, with its test, ready to fill in: `New-MFFunction -Name Get-Thing`. It refuses a name already in your project, and an unapproved verb, suggesting the nearest approved ones. See [Getting Started](./getting-started.md#writing-your-first-function).
- **`Update-MFProject -PreferredTestFileLocation TestsFolder`** puts new tests in a `tests` folder rather than beside each function.
- **`-Only Function`** makes just the function, and **`-Only Test`** just the test, for code you've already written, with the files it depends on loaded in its `BeforeAll`. Pipe files to it to make several, such as after moving a module across. `-SkipDependency` leaves the list for you to fill in.

**`source/public` for exported functions**
- **New projects keep exported functions in `source/public`**, the usual layout in the PowerShell community.
- Projects made before keep `source/functions`, which still works. The build, tests, linting and Project Rules read both, so you can move across gradually. **`Update-MFProject -PreferredPublicFolder Public`** makes `New-MFFunction` use `public`.

**Promote to Stable releases what you tested**
- **Promote to Stable rebuilds the last prerelease's commit**, so the stable version is the code you tested, and the run's summary says so. If anything was merged since the last prerelease, it stops and lists those commits, as no prerelease has tested them. **`allow_unreleased_changes`** promotes anyway, for a change such as docs. See [the Build and Release Guide](./build-and-release.md#promote-to-stable-releases-what-you-tested).
- **The Pester gate checks the code being released.** On GitHub, Build and Release looks up the Pester runs for the commit it's releasing, or the merged pull request's last commit, so merging several pull requests before a build, or a Pester run on another branch, no longer stops it.
- **Promote to Stable checks for untested commits before installing anything**, so it stops in seconds.
- **Protect your main branch.** The GitHub welcome message and [tutorial](./tutorials/github/github-tutorial-01-getting-started.md#protect-the-main-branch) suggest a ruleset that requires Pester to pass and merge commits, so every change is tested and reaches the release notes.

**Choose where versions start**
- **A new project's first release is `1.0.0-prev001`**, not `1.0.1-prev001`. **`New-MFProject -StartVersion 0`**, or `Update-MFProject -StartVersion` before the first release, starts at another major version, such as `0.0.0-prev001`. A full version, such as `-StartVersion 2.5.0`, starts there, for a module moving to ModuleForge.

**Bringing modules you already have**
- **[Bringing an Existing Module to ModuleForge](./tutorials/migrating-existing-module.md)** moves a module across, keeping the versions you've published: where each file goes, your manifest's settings, your tests, and starting at a new major version, from your tags or without them.
- **Windows PowerShell 5.1:** PowerShell 7.6 is only needed to build. The module you make can support 5.1, and [the FAQ](./faq.md#my-module-still-supports-windows-powershell-51) shows a Project Rules settings file that checks your code works there.

**Choose which commits your release notes list**
- **`Update-MFProject -ChangeLogTypes @{ ci = $true }`** lists `ci:` commits, `@{ docs = $false }` leaves `docs:` out, and `@{ security = 'Security Fixes' }` adds a prefix of your own. It's kept in your config, so releases and the docs changelog both follow it, with no change to your workflows. See [Commit Prefixes](./commit-prefixes.md#choosing-the-prefixes-for-your-project).
- **`ci:` is a known prefix**, left out by default like `chore:` and `test:`.

**Release notes that say more**
- **Breaking changes come first.** Mark a change with `!`, such as `feat!:`, or a `BREAKING CHANGE:` line in its body, and it heads the release notes under **Breaking Changes**.
- **Scopes group related changes.** `feat(Get-Thing): adds -Force` is listed under a `Get-Thing` bullet, with the other changes to it. Changes without a scope are listed as before.
- **Credit each change, if you like.** `Update-MFProject -ChangelogAttribution $true` ends each entry with its author and the pull request it came in through, linked on GitHub and Azure DevOps.
- `skip-changelog: true` in a commit's body leaves it out, and squash merges keep their prefix.
- See [Commit Prefixes](./commit-prefixes.md) and [Making the Most of Releases](./tutorials/releases.md#after-the-run).

**Build Test results in your release notes**
- Build Test adds its result, the ModuleForge version that built the module, and a link to the run, to the tested version's GitHub release, including when tests fail. Azure DevOps shows the same summary on the run's Extensions tab. `Update-MFProject -BuildTestReleaseNotes $false` turns it off, without changing the workflow. See [Testing the Published Module](./tutorials/build-test.md#results-in-your-release-notes).

**More Project Rules**
- **CrossPlatform** flags code that only works on some platforms: `\` in paths, Windows-only, or Linux and macOS-only, environment variables, commands and tools, registry paths, `.exe`, and paths whose case doesn't match your files.
- **SecretsScan** flags tokens, API keys, private keys and passwords written into your code, without showing the secret in the report.
- **HelpExamples** also flags a help example that uses a parameter its function doesn't have, such as one renamed since the example was written.
- See [Project Rule Sets](./Concepts/ProjectRuleSets.md#crossplatform).

**Builds you can trace back to their source**
- The manifest records the commit, branch and CI run a module was built from, for builds in GitHub Actions or Azure Pipelines, in one `PrivateData.ModuleForge` section with the ModuleForge version, hashes and build date.
- **`sourceProvenance`** keeps private repository names out of published modules by default. See [Release Integrity](./Concepts/ReleaseIntegrity.md#which-moduleforge-built-it-and-from-what).

**Builds that can't silently drop a file**
- A source file that can't be read or parsed, such as a locked file or a syntax error, now fails the build, naming the file and line. Before, its functions were left out and the build still succeeded.
- The build also checks every source function made it into the module, and every public function is exported.

**Fixes**
- **`Get-MFGitChangeLog`** orders releases by version, not by date, so two releases from the same commit are no longer listed out of order, and lists sections in reading order.
- The build reads class files as classes when the project is stored under a folder named `private` or `functions`, such as macOS's temporary folder.
- **Only semantic versions count as releases.** Version tags are read exactly as [Semantic Versioning](https://semver.org) writes them, such as `v1.2.0` or `v1.2.0-prev002`. Tags such as `v1.2`, `01.2.0` or `v1.2.0.0` are ignored, where before `v1.2` could be taken as the newest release, and `v1.2.0.0` stopped `Get-MFGitLatestVersion`. `Get-MFNextSemver -Version` likewise refuses `1.2` and `1.2.0.0`.
- New projects get a `.gitignore` with `/build/` and `coverage.xml`, so a local build doesn't show up as changes. It ignores only the build folder at the root, not a source folder named `build`.
- **`scripts/Install-MFBuildDependencies.ps1` tries an install twice more** after a brief outage of the feed, such as a 502 from PSGallery, rather than failing the run.
- The **CrossPlatform** rule no longer reads a web address in a string as a path with the wrong case.
- **`scripts/Invoke-MFPester.ps1`** runs the tests `New-MFFunction` puts beside classes, enums and validation attributes, as the Pester workflows do.
- **`Add-MFGithubScaffold`**, run again, warns only about files you've changed from ModuleForge's templates, as `Add-MFAzureDevOpsScaffold` does.
- **`CONVENTIONS.md`'s Project facts stay up to date** when `Add-MFProjectWorkflow`, `Add-MFProjectRules`, `Update-MFProject` or a scaffold changes what they list.
- **`Invoke-MFPreFlight`** reads a prerelease pin in `BuildDependencies.psd1` as PSResourceGet does, so its ModuleForge check is right about which version CI will install.

### Upgrading from 1.4.1

- **Build provenance moved.** The manifest's `PrivateData.ModuleForgeBuildVersion` is now `PrivateData.ModuleForge.Version`, with the hashes and build date beside it. Update anything that reads it.
- **A source file with a syntax error now fails the build**, rather than building a module that can't be imported.
- **Your release notes may include more.** Commits with a scope or `!`, and Azure DevOps squash merges, were left out before.
- **Build Test's release notes section needs the new workflow template.** [Update your workflows](./tutorials/updating-scaffold.md) to get it.
- **Stable notes for the whole series, and the new titles, need the new Build and Release template**, and ModuleForge 1.5.0 or newer pinned in `BuildDependencies.psd1`. With an older pin, the run warns, and stable notes cover only the last prerelease.
- **The Commit Summary and the new Pester comment need the new lint and Pester workflows**, and `scripts/Get-MFCommitSummary.ps1`. `Update-MFProjectTemplate` adds them. So do comments that update in place on Azure DevOps, and the collapsed Runtime Info.
- **`source/public` needs ModuleForge 1.5.0 or newer to build, and the new Pester and lint workflows,** the new `scripts/Invoke-MFPester.ps1` and `Invoke-MFProjectRules.ps1`, and, with Build Test, the new `buildTest/Module.Build.Tests.ps1`. Until then, functions in `public` aren't built, tested or linted.
- **Tests that load other files by folder break if you move a function to `source/public`,** such as a test that loads `New-Thing.ps1` from `functions`. Load it by file name, as tests made by `New-MFFunction` do, with `scripts/Get-MFTestDependency.ps1`, so it's found wherever it is.
- To add the new rule sets: `Add-MFProjectRules -RuleSet CrossPlatform,SecretsScan`.
- **Upgrade with `Update-MFProjectTemplate`**, not by re-running the scaffold with `-Force`. Its first run on a project updated by hand may show a few files as changed by you. See [Updating Your Workflows and Templates](./tutorials/updating-scaffold.md#projects-from-before-moduleforge-15).
- **The scaffolds no longer add `.example` files.** Turn optional workflows on with `Add-MFProjectWorkflow`, which renames a leftover `.example` of one, keeping your changes. `Get-MFProjectTemplate` lists the leftovers, and what to do with each.
- **New projects' `BuildDependencies.psd1` no longer pins PlatyPS**, which only the docs update workflow uses. `Add-MFProjectWorkflow -Name DocsUpdate` adds the pin. Your existing file keeps its pins, so you can remove PlatyPS from it if you don't use that workflow.
- **`Invoke-MFBuildPreRelease` builds `0.0.0-zprevNNN`**, not your project's next prerelease, such as `1.2.0-prev004`. Use `-Version` to build a particular version.
- **Promote to Stable stops if anything was merged since the last prerelease**, with the new Build and Release template. Run Next Prerelease, test it, then promote, or tick `allow_unreleased_changes`.
- **A project with no releases yet starts at `1.0.0-prev001`**, not `1.0.1-prev001`, with the new Build and Release template.

---

## 1.4.1 (November 2026)

A release about the everyday experience of the workflows, and fixes.

**One Release choice in Build and Release**
- `version_type` and `release_type` are replaced by one **Release** choice that follows how a release goes: start a **New Prerelease Series** (minor or major) once, run **Next Prerelease** until it's ready, then **Promote to Stable**. Most runs are Next Prerelease, the default. See [Making the Most of Releases](./tutorials/releases.md).
- Releasing stable without a prerelease series is commented out in the workflow, so it's always a deliberate choice. Promoting a version that's already stable stops and says why.
- A **dry run** option works out the version and builds, without tagging, releasing or publishing.
- Every run starts its summary with a **release plan**: the latest version, your choice, and the version it builds. See the [Build and Release Guide](./build-and-release.md).

**A shorter pull request template**
- Notes for reviewers, a two-item checklist, every type of change the pull request includes, and the Release choice to follow the merge, in the Build and Release form's own words. Each box says what it means beside it, so there's nothing to look up.
- The previous, detailed template is still scaffolded, as `.example`, for projects that prefer it.

**More Project Rules**
- **ArrayAddition** flags `+=` on arrays, which copies the whole array each time, and recommends a generic list.
- **NestedFunctions** flags functions defined inside other functions, which can't be tested or reused.
- **`New-MFProject -ProjectRules`** adds every rule set as it creates the project, so `New-MFProject -Scaffold GitHub,AzureDevOps -ProjectRules` sets up everything in one command. See [Project Rules](./Concepts/ProjectRules.md).

**Fixes**
- **`Get-MFNextSemver`** uses the incremented version for a stable release: from `1.2.3-prev002`, minor and stable now gives `1.3.0`, not `1.2.3`. Prerelease labels containing a `v`, such as `devv003`, keep their counter.
- **`Get-MFDependencyTree`** shows each file's dependencies once, and marks circular references, rather than repeating itself or never finishing.
- **`Add-MFGithubScaffold`** and **`Add-MFAzureDevOpsScaffold`** show their help again.
- **`Get-MFGitPrefixHelp`** uses the new Release choices and types of change, and `New-MFProject`'s welcome message points to it.

### Upgrading from 1.4

- **The new Build and Release form and pull request template only reach your project when you update your workflows.** [Updating Your Workflows and Templates](./tutorials/updating-scaffold.md) shows how to do it without losing your own changes.
- To add the new rule sets to a project that already uses Project Rules, run `Add-MFProjectRules -RuleSet ArrayAddition,NestedFunctions`.

---

## 1.4 (November 2026)

**Pinned, predictable builds**
- **`BuildDependencies.psd1`** pins the modules your pipelines install: ModuleForge, Pester, PSScriptAnalyzer and PlatyPS. Each pipeline installs and imports exactly the pinned version. See [Build Dependencies](./Concepts/BuildDependencies.md).
- **`testDependencies`** decides what the Pester pipelines install. Tests never install ModuleForge.
- Build and Release, and PSGallery Release, can install the pinned ModuleForge, or the latest from PSGallery, with `dependency_source`.

**Checking what you ship**
- **Build Test**, an optional workflow or pipeline, installs the module you just published and checks it exports exactly what your source declares. See [Testing the Published Module](./tutorials/build-test.md).
- **Project Rules** runs your own PSScriptAnalyzer rules as an advisory pass with its own pull request comment. **`Add-MFProjectRules`** adds ready-made rule sets: Constrained Language Mode compatibility, and help examples, with more in 1.4.1. See [Project Rules](./Concepts/ProjectRules.md).
- **`Get-MFBuildSummary`** reports a build's version, exports, size and SHA256 hashes, and Build and Release shows it on the run.

**Easier setup**
- **`New-MFProject -Scaffold GitHub,AzureDevOps`** adds the CI scaffold in the same step.
- **`New-MFProject`** fills in `LicenseUri` from your `LICENSE` file for GitHub and Azure DevOps projects.
- **`Get-MFGitPrefixHelp`** lists the commit prefixes from the command line.
- Azure DevOps pipelines work with **project- or organization-scoped feeds**, and warn rather than fail when a project can't publish code coverage.

**Under the hood**
- Manifests list exported **aliases by name**, never `*`. Aliases from `[Alias()]`, and from `Set-Alias` or `New-Alias` with a literal name, are included.
- **Hardened pipelines.** Pull request code runs without a write token, comments are posted by jobs that never run it, and tokens stay off disk. See [CI Security Model](./Concepts/CISecurityModel.md).
- Docs are generated with **Microsoft.PowerShell.PlatyPS 1.0**, replacing the unmaintained platyPS 0.14.
- **Minimum PowerShell 7.6 LTS and Pester 6.**

### Upgrading from 1.3

- **PowerShell 7.6 and Pester 6** are now required, for ModuleForge itself and for the pipelines.
- **Get the new templates** by running `Add-MFGithubScaffold` or `Add-MFAzureDevOpsScaffold` again. Without `-Force` it only adds files you don't have, such as `BuildDependencies.psd1`, the new scripts and the `.example` templates. **With `-Force` it overwrites your workflows, and resets `BuildDependencies.psd1` to its default pins.** See [the upgrade FAQ](./faq.md).
- **Aliases are now exported by name.** An alias whose name is a variable, such as `Set-Alias -Name $name ...`, can't be listed, and the build warns that it won't be exported. Use a literal name, or `[Alias()]` on the function.
- **PSGallery Release's input changed** from `moduleforge_release_toggle` to `dependency_source`. See [the PSGallery tutorial](./tutorials/github/psGallery-Release-Workflow.md).

---

## 1.3 (June 2026)

- **Build provenance.** Built modules record the ModuleForge version and hashes that produced them, in the `.psm1` header and manifest.
- **Private functions are linted and covered.** PSScriptAnalyzer and code coverage include `source/private`, and a root `tests` folder is supported.
- **`Invoke-MFPester.ps1`** runs Pester locally the same way the pull request pipeline does.
- **`Invoke-MFBuildPreRelease`** builds a prerelease locally.
- **`Resolve-MFModuleCase`** fixes the lowercase install folders NuGet feeds can cause on Linux and macOS.
- **`Write-MFModuleDocs`** generates a [Just the Docs](https://just-the-docs.com/) site, with navigation, from your help.

---

## 1.2 (July 2025)

- **Azure DevOps support**, with `Add-MFAzureDevOpsScaffold`, alongside **`Add-MFGithubScaffold`**.
- **Changelogs from commit messages**, with `Get-MFGitChangeLog`, added to each release and its manifest.
- **Versions from git tags**, with `Get-MFGitLatestVersion` and `Get-MFNextSemver`.
- **`Write-MFModuleDocs`** for function reference docs and a changelog on GitHub Pages.
