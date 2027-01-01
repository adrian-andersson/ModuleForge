# Conventions for {{ModuleName}}

How this module is built, tested and released, for people and for AI coding assistants. **Read the [Rules](#rules) first, and follow them.** The sections after them explain why, and give samples to copy.

{{ModuleName}} is built with [ModuleForge](https://adrian-andersson.github.io/ModuleForge/), which compiles `source/` into a module, versions it from git tags, and writes release notes from commit messages. Most of these conventions exist because ModuleForge relies on them. `Get-Help about_ModuleForge` sets out its workflow.

This file is yours to change, apart from the Project facts block below, which ModuleForge writes from the project's settings and keeps up to date.

{{ModuleForgeBlock}}

---

## Rules

1. **Consider starting functions with `New-MFFunction`**, which makes the file and its test in the right folders, from the project's templates, so they start out following these rules. [Samples](#samples) of a function and its test are below, for more help.
2. **One function per file, named after the function.** `Get-Thing` lives in `Get-Thing.ps1`. Group files into subfolders by area, such as `reports/`. `Move-MFFunction` moves one with its test, and `Rename-MFFunction` renames one everywhere it's used. A helper is a private function, in its own file in `source/private`, never a function nested inside another, which can't be tested or reused. Before writing one, look for one that does the job already: see [Repeated code](#repeated-code).
3. **Every function has a Pester test**, `Get-Thing.Tests.ps1`, where the [Project facts](#project-facts) say tests go, testing what a caller relies on: see [What deserves a test](#what-deserves-a-test), and the [test sample](#a-test). Functions that only make sense together, such as `Add-Thing` and `Remove-Thing`, can share one file, named after one of them, that says at the top which functions it covers.
4. **Unit tests never depend on installed modules.** Load what they need from `source/` with `scripts/Get-MFTestDependency.ps1`, and mock everything else.
5. **Integration and dependency tests go in `buildTest/`.** They run against the built package, installed as a user would install it, with the modules it depends on, so they can call it for real. See [Testing the published module](#testing-the-published-module).
6. **Every public function has comment-based help with at least one `.EXAMPLE`.** The docs are generated from it.
7. **Never edit `build/`.** It's output, rebuilt every time.
8. **Every git commit message follows [Conventional Commits](https://www.conventionalcommits.org/):** its subject starts with a prefix, from the [Project facts](#commit-prefixes), and reads as a line in the release notes.
9. **Run `Invoke-MFPreFlight` before a pull request**, and deal with what it reports.
10. **Single quotes**, unless the string needs expanding.
11. **Avoid `Write-Host`.** Use `Write-Verbose`, `Write-Information` or `Write-Warning`, as they can be captured, silenced and redirected, and don't let values fall into the pipeline by accident. Where `Write-Host` is the right tool, such as coloured output a person reads, suppress PSScriptAnalyzer's rule on that function, with the reason, so it's clearly deliberate:

    ```powershell
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Coloured status for a person at the console')]
    ```

12. **Approved verbs and singular nouns:** `Get-Thing`, not `Fetch-Things`. `Get-Verb` lists the approved verbs. Where a familiar or shorter name helps, such as one people know from another tool, add it as an alias with `[Alias('gt')]`, rather than naming the function with an unapproved verb.
13. **Renaming a parameter keeps the old name as an alias**, so it isn't a breaking change.
14. **Write code to run on Windows, Linux and macOS**, unless the project is Windows-only: it targets Windows PowerShell 5.1, as the Project facts' **Runs on** would say, or its purpose is, such as a module that manages Windows features or depends on a Windows-only module. That means `Join-Path` or `/` for paths, no Windows-only commands, registry paths or `.exe` names without a check, and environment variables every platform has. The CrossPlatform Project Rules flag what doesn't, and code behind a platform check, such as `if($IsWindows)`, is fine. If the project is Windows-only, say so here.

---

## Getting set up

You need PowerShell 7.6 or newer, and git, on any machine that works on or builds the module, including CI. That's ModuleForge's own requirement, not the module's: the module can target an older PowerShell, as the Project facts' **Runs on** says, set with `Update-MFProject -MinimumPsVersion`. Then, from the project root, install the modules this project builds and tests with, at the versions CI uses:

```powershell
./scripts/Install-MFBuildDependencies.ps1
```

It installs what `BuildDependencies.psd1` pins: ModuleForge, Pester, PSScriptAnalyzer and anything else listed there, from the repositories it names. Then `Get-MFProject` should show the project's facts, and `Invoke-MFPreFlight` should pass on a fresh copy of `main`.

---

## Project layout

| Path | Holds |
| --- | --- |
| `source/functions/` or `source/public/` | Exported functions, one per file. See the [Project facts](#project-facts) for which this project uses |
| `source/private/` | Helper functions. Built into the module, not exported |
| `source/classes/`, `enums/`, `validationClasses/` | Types, built into the module before the functions |
| `source/resource/` | Files the module reads at runtime. Copied into the module as they are |
| `source/bin/` | Binaries the module ships with |
| `source/about/en-US/` | About topics, `about_*.help.txt`, which `Get-Help` finds |
| `tests/` | Tests that don't belong beside one function |
| `buildTest/` | Tests run against the built package, installed as a user would |
| `scripts/` | What the pipelines run, which you can run locally too |
| `PSScriptAnalyzer/` | Project Rules: this project's own lint rules |
| `build/` | Build output. **Don't edit it, don't commit it** |
| `moduleForgeConfig.xml` | The project's settings. Change them with `Update-MFProject`, not by hand |
| `BuildDependencies.psd1` | The versions CI installs, and the repository each comes from. Change a pin on purpose, in its own pull request |
| `BuildRepositories.psd1` | Where a build may take modules from: the repository policy, and the project's own feeds. A project without one builds as it always has, with PSGallery allowed |

### Dependencies and the manifest

**There's no module manifest, `.psd1`, in `source/`.** The build writes it, from `moduleForgeConfig.xml` and the source, and takes the version from the git tags. So don't create one, or set a version anywhere: change the settings with `Update-MFProject`, and let Build and Release choose the version.

To depend on another module:

1. **Add it to the manifest's `RequiredModules`**, with `Update-MFProject -RequiredModules`, a module name or `@{ ModuleName = 'Other'; ModuleVersion = '1.2.0' }`. Installing this module then installs it too.
2. **Pin it in `BuildDependencies.psd1`**, with the repository it comes from, so every build and `./scripts/Install-MFBuildDependencies.ps1` use the same version from the same place.
3. **For unit tests, mock its commands**, so tests don't need it. If they must call it for real, `Update-MFProject -TestDependencies All` has the Pester workflow install everything in `BuildDependencies.psd1`. Tests that need it working for real belong in `buildTest/`.

What a release does with them:

- **Build and Release saves them into a folder made for the run**, at the pinned version and from the repository the entry names, so nothing already on the runner can stand in for one. It stops, naming the module, if one came from somewhere else.
- **The released manifest records what the module was built and tested with:** each dependency and build tool, with its version, repository and hashes, under `PrivateData.ModuleForge`. The build writes it, so there's nothing to keep up to date. See [What a Module Was Built With](https://adrian-andersson.github.io/ModuleForge/Concepts/DependencyRecord.html).
- **`BuildRepositories.psd1` sets the repository policy:** `Default`, where anything may come from PSGallery, or `Strict`, where only the build tools may, and everything the module depends on comes from a feed the file names. Under `Strict`, code and tests never install a module: one that arrives while the build test runs fails it. The file also declares those feeds. One that needs a sign-in names its secret, `MF_FEED_TOKEN_1` to `MF_FEED_TOKEN_5`, in `Token`, and never holds the token itself. `Expires` stops a build from relying on a feed that has ended. See [Where Builds Take Modules From](https://adrian-andersson.github.io/ModuleForge/Concepts/RepositoryPolicy.html).
- **Locally, `Install-MFProjectDependency` does the same:** it saves what the project pins, checks where each module came from, and puts them first on the session's `PSModulePath`, so tests and the build test import those, not whatever else is installed.

---

## Functions

Start from the [function sample](#a-function), or `New-MFFunction`. What it shows, and why:

- **`[CmdletBinding()]`**, so `-Verbose`, `-Debug` and `-ErrorAction` work.
- **A help block with `.SYNOPSIS`, `.DESCRIPTION` and `.EXAMPLE`.** Each example shows the command, then what it does and what it returns.
- **`Write-Verbose` as progress markers**, between sections of code and in loops long enough to matter.
- **Comments say why, not what.** `#Done this way because Linux file names are case-sensitive` is useful, while `#Loop through the files` isn't. Where the reason matters at runtime too, say it with `Write-Verbose`, or `Write-Warning` if the user should act on it.
- **Aliases** go on the function, with `[Alias('gt')]`.
- **Argument completers must use a public function.** A completer runs outside the module, so it can only find what the module exports.

### Repeated code

A fix made to one copy of some code misses the others. So look before adding, and check after:

- **`Find-MFSimilarFunction -Text 'turn a title into a safe file name'`** finds functions by what they do, from the words in their names and help. Run it before writing one, with two or three wordings, as it matches words, not meaning. Its results give each function's parameters, and how many others call it.
- **`Find-MFSimilarFunction -Name Get-Thing`** compares a function with the rest of the module's, and lists the ones most like it, by the commands and words they share, and by how much of the smaller one's code is in the other. Run it on each new function, before committing it, and read what it finds.
- **`Find-MFSimilarFunction -All`** lists every pair of functions that share half or more of the smaller one's code. Run it when tidying a module, rather than on each change.
- **`Find-MFRepeatedCode -Name Get-Thing`** lists the blocks of code in one function that are repeated, in it or anywhere else in the module, with where each is and which variables it needs. Run it when a function is getting long, or when tidying one.
- **`Invoke-MFPreFlight`'s Audit** lists code repeated across functions, even with its variable names changed, as a hint. `Get-MFProject -Audit` gives the same.

For what they find, consider these, in this order:

1. **Move the shared code into a private function**, which each calls with its own parameters. A block that's only repeated inside one function may be tidier as a loop.
2. **Give one function an extra parameter**, when the two do nearly the same job, and use it for both.
3. **Keep both, and say why**, above the `param` block of one of them, naming the other. A function can have several, one for each it's like. The Audit then lists the repeat as justified, with the reason, and says so if the two stop being alike:

    ```powershell
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('MFAuditSimilar', 'Get-OtherThing', Justification = 'Why the two are alike on purpose')]
    ```

### A function or a script

**Write a function, unless there's a reason it has to be a script.** A function is tested, linted, versioned and released with the module. A script in `scripts/` gets none of that on its own, and stays in this repository: it's never part of the module.

| It's for | Make it |
| --- | --- |
| Anyone who uses the module | A function in the exported folder |
| The module's own functions | A function in `source/private/` |
| Working on this repository, such as making test data | A script in `scripts/` |
| A pull request's checks, or a job that shouldn't load the module, such as one holding a key | A script in `scripts/` |

A workflow step longer than a few lines is better as a script too, as it can then be run and tested without the workflow. If a script grows into something the module's users would want, move the code into a function.

### Resources

Large blocks of text, such as templates, go in a file in `source/resource/`, not in the code. Read them relative to the module:

```powershell
$resourceFolder = if($mockPsScriptRoot){ Join-Path $mockPsScriptRoot 'resource' }else{ Join-Path $PSScriptRoot 'resource' }
$template = Get-Content -Path (Join-Path $resourceFolder 'welcome.txt') -Raw
```

`$PSScriptRoot` is the module's folder once it's built. A test sets `$mockPsScriptRoot` to the `source` folder instead.

> **Resources aren't scanned for secrets.** Lint and Project Rules, SecretsScan included, only read the `.ps1` files in `source/`'s code folders, never `source/resource/` or `source/bin/`, which are copied into the module, and published, as they are. Never put a token, key, password or connection string in a resource file: read it at runtime, from an environment variable or a secret store. SecretsScan is an added check on the module's PowerShell code, not a replacement for a secret scanner that covers the whole repository, such as the one GitHub or Azure DevOps offers. Use both.

---

## Tests

Start from the [test sample](#a-test). What it shows, and why:

- **It finds the project root by walking up to `moduleForgeConfig.xml`**, so it runs the same from any folder.
- **It loads its dependencies by file name** with `scripts/Get-MFTestDependency.ps1`, which finds each one anywhere under `source/`. Files can move between folders without breaking tests.
- **It checks the function came from the file, not an installed copy of the module**, which would pass for the wrong reason.
- **Mock anything that reaches outside the function:** other modules, the network, the file system outside `$TestDrive`, and the date and time when results depend on them.
- **Tests run unattended, with no one to answer a prompt:** in CI, in `Invoke-MFPreFlight`'s background process, and in an AI assistant's shell. A test that waits for input doesn't fail, it hangs until the run times out. So:
  - **Mock what asks the user:** `Read-Host`, `Get-Credential`, `Out-GridView`, and anything that opens a window or a browser.
  - **Answer confirmations in the call**, with `-Confirm:$false` or `-Force`, and give every mandatory parameter, as a missing one prompts for it.
  - **Write functions to take their input as parameters**, with prompting, if any, only as a fallback when one isn't given. They're then easy to test, and to script.

Pester runs in two phases: **discovery** reads your `Describe` and `It` blocks, and **run** runs them. Keep setup in `BeforeAll`, and use `BeforeDiscovery` only for data that decides which tests exist.

### What deserves a test

Test what a caller relies on, so a test fails when something a caller would notice changes, and only then:

- **Behaviour:** what the function returns, writes or changes, for the input it's meant to take.
- **Edge cases:** no input, `$null`, one item and many, and a name or path with spaces or brackets.
- **Error paths:** what happens when something it needs is missing or fails: the error it throws, or the warning it writes and the fallback it takes.
- **A bug that was fixed:** a test that fails without the fix, so it can't come back.

These aren't worth a test, as each re-states the code or tests something else. The PesterIntegrity [Project Rules](#lint-and-project-rules) find most of them:

- **The declaration:** that a parameter is mandatory, or its type or `ValidateSet`. A behaviour test catches a wrong one anyway.
- **That a command or its file exists**, which every other test shows.
- **The mocks:** an assertion only on what a mocked command returns, so the function never really runs.
- **PowerShell itself**, such as that a cmdlet does what its help says.

A function tested in another function's test file, such as one only ever tested with its pair, says so above its `param` block, naming that test file: `[Diagnostics.CodeAnalysis.SuppressMessageAttribute('MFAuditUntested', '', Justification = 'Tested with its pair, in Remove-Thing.Tests.ps1')]`. The Audit then doesn't list it as having no test, for as long as that test file is there and names it.

Coverage shows which code no test runs, not whether the tests are good, so don't add tests only to raise the number. A test many times longer than its function is often doing one of the things above: `Invoke-MFPreFlight`'s Audit and the Pester comment list one as a hint.

### Testing on more platforms

**Which runners test a pull request is a setting**, shown in the [Project facts](#project-facts) as **Pester runs on**. One runner runs every test and measures coverage, Linux unless the project says otherwise. The tests can run on others as well, without coverage: `Update-MFProject -PesterAdditionalRunners Windows, macOS`. Without a **Pester runs on** row, the project hasn't set them, and the tests run on Linux only.

A module whose **Runs on** is lower than 7 needs a job on that version too, added to the workflow by hand: see the [FAQ](https://adrian-andersson.github.io/ModuleForge/faq.html#cicd-and-runners). A workflow changed like this is the project's own from then on: `Update-MFProjectTemplate` keeps it as it is, and `-WriteNew` writes ModuleForge's next version beside it, as a `.new` file, to compare.

### Coverage

**The coverage targets are settings too**, shown in the [Project facts](#project-facts) as **Coverage**: one for the module in total and one for each file, 75% unless changed, and whether missing one fails the pull request's check or is a warning. `./scripts/Invoke-MFPester.ps1` and `Invoke-MFPreFlight` report coverage against them. Without a **Coverage** row, the project hasn't set them: both targets are 75%, and missing one is a warning.

Change them with `Update-MFProject`, such as `-CoverageTarget 80` or `-FileCoverageMustPass $true`. A lowered target shows on the pull request as an exception, for the reviewer to check. Every new or changed function should be covered either way. Coverage counts the functions in `source/`, not classes, enums or resources. Tests beside classes, enums and validation attributes still run, as `New-MFFunction` puts them there. See [Pull Request Checks](https://adrian-andersson.github.io/ModuleForge/tutorials/pull-request-checks.html).

### Testing the published module

Unit tests load functions straight from `source/`, so they can't see what the build changes, or how the module behaves once installed with the modules it depends on. Those tests go in `buildTest/`:

- **What they're for:** integration tests that call the module as a user would, tests that need its real dependencies, such as another module in `RequiredModules`, and checks of what the build produced.
- **How they run:** Build and Release runs every `*.Tests.ps1` in `buildTest/` against the package it built, in a job of its own, before it tags or releases anything, and releases nothing if one fails. The Build Test workflow or pipeline runs them again against the version just published, installed from the feed, and adds the result to its release notes. Turn it on with `Add-MFProjectWorkflow -Name BuildTest`. `buildTest/Module.Build.Tests.ps1` already checks the module exports what the source declares, and ships its about topics, and ModuleForge keeps it up to date.
- **How to write them:** as a user would, with `Import-Module` and the module's commands, never by dot-sourcing files from `source/`. Add your own beside `Module.Build.Tests.ps1`, in files of your own, as ModuleForge only manages that one.
- **Locally:** `Invoke-MFPreFlight` builds the module and runs `buildTest/` against the build.

---

## Style

- Single quotes unless the string expands: `'Get-Thing'`, but `"Found $count things"`.
- `$null = $list.Add($item)`, so `.Add()`'s return value doesn't end up in the output.
- A generic list, not `+=` on an array, in a loop: `[System.Collections.Generic.List[string]]::new()`.
- `Join-Path`, or `/`, for paths. Never a hard-coded `\`, as it breaks on Linux and macOS.
- Code that runs on the PowerShell in the Project facts' **Runs on**, not only the 7.6 you build with. A module that targets Windows PowerShell 5.1, for one, can't use `??`, `?:`, `&&` or `||`, `ForEach-Object -Parallel`, or `Join-Path -AdditionalChildPath`.
- PSResourceGet (`Install-PSResource`, `Find-PSResource`), not PowerShellGet (`Install-Module`), in scripts and docs.
- **Line endings:** CRLF or LF, ModuleForge's builds and template checks read either. Leave a file's line endings as they are when you change it, so the diff shows only what you changed.

---

## Commits and pull requests

Commit messages follow [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/): `<type>(<scope>)!: <description>`, with an optional body. ModuleForge reads them to write the release notes, so the types it lists, and what it does with scopes and `!`, are in the [Project facts](#commit-prefixes). `Get-MFGitPrefixHelp` shows them from the command line. `Test-MFCommitMessage` checks a message before you commit it, and `Test-MFCommitMessage -Range main..HEAD` checks a branch's commits together, before a pull request.

- **Describe the result, as it will read in the release notes:** `feat(Get-Thing): returns objects with a Name property`. 120 characters or fewer reads best, with detail in the body.
- **Scope:** `feat(Get-Thing):` says what part of the module a change is about. See [Scopes](#scopes).
- **Breaking changes:** `feat(Get-Thing)!:`, or a `BREAKING CHANGE:` line in the body, only for something released as stable that callers rely on. A change to something new in the current prerelease series isn't breaking.
- **Leave a commit out** of the release notes with a `skip-changelog: true` line in its body, such as a fix to something new in the series.
- **Work on a branch from an up-to-date `main`**, one change per branch, and open a pull request into `main`. Don't commit straight to `main`.
- **Fill in the pull request template:** notes for reviewers, and the type of change. The Commit Summary comment on the pull request gives the Release choice to make after it merges, as does `Invoke-MFPreFlight`.
- **Merge pull requests with a merge commit**, not a squash, so every commit, and its scope, reaches the release notes.

### Scopes

A scope is the optional part in brackets after the prefix: `feat(Get-Thing):`, as [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/#specification) describes it. It names what the change is about, and the release notes group changes by it, under each section. Without scopes, a release that changes three functions is a flat list, and readers have to work out which line belongs to which function. With them:

```text
feat(Get-Thing): adds -Force, to skip the confirmation
fix(Get-Thing): handles an empty folder
feat(Get-Other): returns objects, with a Name property
docs: adds a tutorial for private feeds
```

become:

```markdown
## New Features

- Get-Other
  - returns objects, with a Name property
- Get-Thing
  - adds -Force, to skip the confirmation

## Bug Fixes

- Get-Thing
  - handles an empty folder

## Documentation Changes

- adds a tutorial for private feeds
```

- **Use the function's name** as the scope, exactly as it's written, so every change to a function lines up under it, across commits, pull requests and the prereleases of a series. A stable release's notes, which list the whole series, gather every change to `Get-Thing` in one place.
- **For a change to several functions,** or to the module as a whole, such as the build or the docs, leave the scope out. Changes without one are listed first, as they are.
- **A scope that isn't a function name works too**, such as `feat(reports):` for an area of the module. Agree on the spelling: `reports` and `Reports` are grouped together, but `report` is a different scope. Scopes are listed by name.
- **Scopes are optional,** so use them where grouping helps a reader, which is most changes to a function.

---

## Releases and versions

Versions follow [Semantic Versioning](https://semver.org/): `major.minor.patch`, where a major release breaks something, a minor one adds features, and a patch fixes things. ModuleForge works best with **iterative prereleases driving towards a stable release**: start a series once, build a prerelease, such as `1.3.0-prev001`, as often as you like while you test and refine it, then promote the last one to stable, `1.3.0`. Prereleases make no compatibility promise, so a series can change freely until it's promoted, and the stable release's notes list the whole series.

- **Versions come from git tags**, `v1.2.3`, which Build and Release creates. Don't add or move version tags by hand, or use `v` tags for anything else.
- **Commit prefixes don't choose the version.** They write the release notes, and guide the Release choice a person makes.
- **The first release starts at the project's start version**, `1.0.0-prev001` unless it was set otherwise, whatever the Release choice. Before the first release, change it with `Update-MFProject -StartVersion`, such as `0` for `0.0.0-prev001`, or a higher major version for a project moved from another code base.

### A person decides when to release

Merging a pull request doesn't, by itself, build, tag, release or publish anything. A person decides when a version is ready, and runs **Build and Release**: on GitHub from the Actions tab, with **Run workflow**, and on Azure DevOps by running its pipeline. AI assistants don't run it.

Each run asks for a **Release choice**. `Get-MFProject` and `Invoke-MFPreFlight` say which the changes need, or that no release is needed:

- **New Prerelease Series: major** or **minor**, once, on the first breaking change or feature since the last stable release.
- **Next Prerelease**, for each build after that, as often as you like.
- **Promote to Stable**, when the latest prerelease is tested and ready. It stops if anything has been merged since that prerelease.

What a run does, in three jobs:

1. **Build:** it first checks that every check that has to pass did, on what it's releasing: the commit itself, or the merged pull request's last commit. That's Pester always, and Lint and Project Rules where the Project facts' **Findings** row says their findings fail the check. It stops if one didn't pass, or hasn't run. Then it works out the version and builds the package.
2. **Test:** it runs `buildTest/` against that package, and stops if a test fails.
3. **Release:** only then does it tag, release and publish.

Two settings change who and what can release, and the [Project facts](#project-facts) show each when it's set:

- **Releases:** the branches Build and Release releases from, set with `Update-MFProject -LimitReleasesToBranches main`. A run from any other branch stops before it builds. A dry run works from any branch.
- **PSGallery:** with `Update-MFProject -PublishStableToPSGallery $true`, Promote to Stable also publishes the stable release to PSGallery. A version published there can be unlisted, never taken back.

Dry runs, the release plan and promoting are in the [Build and Release Guide](https://adrian-andersson.github.io/ModuleForge/build-and-release.html).

### The Release Handover

Where the Project facts' **Workflows** list `ReleaseHandover`, the decision can be made on the pull request instead. A new project's scaffold has it, and `Add-MFProjectWorkflow -Name ReleaseHandover` adds it to an older one. On Azure DevOps it does nothing until its pipeline is created and allowed to start Build and Release.

- **To ask for a release**, someone with write access adds the `release` label to the pull request, or reacts with 🚀 to the release comment the handover posts on it. On Azure DevOps, it's a reply to that comment holding a 🚀, from someone with Contribute.
- **When the pull request merges**, Build and Release starts by itself, with the Release choice the merged commits need.
- **It only ever runs a prerelease.** Promote to Stable stays a run by hand.
- **If nobody asks, merging releases nothing.**

The label, the reaction and the reply are each a decision to release, so they're a person's to give. AI assistants never add them, and never open a pull request with the label. See [Releasing from a Pull Request](https://adrian-andersson.github.io/ModuleForge/tutorials/release-handover.html).

---

## Lint and Project Rules

Each pull request runs two kinds of lint, and each posts its own comment:

- **Lint:** PSScriptAnalyzer's built-in rules, over `source/`. Its findings are advice on common PowerShell mistakes and style.
- **Project Rules:** this project's own rules, from the `PSScriptAnalyzer/` folder. ModuleForge provides rule sets to start from, and the [Project facts](#project-facts) list the ones this project has:
  - **HelpExamples**: public functions without a help example, examples that use a parameter their function doesn't have, help for a parameter that isn't there, and public parameters with no help
  - **ArrayAddition**: `+=` on an array, which copies it each time
  - **NestedFunctions**: a function defined inside another
  - **CrossPlatform**: code that only works on some platforms, such as `\` in paths or Windows-only commands
  - **SecretsScan**: tokens, keys and passwords written into the code
  - **Suppressions**: a suppressed rule with no `Justification` saying why
  - **Placeholders**: unfinished work, such as a throw saying it isn't implemented, a function that does nothing yet, template help text, and `TODO` comments
  - **Pitfalls**: code that runs but does the wrong thing, such as `ArrayList.Add` leaking into output, `break` in `ForEach-Object`, brackets in a `-like` pattern that look meant as text, and `.Count` on output not wrapped in `@()`
  - **ErrorHygiene**: errors that go unseen, such as a `catch` that drops the error, a `try` whose commands have no `-ErrorAction Stop`, and `-ErrorAction SilentlyContinue` on a command that changes something, with no comment saying why
  - **Contract**: functions that don't behave as a caller expects, such as no `[CmdletBinding()]`, or pipeline input with no `process` block
  - **Compatibility**: syntax, commands and types the `MinimumPsVersion` doesn't have, such as the ternary operator in a module that targets 5.1
  - **Modernize**: code written for an older version than the `MinimumPsVersion`, where it has a better way, such as a version check that can't be true, `New-Object` where `::new()` is faster, or `Join-Path` inside `Join-Path`
  - **DynamicCode**: code that runs, compiles or rebuilds what it reads at runtime, such as `[scriptblock]::Create`, `&` on a path built at runtime, and `Import-Clixml`. Often deliberate, so suppress each with a `Justification` saying where the input comes from
  - **Complexity**: a function with more than 150 lines of logic, or ifs, loops, switches and trys nested more than 4 deep. The numbers come from measuring real projects, where most functions sit well below them, so a finding is a prompt to check whether the function does more than one job, not a limit
  - **Verbosity**: a function over 10 statements, or a loop over 15, that writes no message, so running it with `-Verbose` shows nothing. A `Write-Verbose` at each step, saying what it's about to do and with what, is enough, and reads as a comment too
  - **PesterIntegrity**: tests that pass without checking anything, such as a test with no assertion, or `Should -Throw` with no expected error, and tests that check the wrong thing, such as parameter declarations, a mock's own output, or that a command which only reads was called
  - **CLM**: code that won't run in Constrained Language Mode. For a module that has to run there, so it's only added by name

  `Add-MFProjectRules` adds them and turns on the Project Rules workflow: every set but CLM, or the ones named with `-RuleSet`. You can write rules of your own too: a module of `Measure-*` functions in `PSScriptAnalyzer/rules/<Name>/`, or in `PSScriptAnalyzer/testRules/<Name>/` to check the `*.Tests.ps1` files instead of the source.

  `Remove-MFProjectRules -RuleSet <Name>` takes a set out again. It leaves alone one the project wrote or changed, or one whose findings must pass, unless `-Force`. It also records the set as removed, which the Project facts show, so `Add-MFProjectRules` without `-RuleSet` leaves it out from then on, and says so. Adding it by name brings it back.

On a pull request, the Project Rules comment starts with the exceptions the change makes to the checks: new or changed suppressions with their `Justification`, tests newly skipped, checks loosened, such as a coverage target lowered or a rule set removed, a feed given a token or a new address, and edits to ModuleForge's own workflows and scripts. Each is a decision for the reviewer to check, not a fault. `Invoke-MFPreFlight` lists the same in its Exceptions step, so they can be checked before the pull request.

**Whether findings fail a check is a setting**, shown in the [Project facts](#project-facts) as **Findings**. Findings are advice unless the settings say otherwise: `Update-MFProject -LintMustPass $true` makes lint findings fail the lint check, and `-ProjectRulesMustPass SecretsScan` makes that rule set's findings fail the Project Rules check, leaving the other sets' as advice. A project made with ModuleForge 1.7 or newer starts with SecretsScan's failing the check. Without a **Findings** row, the project hasn't set them, and all are advice. Either way, explain or fix any you add.

To keep a finding on purpose, suppress it on the function, by the rule's name, with a reason:

```powershell
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFNestedFunction', '', Justification = 'Why it is right here')]
```

If the Project facts list no Project Rules, and you don't plan to add any, delete this section.

---

## Workflows, pipelines and support files

ModuleForge gives the project its workflows, pipelines and `scripts/`, listed in the [Project facts](#project-facts). `Get-MFProjectTemplate` shows which are current, outdated or changed by you, and `Update-MFProjectTemplate` updates them. `Add-MFProjectWorkflow -Name <Name>` turns on an optional one. Change a ModuleForge file only when you mean to, as `Update-MFProjectTemplate` then keeps yours as it is, rather than updating it. `Update-MFProjectTemplate -WriteNew` writes its new version beside yours as a `.new` file, for you to compare.

---

## Upgrading ModuleForge

Upgrade in a branch and pull request of its own, moving the pin in `BuildDependencies.psd1` with the version you use locally, then run `Update-MFProjectTemplate` and `Invoke-MFPreFlight`. The steps are in [Updating Your Workflows and Templates](https://adrian-andersson.github.io/ModuleForge/tutorials/updating-scaffold.html). The text of this file, outside the Project facts, is the project's own, so an upgrade doesn't change it.

---

## Definition of done

A change is ready for a pull request when `Invoke-MFPreFlight` shows what the **Done when** column says.

**This list asks for more than the checks enforce.** Preflight reports every line of it, but only some lines can fail a pull request or stop a release, and several of those only where this project's settings say so. The last column says which, as ModuleForge 1.7 ships. The rest is this project's own standard: nothing stops a change that misses it, so it's for you to meet and a reviewer to check.

| Preflight step | Done when | What enforces it |
| --- | --- | --- |
| **Tests** | Passed, with each new or changed function tested, and coverage at the [targets](#coverage) | A failing test fails the pull request's Pester check, and stops Build and Release. Coverage fails that check only where the Project facts' **Coverage** row says so, and is a warning otherwise. Nothing checks that a new function has a test: **Audit** only lists one that hasn't |
| **Commits** | Passed, with each subject in the release notes | Nothing. Preflight, and the Commit Summary on the pull request, warn about a subject the notes would leave out |
| **Lint** and **ProjectRules** | Nothing new you didn't mean | Only where the Project facts' **Findings** row says findings fail the check, which then stops Build and Release too. Otherwise they're advice, in a comment on the pull request |
| **Exceptions** | Lists only what you meant, each with a reason: a new suppression, a skipped test, a loosened setting, a feed given a token or a new address, or an edit to one of ModuleForge's own workflows or scripts | Nothing. It's never a failure. The pull request's Project Rules comment starts with the same list, for the reviewer |
| **Audit** | No loose end you didn't mean: a file the build leaves out, a function with no test, a private function nothing calls, a command nothing provides, or a name defined twice. Its hints, on long tests and [repeated code](#repeated-code), read | Nothing. It runs in preflight and `Get-MFProject -Audit`, and is never a failure. A pull request shows only its test-size hint, in the Pester comment |
| **Build** and **BuildTest** | Passed, with tests in `buildTest/` for anything that needs the installed module or its dependencies | Not checked on a pull request. Build and Release builds the package and runs `buildTest/` against it, and releases nothing if either fails |
| **Templates** | Nothing outdated or missing | Nothing. A warning |
| Help | Each new public function has help with an `.EXAMPLE` | The HelpExamples rule set, where the project has it, as a finding |

To make more of it binding, change the settings, such as `Update-MFProject -CoverageMustPass $true`, `-LintMustPass $true` or `-ProjectRulesMustPass HelpExamples, SecretsScan`. Whether a failing check then blocks a merge is the platform's side: a required status check on GitHub, or a required build validation on Azure DevOps.

---

## Don't touch

- `build/`: build output
- `docs/functions/`, if the project has a docs site: generated from the help in your functions, so change the help instead
- the files ModuleForge manages, such as the workflows and `scripts/`, except deliberately. `Update-MFProjectTemplate` updates them, and keeps any you've changed as they are
- the Project facts block in this file: change the settings instead, with `Update-MFProject`
- the pins in `BuildDependencies.psd1`, and the policy and feeds in `BuildRepositories.psd1`, unless that's the change
- version tags

---

## Gotchas

- **Classes and enums aren't reloaded** in a session that has already imported the module. Start a new session to try changes to them.
- **Classes and load order.** Classes are built into the module before functions, each parent class before the classes that inherit from it. A class that uses one in another file can show `TypeNotFound` in your editor, and in the build's notes, even when it works. Two files whose classes inherit from each other can't load in any order, so put those classes in one file.
- **Classes and enums stay inside the module**, for its own functions. To let callers use one by name, such as `[MyStatus]`, put `<#ModuleForgeTypeHelper: ExportAsTypeAccelerator=true; #>` on the line above it. The whole PowerShell process shares the name, so start it with the module's prefix.
- **Pester discovery runs before `BeforeAll`.** Variables set at the top of a test file aren't there when the tests run.
- **`.Add()` returns a value.** Use `$null = $list.Add($item)`.
- **`Write-Host` can't be captured or silenced** the way the other streams can, which is why the [Rules](#rules) avoid it.
- **Several pull requests can merge before one Build and Release.** It checks Pester, and any other check that has to pass, on the newest merge's pull request only. A branch that was behind `main` was tested without what merged since, so bring it up to date first when the changes touch the same code. See [A person decides when to release](#a-person-decides-when-to-release).
- **A rule set taken out with `Remove-MFProjectRules` stays out.** `Add-MFProjectRules` leaves it out, with a warning, until it's added by name.
- **A file that can't be parsed fails the build**, naming the file and line.

---

## Samples

### A function

```powershell
function Get-Thing
{
    <#
        .SYNOPSIS
            Gets the things in a folder.

        .DESCRIPTION
            Returns one object per thing, with its name and size. Reads the folder only, never changes it.

        .EXAMPLE
            Get-Thing -Path ./things

            #### DESCRIPTION
            Gets every thing in ./things.

            #### OUTPUT
            Name      Size
            ----      ----
            first.txt  120

        .NOTES
            Author: Your Name
    #>

    [CmdletBinding()]
    [Alias('gt')]
    [OutputType([PSCustomObject])]
    PARAM(
        #The folder to read
        [Parameter(Mandatory, ValueFromPipeline)]
        [Alias('Folder')] #Its name before 2.0, kept so scripts using it still work
        [string]$Path
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
    }
    process{
        write-verbose "Reading $Path"
        foreach($file in Get-ChildItem -Path $Path -File)
        {
            [PSCustomObject]@{
                Name = $file.Name
                Size = $file.Length
            }
        }
    }
}
```

### A test

```powershell
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'
    #Functions reading source/resource use this in place of the built module's folder
    $mockPsScriptRoot = $sourcePath

    #The function under test, and anything it needs, by file name anywhere under source/, loaded in this order
    $functionName = 'Get-Thing'
    $dependencies = & (Join-Path -Path $projectRoot -ChildPath 'scripts' -AdditionalChildPath 'Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Format-ThingSize.ps1'
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function from its file, not from an installed module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-Thing' {
    BeforeAll {
        'abc' | Set-Content -Path (Join-Path $TestDrive 'first.txt')
        $result = Get-Thing -Path $TestDrive
    }

    It 'Should return one object per file' {
        @($result).Count | Should -Be 1
    }

    It 'Should give each file its name and size' {
        $result.Name | Should -Be 'first.txt'
        $result.Size | Should -BeGreaterThan 0
    }
}
```

---

## For AI coding assistants

- Read the [Project facts](#project-facts) and [Rules](#rules) before changing anything, and check your change against the [Definition of done](#definition-of-done) before you finish.
- Run `Get-MFProject` at the start of a session for where the project stands, and `Invoke-MFPreFlight` before saying work is done. Both take `-AsJson`, to read the result as data. Report what preflight says, including Findings and Warnings.
- While you work, `Invoke-MFPreFlight -TestScope Affected -Skip Build,BuildTest` is a quicker check: only the tests for the files you've changed, and for the files that use them. `-TestScope Changed` is quicker still, without the files that use them. Neither measures coverage, so run the full `Invoke-MFPreFlight` before saying work is done. The full run can take several minutes, so if your shell times out, run it in the background.
- After fixing what a full run found, `Invoke-MFPreFlight -Since LastPass -TestScope Affected` runs only the tests for what's changed since the last run that passed. A run with nothing changed since the last pass gives its results again, and says so. `-Force` runs everything.
- Before writing a helper, search for one that's there, with two or three wordings: `Find-MFSimilarFunction -Text 'mask credentials', 'remove passwords from text' -AsJson`. Read the top matches. For the words in `Unmatched`, try others, and don't take finding nothing as proof there's nothing.
- Run `Find-MFSimilarFunction -Name <function>` on each new function before committing it, and use what's there rather than repeating it: see [Repeated code](#repeated-code).
- Add `-Snapshot` to keep working while preflight runs. It checks a copy of the project made when it starts, so its result is for that state. Without it, change nothing until the run ends.
- Read preflight's **Exceptions** and **Audit** steps as well as the failures. Exceptions lists what the work loosened: a suppression, a skipped test, a lowered target, a removed rule set, or an edit to one of ModuleForge's own files. Don't loosen a check so that a change passes. Where one is right, say why, so the reviewer can check it. Audit lists loose ends, such as a call to a command nothing provides, and code that's repeated.
- Use the commands in the [Project facts](#commands), rather than doing their work by hand, and copy the [samples](#samples) rather than writing from scratch. Both match what the build, the docs and Project Rules expect.
- Keep each change to one function, or one closely related set, so each pull request is small and its commits have one scope. Check a branch's commit subjects together with `Test-MFCommitMessage -Range main..HEAD`.
- Don't release or publish, or run Build and Release. A person decides when a version is ready: see [A person decides when to release](#a-person-decides-when-to-release). Say which Release choice the changes need, from `Invoke-MFPreFlight`, or that none is needed.
- Never ask for a release on a pull request. The `release` label, and a 🚀 on its release comment, start Build and Release when it merges, so they're a person's to add: see [The Release Handover](#the-release-handover). Don't open a pull request with the label either.
- If a rule here seems wrong for the task, ask rather than work around it.

---

## Links

- [ModuleForge documentation](https://adrian-andersson.github.io/ModuleForge/)
- [Commit Prefixes](https://adrian-andersson.github.io/ModuleForge/commit-prefixes.html)
- [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/)
- [Semantic Versioning 2.0.0](https://semver.org/)
- [Making the Most of Releases](https://adrian-andersson.github.io/ModuleForge/tutorials/releases.html)
- [Project Rules](https://adrian-andersson.github.io/ModuleForge/Concepts/ProjectRules.html)
