# ModuleForge Roadmap

## v1.5.0

Built out over a series of prereleases. At a confidence point, review what's left, move it to 1.6, then release 1.5.0 as stable.

- [x] **Stronger build provenance** (1.5.0-prev001). Builds in GitHub Actions or Azure Pipelines add values that can be checked against the CI platform to the `.psm1` header and the manifest, beside the ModuleForge version, hashes and build date. In the manifest they're one section, `PrivateData.ModuleForge`, with the CI values under `Source` (1.5.0-prev002):
  - The commit SHA and branch. `include_source_metadata` already records these, but only in the package metadata, which is lost once the module is installed
  - The repository, and the run ID, attempt and URL (`GITHUB_RUN_ID` / `GITHUB_RUN_ATTEMPT`; Azure DevOps `Build.BuildId`). Unique per build like a GUID, and it leads to the run's logs and release plan
  - Detected from the platform's own environment variables, so no workflow changes are needed. Local builds leave them out, and `-NoBuildProvenance` turns all of it off
  - The `sourceProvenance` project setting (1.5.0-prev003) keeps private repositories out of published modules: Auto, the default, records the repository, branch and run URL only for a public GitHub repository, and otherwise just the commit, run ID and attempt. Full, Minimal and None override it. `BuildDate` records its UTC offset
  - These are traceable, not unforgeable: anyone can write values into a manifest. Proving where a package came from needs a signature, so consider GitHub artifact attestations (`actions/attest-build-provenance`) alongside code signing, below
- [x] **Downstream testing on ModuleForge's own releases.** Each release's notes get a Downstream testing table, redrawn as results arrive from Test.Private, AZDTest, Test.Public, the docs PR and the PSGallery publish. ModuleForge's own CI, not a feature of the module:
  - Each check posts a commit status named `downstream/<Check> (<Version>)` to the release's commit, as pending, then its result. Only runs asked to test a specific ModuleForge version report, so a test repository's own builds never do. The test repositories use fine-grained tokens with only Commit statuses: write on ModuleForge
  - The Downstream Status workflow starts on each status, rebuilds the table from every status on the commit, and rewrites only its marked section of the notes. Reported text is shown as plain text, and only the owner's and ModuleForge's own workflows' results are accepted
  - Depends on GitHub's commit status API and `on: status`. If either is ever retired, only `.github/scripts` and the workflow change
- [x] **Build can't silently drop a file** (1.5.0-prev006). A source file that can't be read (locked, mid-save) can leave its functions out of the `.psm1` and `FunctionsToExport`, and the build still succeeds. The Pester gate has already passed by then, so nothing stops it shipping. Found on review, not seen in the wild:
  - `Get-MFFolderItemDetails` reads files in a job and collects them with `Receive-Job`, without checking the job's state or its error stream
  - The scriptblock calls `Parser::ParseFile` with its errors discarded (`[ref]$null`)
  - `Build-MFProject` never compares the source files it found with what it wrote
  - Fix: fail the build on any job error or parse error, then check every source file was processed and every public function is in `FunctionsToExport` and the `.psm1`. Build Test only catches missing *public* functions, after publishing, and only where it's enabled
  - Done: the job fails on a file it can't read or parse, naming the file and line. A locked file comes back from `ParseFile` as a parse error at line 0, not an exception. `TypeNotFound` and `CustomAttributeTypeNotFound` are left out, as a class referring to a type in another file is valid and its AST is complete. `Get-MFFolderItemDetails` fails on any job error or a missing result, and `Build-MFProject` re-parses the source and the built `.psm1` (`Get-MFMissingBuildFunction`) to check every function is built and every public one exported. Dot-sourcing class files for type analysis now warns instead of failing quietly
- [x] **Build Test results in the release notes** (1.5.0-prev006). The Build Test template writes a Build Test section into the tested version's GitHub release notes: the result, passed/failed/total, the ModuleForge version it was built with, when, and a link to the run. On by default, with the template saying how to turn it off
  - Two jobs, like the PR comment workflows: the tests run read-only, as now, and pass their counts on; a second job with `contents: write` runs none of the module's code and only writes the section. It runs even when the tests fail
  - Between hidden markers, so a re-run replaces it and the rest of the notes, including the author's own edits, are left alone. Reported text is shown as plain text, as in ModuleForge's own Downstream testing table
  - Azure DevOps has no release notes, so its Build Test adds the same summary to the run's Extensions tab
  - Existing projects get it by updating their workflows. Mention it in the 1.5.0 What's New beside the updating tutorial
  - Done: turned off with `Update-MFProject -BuildTestReleaseNotes $false`, which sets `buildTestReleaseNotes` in `moduleForgeConfig.xml`, rather than by editing the workflow, so it still matches its template for Managed project workflows. A config without the setting counts as on. The writer job reads it from a sparse checkout of just that file, so the test job, which runs the module, can't affect it. Azure DevOps always shows its summary, as that's on the run, not published. As the test job runs the published module, the writer uses only values of the expected shape: versions that look like versions, whole numbers and a known result. The scripts are tested by reading them out of the templates (`tests/BuildTest.Summary.Tests.ps1`). What's New still to do, on the docs branch
- [x] **`CrossPlatform` Project Rules template** (1.5.0-prev006). Done as one rule per check (`Measure-MFCrossPlatformPath`, `PathSeparator`, `EnvironmentVariable`, `Command`, `Registry`, `Exe` and `FileNameCase`), so each can be suppressed by name: suppression IDs on a single rule raise errors, as PSScriptAnalyzer calls custom rules once per script block. The file is analysed once and shared between them. Also flags splitting `$env:PATH` on `;`, and the aliases PowerShell leaves out on Linux and macOS, such as `ls`. It checks the other way round too, as the CI templates run on Linux, where Linux-only code passes and then fails for Windows users: `$env:HOME` and `$env:USER`, folders such as `/tmp`, splitting `$env:PATH` on `:`, and tools such as `grep` and `chmod`. Only a platform check that stops the function, such as `if(!$IsWindows){ throw }`, guards the code after it. ModuleForge runs it on itself, clean. Test.Private and AZDTest.Private plant one of each finding in `Get-LaunchSiteReport`. Docs still to do. Originally: flags code that works on Windows but not Linux or macOS: hard-coded `\` path separators (use `Join-Path` or `[IO.Path]::DirectorySeparatorChar`), Windows-only environment variables (`$env:USERPROFILE`, `$env:APPDATA`, `$env:TEMP`, `$env:COMPUTERNAME`, `$env:USERNAME`), Windows-only commands and modules (`Resolve-DnsName`, `Get-WmiObject`, `Get-CimInstance`, the registry provider, `Get-EventLog`, `*-Service`, `Get-Acl` and friends), `.exe` assumptions, and case-sensitive file name mismatches. Information severity where it might be guarded by an `$IsWindows` check, Warning otherwise
- [x] **`SecretsScan` Project Rules template** (1.5.0-prev007). One rule per check, each suppressible by name: `Token` (GitHub, AWS, Azure AD and Azure DevOps, NuGet and PowerShell Gallery, npm, PyPI, Slack, Google and Stripe keys, and JSON web tokens) and `PrivateKey` (a PEM header followed by key data, so a header in documentation isn't reported) are Errors. `ConnectionString` reports Azure `AccountKey=`, `SharedAccessKey=` and SAS `sig=` as Errors, and `Password=` as a Warning. `Password` warns about a literal given to a variable, parameter default or hashtable key whose name ends like a secret (not `$pwd`), or to `ConvertTo-SecureString -AsPlainText`. Strings, comments and bare arguments are all checked, from the file's tokens. Messages give the kind of secret, its first four characters and its length, never the value, as they go into pull request comments. ModuleForge's own tests build their fake secrets at runtime, so this public repository never holds one; Test.Private and AZDTest.Private plant one of each in `Get-LaunchCredential`. Project Rules only scans the source code folders, so secrets in tests, scripts and workflow files aren't covered
- [ ] **`New-MFProject -AddConventions`**, and `Add-MFConventions` for existing projects - adds `CONVENTIONS.md` to the project root: the project's conventions in one place, for people and for AI-assisted development ("read CONVENTIONS.md and follow it"). Named conventions rather than quickstart, as it covers far more than getting started. It covers:
  - Folder layout and grouping files into subfolders, one function per file named after it, and the `functions` / `private` / `classes` / `enums` / `validationClasses` split
  - Every function has its own Pester suite, beside it or in `tests/`, or both, whichever suits the project
  - The test dependency loader (`Get-MFTestDependency` and the walk-up to the project root) as a ready-to-copy scriptblock
  - Mocking, so tests never depend on installed modules, and the `$mockPsScriptRoot` pattern for resources
  - Commit prefixes, types of change and the release cycle: start a series once, Next Prerelease while iterating, Promote to Stable when done
  - A change is only breaking if it breaks something released as stable. Changing something that has only existed in the current prerelease series is not breaking, as prereleases make no compatibility promise
  - Aliases for functions, and keeping old parameter names as aliases so renames aren't breaking
  - Single quotes unless the string needs expanding
  - Large blocks of text go in a `.txt` file in `source/resource`, not in the code, with a sample of reading it in a function (`Join-Path $PSScriptRoot 'resource'`) and in its Pester test (`$mockPsScriptRoot`)
  - Comments explain why, not what, such as "done this way to handle an edge case: …". Prefer `Write-Verbose`, and `Write-Warning` where appropriate, over a comment, so the explanation is there at runtime too
  - `Write-Verbose` as progress markers in loops and between sections of code, so `-Verbose` shows where a run is. Not in very short loops, where it adds nothing
  - Argument completers, and that a completer function must be public (in `source/functions`) or it won't be found when the completer runs
  - The Project Rules in use, that they're advisory, to check with the project owner, and to write custom rules where they help
  - Adding operating systems to the Pester matrix where the module is cross-platform
  - Also worth including: comment-based help with an `.EXAMPLE` (the docs are generated from it), streams (`Write-Verbose` and `Write-Information`, not `Write-Host`, and no accidental pipeline output), approved verbs and singular nouns, running Pester, the build and Project Rules locally, and never editing `build/`
  - Consider also writing `AGENTS.md` (or pointing `CLAUDE.md` / `.github/copilot-instructions.md` at it), so AI tools pick it up without being told
  - Stamp it with the ModuleForge version, as it will drift like the workflows (see Managed project workflows, below)
  - How versions come from git tags: the latest `v*` tag is the current version, so a tag added or moved by hand changes the next version, and tags shouldn't be used for anything else
  - Build Test and how build dependencies work: `BuildDependencies.psd1` pins what CI installs, and `testDependencies` decides what the Pester workflows install
  - Add `build/` and `coverage.xml` to `.gitignore`
  - Running Build and Release: the Release choice, the Pester gate, dry runs and reading the release plan
  - Enabling optional workflows: rename the `.example` file for now, until managed workflows replace that
  - Exactly where each kind of file goes: public functions, private helpers, classes, enums, validators, resources, tests, and `buildTest/`
  - Testing and building locally when needed, with the exact commands to paste: `scripts/Invoke-MFPester.ps1`, `Build-MFProject` or `Invoke-MFBuildPreRelease`, `scripts/Invoke-MFProjectRules.ps1` and PSScriptAnalyzer, and importing the built module from `build/` to check it
  - Prefer PowerShell 7.6+ and PSResourceGet (`Install-PSResource`) over Windows PowerShell and PowerShellGet (`Install-Module`), plus a note on PowerShell 7.6 (content to confirm)
  - Links to the ModuleForge docs, repository and PowerShell Gallery page
  - For AI agents especially:
    - Recommended samples, not rules: a function (help block with `.EXAMPLE`, `CmdletBinding`, the verbose and debug lines) and its test (project root walk-up, `Get-MFTestDependency`, clean environment check), ready to copy. Agents copy what they're shown more reliably than they follow descriptions
    - A definition of done for a change: function, test, help example, lint and Project Rules clean, prefixed commit
    - What not to touch: `build/`, generated `docs/functions`, `.example` files unless enabling one, and the pins in `BuildDependencies.psd1`
    - Where project settings live: `moduleForgeConfig.xml` for manifest data, `RequiredModules` and `testDependencies`
    - Known gotchas: Pester's discovery and run phases, class load order and TypeNotFound noise, `$null =` for `.Add()`, `Write-Host`, and one PR before Build and Release because of the Pester gate
    - Rules first and explanations after, with stable headings, so an agent can find a section without reading it all
- [ ] Optional code-signing support in the pipeline - keep it simple: the workflow checks for a code-signing cert and, if present, signs the module **before** the local publish step. Opt-in (no cert = no-op), so it never gets in the way. Design note: signing is intentionally not used by MF's own pipeline; the hard part is testing it (would require handling a real private+public key pair), so the test story needs thought. Pairs with the docs signing tutorial below. Moved from 1.4.0: it needs to be done well, not quickly
- [x] **Breaking changes, scopes and attribution in the changelog** (1.5.0-prev007). Breaking Changes come first, from `type!:` or a `BREAKING CHANGE:` line in the body, whatever the type, and are listed only there. Commits with a scope are grouped under a bullet for it, unscoped ones first. Only the subject is shown: bodies were tried and made the notes far longer, and the attribution links to the full message instead. The body is read for `BREAKING CHANGE:` and `skip-changelog: true`. `changelogAttribution` in `moduleForgeConfig.xml` (`Update-MFProject -ChangelogAttribution`, off by default) ends each entry with the author's name, never an @mention, and the pull request it came in through, or its commit, linked from `projectUri` for GitHub and Azure DevOps. Squash merges keep their prefix, as Azure DevOps' `Merged PR 12:` and GitHub's ` (#12)` are read past. Sections are in reading order rather than by prefix name. No version bump comes from `!`, as prefixes never choose the version
- [ ] Configurable changelog prefixes - let a project define its own prefix map in `moduleForgeConfig.xml`, so `Get-MFGitChangeLog`, `Write-MFModuleDocs` and `Get-MFGitPrefixHelp` all use it without pipeline edits. Editing the `Get-MFGitChangeLog` call in a pipeline is the only project-wide option today, it does not reach the docs changelog, and `Add-MF*Scaffold -Force` overwrites it. Keep the defaults in one place when doing this, as `Get-MFGitChangeLog` and `Get-MFGitPrefixHelp` each hold a copy (kept in step by a test). With the defaults in config, add `ci:` as a known prefix that's excluded by default, like `chore:` and `test:`, so it's one line to turn on. CI changes rarely belong in release notes, but `ci:` is common, and the prefix help currently tells people to use `chore:` instead for no difference in output
- [ ] Managed project workflows, replacing the manual update in [Updating Your Workflows and Templates](https://adrian-andersson.github.io/ModuleForge/tutorials/updating-scaffold.html):
  - `Add-MFProjectWorkflows -Workflow`, following the `Add-MFProjectRules -RuleSet` pattern. Templates stay in their platform folders, so no refactor of the resources. Optional workflows are enabled by name, replacing the `.example` rename, so every enabled workflow has a known file to update. The pull request template is one of the choices, and `Add-MFProjectRules` uses it to enable its workflow
  - `Add-MFGithubScaffold` and `Add-MFAzureDevOpsScaffold` become wrappers, keeping their parameters and `-Force` behaviour, so nothing breaks
  - `Test-MFProjectWorkflows` reports each file as current, outdated, customised or missing, without changing anything. ModuleForge ships the hashes of every template version it has released, generated from the history of `source/resource` (including old file names), with line endings normalised. No setup is needed in existing projects, including ones updated by hand for 1.4.1
  - Updating overwrites files that match a known template, and writes a `.new` file beside customised ones with a warning, so most updates need no review
  - Rewrite the tutorial around it
- [ ] Consider `ai-assisted: true` commit footer token - surface AI-assisted commits in changelog (under consideration)

## Docs Site

- [ ] Add document signing tutorial - working YAML example showing how to bolt signing onto the existing pipeline

## Discoverability / SEO

Improve SEO

- [ ] **Add `jekyll-sitemap` plugin** to docs `_config.yml` (already have `jekyll-seo-tag`; sitemap is on the GH Pages allowlist) so crawlers get a `sitemap.xml`.
- [ ] **Put the keyword in the title** - change docs `title` / add a `tagline` so page `<title>`s carry "PowerShell" (e.g. `ModuleForge - PowerShell Module Build Tool`).
- [ ] **Add an icon + OG/social image** - `iconUri` in the manifest is empty and links unfurl blank; a social card lifts click-through and backlinks.
- [ ] **Register with Google Search Console** - verify the site and submit the sitemap; lets us see actual indexing/ranking.
- [ ] **Build backlinks** - PR to `awesome-powershell`, a dev.to / r/PowerShell launch post.

## Considerations

- **GitHub Environments for releases** - an `environment:` on Build and Release and the PSGallery release workflow would allow a `main`-only branch restriction (nothing stops a release from a PR branch today), required reviewers, and environment-scoped secrets such as the PSGallery key. Small change; PSGallery is the strongest case, as a publish there can't be undone

- **Out of scope: integration testing, private or authenticated dependency feeds, and the secrets they need.** ModuleForge does unit testing; anything needing real or private dependencies is the user's to run, in a separate runner or repository if needed. `BuildDependencies.psd1` can name any feed already registered on the runner. Decided during 1.4.0-prev003, as an integration tier kept adding jobs, config files and secrets handling

- **Configurable Pester settings** via `pesterConfig.xml` - stay opinionated for now; the fixed defaults are a feature

## Community Contributions

The following areas are out of scope for the core maintainers but welcome as community contributions. If you'd like to collaborate and add support, please open an issue to request contributor access.

- **GitLab scaffold** - CI/CD pipeline and repo scaffold templates targeting GitLab
- **DSC resource support** - support for authoring and packaging DSC resources
