# Conventions for {{ModuleName}}

How this module is built, tested and released, for people and for AI coding assistants. **Read the [Rules](#rules) first, and follow them.** The sections after them explain why, and give samples to copy.

{{ModuleName}} is built with [ModuleForge](https://adrian-andersson.github.io/ModuleForge/), which compiles `source/` into a module, versions it from git tags, and writes release notes from commit messages. Most of these conventions exist because ModuleForge relies on them. `Get-Help about_ModuleForge` sets out its workflow.

This file is yours to change, apart from the Project facts block below, which ModuleForge writes from the project's settings and keeps up to date.

{{ModuleForgeBlock}}

---

## Rules

1. **Consider starting functions with `New-MFFunction`**, which makes the file and its test in the right folders, from the project's templates, so they start out following these rules. [Samples](#samples) of a function and its test are below, for more help.
2. **One function per file, named after the function.** `Get-Thing` lives in `Get-Thing.ps1`. Group files into subfolders by area, such as `reports/`. A helper is a private function, in its own file in `source/private`, never a function nested inside another, which can't be tested or reused.
3. **Every function has a Pester test**, `Get-Thing.Tests.ps1`, where the [Project facts](#project-facts) say tests go. See [Tests](#tests), and the [test sample](#a-test). Functions that only make sense together, such as `Add-Thing` and `Remove-Thing`, can share one file, named after one of them, that says at the top which functions it covers.
4. **Unit tests never depend on installed modules.** Load what they need from `source/` with `scripts/Get-MFTestDependency.ps1`, and mock everything else.
5. **Integration and dependency tests go in `buildTest/`.** They run against the *published* module, installed as a user would install it, after Build and Release, so they can call it for real, with the modules it depends on. See [Testing the published module](#testing-the-published-module).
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
| `buildTest/` | Tests run against the *published* module, after Build and Release |
| `scripts/` | What the pipelines run, which you can run locally too |
| `PSScriptAnalyzer/` | Project Rules: this project's own lint rules |
| `build/` | Build output. **Don't edit it, don't commit it** |
| `moduleForgeConfig.xml` | The project's settings. Change them with `Update-MFProject`, not by hand |
| `BuildDependencies.psd1` | The versions CI installs. Change a pin on purpose, in its own pull request |

### Dependencies and the manifest

**There's no module manifest, `.psd1`, in `source/`.** The build writes it, from `moduleForgeConfig.xml` and the source, and takes the version from the git tags. So don't create one, or set a version anywhere: change the settings with `Update-MFProject`, and let Build and Release choose the version.

To depend on another module:

1. **Add it to the manifest's `RequiredModules`**, with `Update-MFProject -RequiredModules`, a module name or `@{ ModuleName = 'Other'; ModuleVersion = '1.2.0' }`. Installing this module then installs it too.
2. **Pin it in `BuildDependencies.psd1`**, so CI and `./scripts/Install-MFBuildDependencies.ps1` install the same version.
3. **For unit tests, mock its commands**, so tests don't need it. If they must call it for real, `Update-MFProject -TestDependencies All` has the Pester workflow install everything in `BuildDependencies.psd1`. Tests that need it working for real belong in `buildTest/`.

---

## Functions

Start from the [function sample](#a-function), or `New-MFFunction`. What it shows, and why:

- **`[CmdletBinding()]`**, so `-Verbose`, `-Debug` and `-ErrorAction` work.
- **A help block with `.SYNOPSIS`, `.DESCRIPTION` and `.EXAMPLE`.** Each example shows the command, then what it does and what it returns.
- **`Write-Verbose` as progress markers**, between sections of code and in loops long enough to matter.
- **Comments say why, not what.** `#Done this way because Linux file names are case-sensitive` is useful, while `#Loop through the files` isn't. Where the reason matters at runtime too, say it with `Write-Verbose`, or `Write-Warning` if the user should act on it.
- **Aliases** go on the function, with `[Alias('gt')]`.
- **Argument completers must use a public function.** A completer runs outside the module, so it can only find what the module exports.

### Resources

Large blocks of text, such as templates, go in a file in `source/resource/`, not in the code. Read them relative to the module:

```powershell
$resourceFolder = if($mockPsScriptRoot){ Join-Path $mockPsScriptRoot 'resource' }else{ Join-Path $PSScriptRoot 'resource' }
$template = Get-Content -Path (Join-Path $resourceFolder 'welcome.txt') -Raw
```

`$PSScriptRoot` is the module's folder once it's built. A test sets `$mockPsScriptRoot` to the `source` folder instead.

> **Resources aren't scanned for secrets.** Lint and Project Rules, SecretsScan included, only read the `.ps1` files in `source/`'s code folders, never `source/resource/` or `source/bin/`, which are copied into the module, and published, as they are. Never put a token, key, password or connection string in a resource file: read it at runtime, from an environment variable or a secret store.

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

### Testing on more platforms

The Pester workflow tests each pull request on Ubuntu, with PowerShell 7. Test wherever the module is meant to run:

- **Windows and macOS, on GitHub:** `pesterTest.yml` has an optional job for them at the end, commented out. Remove the `#` from its lines. Those runs fail the check if a test fails, while the pull request comment and coverage come from the Ubuntu run.
- **Windows and macOS, on Azure DevOps:** the Pester pipeline runs on `ubuntu-latest`. Add a job for each other `vmImage`, such as `windows-latest`, running `./scripts/Invoke-MFPester.ps1`.
- **An older PowerShell,** when the Project facts' **Runs on** is lower than 7: the templates only test with PowerShell 7, so add a job that runs the tests on that version too, such as Windows PowerShell 5.1 on a Windows runner.

A workflow changed like this is the project's own from then on: `Update-MFProjectTemplate` writes ModuleForge's next version beside it, as a `.new` file, for you to bring the changes across.

**In this project, aim for at least 75% code coverage**, as `./scripts/Invoke-MFPester.ps1` and `Invoke-MFPreFlight` report it, and for every new or changed function to be covered. *Change the figure to suit the project.* Coverage counts the functions in `source/`, not classes, enums or resources. Tests beside classes, enums and validation attributes still run, as `New-MFFunction` puts them there.

### Testing the published module

Unit tests load functions straight from `source/`, so they can't see what the build changes, or how the module behaves once installed with the modules it depends on. Those tests go in `buildTest/`:

- **What they're for:** integration tests that call the module as a user would, tests that need its real dependencies, such as another module in `RequiredModules`, and checks of what the build produced.
- **How they run:** the Build Test workflow installs the version Build and Release just published, then runs every `*.Tests.ps1` in `buildTest/` against it. Turn it on with `Add-MFProjectWorkflow -Name BuildTest`. `buildTest/Module.Build.Tests.ps1` already checks the module exports what the source declares, and ships its about topics, and ModuleForge keeps it up to date.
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

Commit messages follow [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/): `<type>(<scope>)!: <description>`, with an optional body. ModuleForge reads them to write the release notes, so the types it lists, and what it does with scopes and `!`, are in the [Project facts](#commit-prefixes). `Get-MFGitPrefixHelp` shows them from the command line, and `Test-MFCommitMessage` checks a message before you commit it.

- **Describe the result, as it will read in the release notes:** `feat(Get-Thing): returns objects with a Name property`. 120 characters or fewer reads best, with detail in the body.
- **Scope:** `feat(Get-Thing):` says what part of the module a change is about. See [Scopes](#scopes).
- **Breaking changes:** `feat(Get-Thing)!:`, or a `BREAKING CHANGE:` line in the body, only for something released as stable that callers rely on. A change to something new in the current prerelease series isn't breaking.
- **Leave a commit out** of the release notes with a `skip-changelog: true` line in its body, such as a fix to something new in the series.
- **Work on a branch from an up-to-date `main`**, one change per branch, and open a pull request into `main`. Don't commit straight to `main`.
- **Fill in the pull request template:** notes for reviewers, the type of change, and the Release choice to make after it merges. `Invoke-MFPreFlight` says which.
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

### Build and Release is run by hand

Nothing is built, tagged, released or published when a pull request merges. A person decides when a version is ready, and runs **Build and Release**: on GitHub from the Actions tab, with **Run workflow**, and on Azure DevOps by running its pipeline. AI assistants don't run it.

Each run asks for a **Release choice**. `Get-MFProject` and `Invoke-MFPreFlight` say which the changes need:

- **New Prerelease Series: major** or **minor**, once, on the first breaking change or feature since the last stable release.
- **Next Prerelease**, for each build after that, as often as you like.
- **Promote to Stable**, when the latest prerelease is tested and ready. It rebuilds the commit that prerelease was built from, as the stable version, rather than relabelling the prerelease's package, as the version is written into the manifest and the release notes. It stops if anything has been merged since that prerelease, as no prerelease has tested it: run Next Prerelease first, or tick **allow_unreleased_changes** to promote anyway.

Before you run it:

- **Pester must have passed on the commit being released.** Build and Release checks this first, and stops if not. For a merge, the run on the pull request's last commit counts. On GitHub it looks the run up by commit, so Pester running on another pull request meanwhile doesn't matter. On Azure DevOps, the branch policy's build validation runs Pester on each pull request instead. If several pull requests merge in a row, rebase each onto `main` before merging it, so the last one's Pester run tested them together.
- **Try a dry run** when unsure. It works out the version and builds, without tagging, releasing or publishing anything.

Each run starts its summary with a **release plan**, the latest version, the choice, and the version it builds, then tags the commit, publishes the package, and, on GitHub, adds a release with the notes. A rerun of a run that already tagged its commit finishes that version, rather than making another.

---

## Lint and Project Rules

Each pull request runs two kinds of lint, and each posts its own comment:

- **Lint:** PSScriptAnalyzer's built-in rules, over `source/`. Its findings are advice on common PowerShell mistakes and style.
- **Project Rules:** this project's own rules, from the `PSScriptAnalyzer/` folder. ModuleForge provides rule sets to start from, listed in the [Project facts](#project-facts):
  - **CLM**: code that won't run in Constrained Language Mode
  - **HelpExamples**: public functions without a help example, and examples that use a parameter their function doesn't have
  - **ArrayAddition**: `+=` on an array, which copies it each time
  - **NestedFunctions**: a function defined inside another
  - **CrossPlatform**: code that only works on some platforms, such as `\` in paths or Windows-only commands
  - **SecretsScan**: tokens, keys and passwords written into the code

  `Add-MFProjectRules` adds them, all or by name with `-RuleSet`, and turns on the Project Rules workflow. You can write rules of your own too: a module of `Measure-*` functions in `PSScriptAnalyzer/rules/<Name>/`. To drop a rule set, delete its folder.

**In this project, Lint and Project Rules findings are: advisory.** They comment on a pull request, and never block it, but explain or fix any you add. *Change this line to **binding**, and say which, such as lint Errors or particular rule sets, if their findings must be fixed or suppressed before a pull request merges.*

To keep a finding on purpose, suppress it on the function, by the rule's name, with a reason:

```powershell
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFNestedFunction', '', Justification = 'Why it is right here')]
```

If the Project facts list no Project Rules, and you don't plan to add any, delete this section.

---

## Workflows, pipelines and support files

ModuleForge gives a project the files its pipelines need. Add them with these commands, and keep them up to date with `Update-MFProjectTemplate`:

| Command | Adds |
| --- | --- |
| `Add-MFGithubScaffold` | GitHub Actions workflows, in `.github/workflows/`, and a pull request template |
| `Add-MFAzureDevOpsScaffold` | Azure DevOps pipelines, in `.azuredevops/pipelines/`, and a pull request template |
| `Add-MFProjectWorkflow -Name <Name>` | An optional workflow: `BuildTest`, `ProjectRules`, `DocsUpdate` or `PSGalleryRelease`, or the other pull request template, `DetailedPullRequestTemplate` or `PullRequestTemplate` |
| `Add-MFProjectRules` | Project Rules, in `PSScriptAnalyzer/`, and their workflow |
| `Add-MFProjectScripts` | The `scripts/` the workflows run. The scaffolds add these too |
| `Add-MFConventions` | This file, and `AGENTS.md` |

Both scaffolds add the same workflows: Pester and lint on each pull request, and Build and Release, run by hand. The platforms differ in how they're set up:

| | GitHub Actions | Azure DevOps |
| --- | --- | --- |
| Starting the workflows | GitHub picks them up once they're pushed | Create a pipeline for each file in `.azuredevops/pipelines/`, by hand |
| Running on pull requests | Automatic | Add the Pester, lint and Project Rules pipelines to `main`'s branch policies, as build validation |
| Where releases go | GitHub Packages, with a GitHub release for each version | The Azure Artifacts feed in Build and Release's settings |
| Extra optional workflows | `DocsUpdate`, which needs a `DOCS_PAT` secret and a `docs` branch, and `PSGalleryRelease`, which needs a `PSGALLERY` secret | None |
| Build Test | Starts after Build and Release | Starts after Build and Release, which its trigger names. Call that pipeline `Build and Release`, or change the trigger's `source:` to its name |

`Get-MFProjectTemplate` shows which of these files are current, outdated or changed by you. Change a ModuleForge file only when you mean to, as `Update-MFProjectTemplate` then writes its new version beside yours as a `.new` file, for you to compare, rather than updating it.

---

## Upgrading ModuleForge

A newer ModuleForge can bring updated workflows, scripts, Build Test and Project Rules. Upgrade in a branch and pull request of its own, so it's easy to review, and to undo:

1. **Read [What's New](https://adrian-andersson.github.io/ModuleForge/whats-new.html)** for the version, especially its upgrade notes.
2. **Install it locally:** `Install-PSResource ModuleForge`, with `-Prerelease` for a prerelease, then start a new session, so the new version is the one loaded.
3. **Move the pin in `BuildDependencies.psd1`**, so CI builds with the same version. `Invoke-MFPreFlight` warns when the two differ.
4. **Update the project's files:** `Get-MFProjectTemplate` shows what's outdated, and `Update-MFProjectTemplate` updates it, along with the Project facts in this file. For each file you've changed, it writes ModuleForge's new version beside it as a `.new` file: bring across what you want, then delete the `.new` file.
5. **Add anything new you want:** `Update-MFProjectTemplate` only updates what the project already has, so add new rule sets with `Add-MFProjectRules -RuleSet <Name>`, and new optional workflows with `Add-MFProjectWorkflow -Name <Name>`.
6. **Run `Invoke-MFPreFlight`**, and commit with `ci:` or `chore:`, such as `ci: workflows and scripts from ModuleForge 1.6.0`.

The text of this file, outside the Project facts, is the project's own, so an upgrade doesn't change it. To see what a newer ModuleForge would write, run `Add-MFConventions -Force` in a scratch copy of the project, and bring across what's useful.

---

## Definition of done

A change is ready for a pull request when `Invoke-MFPreFlight` shows:

- [ ] **Tests** passed, with each new or changed function tested, and coverage at the figure in [Tests](#tests)
- [ ] **Commits** passed, with each subject in the release notes
- [ ] **Lint** and **ProjectRules** have nothing new you didn't mean
- [ ] **Build** and **BuildTest** passed, with tests in `buildTest/` for anything that needs the installed module or its dependencies
- [ ] **Templates** has nothing outdated or missing

and each new public function has help with an `.EXAMPLE`.

---

## Don't touch

- `build/`: build output
- `docs/functions/`, if the project has a docs site: generated from the help in your functions, so change the help instead
- the files ModuleForge manages, such as the workflows and `scripts/`, except deliberately. `Update-MFProjectTemplate` updates them, and writes a `.new` file beside any you've changed
- the Project facts block in this file: change the settings instead, with `Update-MFProject`
- the pins in `BuildDependencies.psd1`, unless that's the change
- version tags

---

## Gotchas

- **Classes and enums aren't reloaded** in a session that has already imported the module. Start a new session to try changes to them.
- **Classes and load order.** Classes are built into the module before functions, in file order. A class that uses one in another file can show `TypeNotFound` in your editor, and in the build's notes, even when it works. Classes that depend on each other load most reliably in one file.
- **Pester discovery runs before `BeforeAll`.** Variables set at the top of a test file aren't there when the tests run.
- **`.Add()` returns a value.** Use `$null = $list.Add($item)`.
- **`Write-Host` can't be captured or silenced** the way the other streams can, which is why the [Rules](#rules) avoid it.
- **Merging two pull requests in a row stops Build and Release** at its Pester check. See [Build and Release is run by hand](#build-and-release-is-run-by-hand).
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
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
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
- Run `Get-MFProject` at the start of a session for where the project stands, and `Invoke-MFPreFlight` before saying work is done. Report what it says, including Findings and Warnings.
- While you work, `Invoke-MFPreFlight -TestScope Affected -Skip Build,BuildTest` is a quicker check: only the tests for the files you've changed, and for the files that use them. `-TestScope Changed` is quicker still, without the files that use them. Neither measures coverage, so run the full `Invoke-MFPreFlight` before saying work is done. The full run can take several minutes, so if your shell times out, run it in the background.
- Use the commands in the [Project facts](#commands), rather than doing their work by hand, and copy the [samples](#samples) rather than writing from scratch. Both match what the build, the docs and Project Rules expect.
- Keep each change to one function, or one closely related set, so each pull request is small and its commits have one scope.
- Don't release or publish, or run Build and Release. A person runs it by hand, when they decide a version is ready: see [Build and Release is run by hand](#build-and-release-is-run-by-hand). Say which Release choice the changes need, from `Invoke-MFPreFlight`, instead.
- If a rule here seems wrong for the task, ask rather than work around it.

---

## Links

- [ModuleForge documentation](https://adrian-andersson.github.io/ModuleForge/)
- [Commit Prefixes](https://adrian-andersson.github.io/ModuleForge/commit-prefixes.html)
- [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/)
- [Semantic Versioning 2.0.0](https://semver.org/)
- [Making the Most of Releases](https://adrian-andersson.github.io/ModuleForge/tutorials/releases.html)
- [Project Rules](https://adrian-andersson.github.io/ModuleForge/Concepts/ProjectRules.html)
