---
layout: default
title: Working with AI
nav_order: 7.5
---

# Working with AI

ModuleForge is built to work well with AI coding assistants, such as Claude Code, GitHub Copilot, Codex or Cursor. An assistant does its best work when it knows the project's rules, can check where things stand, and can prove its change works before saying it's done. ModuleForge gives it all three, in plain files and commands that any tool can use:

| An assistant needs | ModuleForge gives it |
| --- | --- |
| The project's rules and facts | `CONVENTIONS.md`, with a Project facts block ModuleForge keeps true, and `AGENTS.md` pointing to it |
| How ModuleForge works | `Get-Help about_ModuleForge` |
| What this ModuleForge can do | `Get-MFVersion`, which lists its features by name |
| Where the project stands | `Get-MFProject`, in about a second, or `Get-MFProject -AsJson` |
| The right way to add things | `New-MFFunction`, and the commands in the Project facts |
| To know what's already there | `Find-MFSimilarFunction`, which finds functions by what they do, and those most like a new one |
| Commit messages the release notes will list | `Test-MFCommitMessage`, before each commit, and `-Range` for a whole branch |
| Proof the change works | `Invoke-MFPreFlight`, which runs what the pipelines will, on a snapshot, so work can go on meanwhile |
| A reviewer who can see what was loosened | The Exceptions check: every new suppression, skipped test and lowered target |

---

## 1. Give it the rules: CONVENTIONS.md

```powershell
Add-MFConventions
```

Or `New-MFProject -AddConventions` for a new project. It adds two files to the project root:

- **`CONVENTIONS.md`**: how the module is built, tested and released. It has rules first, then the reasons, samples of a function and its test, a definition of done, and a section for AI assistants. It's yours to change, apart from one block.
- **`AGENTS.md`**: a few lines saying to read and follow `CONVENTIONS.md`. Many AI tools read `AGENTS.md` first, by themselves. An `AGENTS.md` the project already has is never changed, and you're warned if it doesn't mention `CONVENTIONS.md`.

### The Project facts block

Near the top of `CONVENTIONS.md`, between `<!-- moduleforge:start -->` and `<!-- moduleforge:end -->`, ModuleForge writes the project's facts from its settings:

- the module, and the PowerShell version it runs on
- where exported and private functions go, and where tests go
- the CI, optional workflows and Project Rules in use
- which runners the tests use, the coverage targets, and whether missing one fails the check
- whether lint findings fail the check, and which Project Rules do
- which branches can release, and whether a stable release goes to PSGallery
- the commit prefixes, including your own `changeLogTypes`
- the ModuleForge version CI builds with
- the command for each step

Facts written by hand go stale. These don't: when a setting changes, such as a workflow turned on or a prefix added, `Get-MFProjectTemplate` shows the block as Outdated, `Invoke-MFPreFlight` warns about it, and `Update-MFProjectTemplate` rewrites the block, and only the block. So change the settings, with `Update-MFProject`, rather than the block.

### Make it yours

What must pass is a setting, and no longer a line of prose for an assistant to interpret. Set it once, and the pipelines, preflight and the Project facts all agree:

```powershell
Update-MFProject -CoverageTarget 80 -ProjectRulesMustPass SecretsScan, PesterIntegrity
```

See [Deciding What a Pull Request Must Pass](./tutorials/pull-request-checks.md). That matters with an assistant: "coverage must be 80%" in a document is a request. `coverageMustPass` is a check that fails.

The rest of `CONVENTIONS.md` is yours to edit, such as whether the project is Windows-only. Code is expected to run on Windows, Linux and macOS otherwise. Add your own rules too. They're read by people and assistants alike.

### Other tools' instruction files

Some tools read a file of their own, such as `CLAUDE.md` or `.github/copilot-instructions.md`. Rather than copying the conventions into each, have it say "Read and follow CONVENTIONS.md", so there's one place to change.

---

## 2. Start each session: Get-MFVersion and Get-MFProject

```powershell
Get-MFVersion -AsJson
```

An assistant's instructions are often written for one ModuleForge version, and the machine has another. `Get-MFVersion`, new in 1.6, says which is loaded, prerelease label included, and lists what it can do as named **features**, such as `PreFlight.Snapshot` or `CommitMessage.Range`. So an assistant checks for the feature it's about to use, instead of comparing version numbers. `-Schema` gives the shape of each command's `-AsJson` output.

```powershell
Get-MFProject
```

It shows where the project stands, without running anything slow: the settings, with defaults filled in, the latest and last stable versions, the Release choice the changes since the last stable release need, and whether the workflows and scripts are up to date. Its output is objects, so an assistant can read any part of it:

```powershell
(Get-MFProject).NextReleaseDetail.Features   # the commits that call for a new minor series
```

From 1.6 it answers more of what an assistant would otherwise go looking for:

| Field | Says |
| --- | --- |
| `Git` | The branch, whether it's the default one, ahead and behind, and how many files are staged, changed and new |
| `NextReleaseDetail.ReleaseNeeded` | `$false` when nothing since the last release would go in the notes, so there's nothing to suggest releasing |
| `ModuleForgePinStatus` | Whether CI builds with the ModuleForge that's loaded |
| `CommandPrefix` | The prefix the project's commands share, such as `MF`, so a new function gets the same one |
| `AgentFiles` | Whether `AGENTS.md` and `CONVENTIONS.md` are there and current |
| `IgnoredOutputs` | Whether git ignores `build/` and `coverage.xml` |
| `Repositories`, `Dependencies` | The [repository policy](./Concepts/RepositoryPolicy.md), and each pinned module with whether this machine has it |
| `DefaultDifferences`, from 1.7 | The settings that check less than a new project's do, whether anyone chose them, and the command that changes each |
| `Audit`, with `-Audit` | Files the build leaves out, files with no test, private functions nothing calls, commands nothing provides, and code repeated across functions |

An assistant working in a terminal reads JSON more reliably than a table, which cuts long values off. `Get-MFProject -AsJson` gives every field, including the version tags since the last stable release:

```powershell
Get-MFProject -AsJson
```

For how ModuleForge itself works, `Get-Help about_ModuleForge` sets out the workflow, and each command has its own help.

---

## 3. While working

- **`New-MFFunction -Name Get-Thing`** makes the function and its test, in the right folders, from the project's templates. `-Type Private`, `Classes`, `Enums` or `ValidationClasses` for other kinds.
- **`Invoke-MFBuildPreRelease -Import`** builds the module as `0.0.0-zprevNNN` and imports it, to try a change in the session. PowerShell can't reload classes or enums once imported, so a change to one needs a new session.
- **`./scripts/Invoke-MFPester.ps1`** runs the tests with coverage, as the pull request pipeline does. With `-AsJson`, it writes only a summary: the counts, and each failed test with its file and the first line of its error.
- **`Invoke-MFPreFlight -TestScope Affected -Skip Build,BuildTest`** is the quick check while working. It runs the tests for the files changed on the branch, including ones not yet committed, and for every file that uses them, found from the dependency tree, so a change to a private function also runs the tests of the functions that call it. Lint and Project Rules check everything, in a fraction of the time. `-TestScope Changed` runs only the tests for the changed files, which is quicker still. The Tests result's Detail names any changed file that no test mentions, which is often a test still to write. Neither measures coverage, so they don't replace the full preflight below.

### Before a new function: Find-MFSimilarFunction -Text

An assistant can ask whether the module has a function for the job before writing one, in a few wordings at once:

```powershell
Find-MFSimilarFunction -Text 'mask credentials', 'remove passwords from text' -AsJson
```

Each result has the function's parameters, how many others call it, and its file and line, so the assistant can judge it without opening every file.

### After each new function: Find-MFSimilarFunction -Name

An assistant that can't see the whole module writes a helper it already has. From 1.7, one command checks:

```powershell
Find-MFSimilarFunction -Name Read-ExcelRow -AsJson
```

It lists the functions most like the new one, with what they share, so the assistant can read them and use what's there. Preflight's Audit finds code that was copied outright. See [Finding Repeated and Similar Code](./tutorials/repeated-code.md).

### Before each commit: Test-MFCommitMessage

The commit subjects become the release notes, so a commit with the wrong prefix is a change the notes leave out. `Test-MFCommitMessage` says, before the commit, whether the notes will list it:

```powershell
Test-MFCommitMessage 'feature(Get-Thing): adds -Force'
```

```
Valid      : False
Subject    : feature(Get-Thing): adds -Force
Outcome    : UnknownPrefix
Prefix     : feature
Scope      : Get-Thing
Reason     : feature: isn't a prefix this project knows, so it's left out of the release notes
Suggestion : feat(Get-Thing): adds -Force
```

It reads the message as the release notes will, with the project's own prefixes. Outcome is `Listed`, with the Heading it goes under, `Breaking`, `LeftOut` or `Skipped` on purpose, or `NoPrefix` or `UnknownPrefix`, perhaps by mistake, with a Suggestion. Pass the whole message, body included, to catch `BREAKING CHANGE:` and `skip-changelog: true`.

From 1.6, `-AsJson` gives the same as JSON, and `-Range` checks every commit on a branch at once, which is the check to run before a pull request:

```powershell
Test-MFCommitMessage -Range main..HEAD -AsJson
```

It also knows what has been released. Assistants often fix their own work in a second commit and call it `fix:`. If the function it fixes has never been in a release, nobody reading the notes had the bug, and the Suggestion says to make it part of the `feat:` instead.

---

## 4. Before saying it's done: Invoke-MFPreFlight

```powershell
Invoke-MFPreFlight -Snapshot
```

It runs what a pull request and a release will, each check in a new process, so nothing an assistant loaded into its session affects the result:

| Check | What it does |
| --- | --- |
| Snapshot | With `-Snapshot`: the commit and the uncommitted files it copied, so the result is tied to one state of the project |
| ModuleForge | The ModuleForge you have, against the version CI builds with |
| Templates | Whether the workflows, scripts, Project Rules and Project facts are up to date, and any `.example` files left from an earlier ModuleForge |
| Commits | Whether each commit subject will be in the release notes |
| Tests | The project's own Pester script, with coverage. Failed where the project's settings say a failing test or missed target fails the check |
| Lint | PSScriptAnalyzer, with the pipeline's settings. The Detail gives each finding's file, line and rule |
| ProjectRules | The project's own rules, with the file and line of each rule set's findings |
| Exceptions | The exceptions this work makes to the checks: new suppressions, newly skipped tests, loosened settings |
| Audit | Files the build leaves out, files with no test, private functions nothing calls, commands nothing provides, and code repeated across functions |
| Build | A local build |
| BuildTest | Build Test, against that build |
| NextRelease | The Release choice the changes need, or that no release is needed |
| ReleaseNotes | The next release's notes, as they'll appear |

Each result has a Status of Passed, Failed, Findings, Warning or Skipped, a Duration, a Summary, and a Detail, such as the tests that failed or the commits to look at. While it runs, a progress bar shows the check it's on, and how far through it is.

### Why `-Snapshot` suits an assistant

A full run takes minutes, and an assistant that waits idle for it, or worse, keeps editing underneath it, wastes the run. With `-Snapshot`, preflight checks a copy made when it starts: a git worktree at the current commit, with the uncommitted work copied in. The assistant can carry on, and the first result says exactly what was checked. If more changes turn out to be needed, stop the run and start another, rather than wait for a result that's already out of date. From 1.7, `-TestScope Affected -Since LastPass` then tests only what's changed since the last run that passed.

### Exceptions: did the check pass, or did it move?

An assistant asked to make a failing check pass has two ways to do it: fix the code, or loosen the check. A suppression, a skipped test or a lowered coverage target all turn red to green. The **Exceptions** check lists every one the branch adds, with its `Justification`, and the pull request's Project Rules comment carries the same list. It's never a failure, as each can be the right call. It makes sure a person sees it.

### Audit: what came along with pasted code

Code brought in from elsewhere often calls a helper that stayed behind. It looks fine, lints clean, and fails the first time that line runs. **Audit** lists every command the module calls that nothing provides, along with files the build would silently leave out. See [Checking Your Work with Preflight](./tutorials/preflight.md).

### Reading the results as JSON

An assistant working in a terminal can read the results as JSON, rather than a table:

```powershell
Invoke-MFPreFlight -AsJson
```

It's one array, with every result, and versions and durations as text, so it reads the same on any PowerShell. With `-FailOnError`, the JSON comes first, then the error. Or only what needs attention:

```powershell
Invoke-MFPreFlight -AsJson | ConvertFrom-Json | Where-Object Status -in 'Failed','Warning','Findings'
```

### A git pre-push hook

`-FailOnError` makes `Invoke-MFPreFlight` stop with an error, after reporting every check, when any check Failed. That makes it a pre-push hook, which checks every push, by a person or an assistant. Save this as `.git/hooks/pre-push`, and on Linux and macOS make it executable with `chmod +x`:

```sh
#!/bin/sh
pwsh -NoProfile -Command "Import-Module ModuleForge; Invoke-MFPreFlight -Skip ReleaseNotes -FailOnError | Format-Table Step, Status, Summary"
```

A failed check stops the push. Findings and Warnings don't, as they're advice. Git doesn't commit hooks, so each person adds it to their own copy. It takes a while, as it runs the tests and a build, so skip checks you don't want on every push with `-Skip`.

---

## 5. Your module's docs, for AI tools

If your module has a docs site from `Write-MFModuleDocs`, `-LlmsTxt` also writes two files beside the pages, following [llmstxt.org](https://llmstxt.org):

- **`llms.txt`**: the module's name and description, every function with its synopsis, and the other pages, as links.
- **`llms-full.txt`**: every function page in one file, so an AI tool can read the module's commands in one go.

```powershell
Write-MFModuleDocs -ModuleName MyModule -LlmsTxt
```

It's off by default. On a docs site, they're published with the rest, at `/llms.txt` and `/llms-full.txt`.

---

## 6. What stays with people

- **Releases.** Build and Release is run when a person decides a version is ready. `Invoke-MFPreFlight` and `Get-MFProject` say which Release choice to make, and `CONVENTIONS.md` tells assistants not to run it.
- **The release label.** With the optional [Release Handover](./tutorials/release-handover.md), a `release` label or a 🚀 on a pull request starts a release when it merges. That's a decision to release, so it's a person's to make. An assistant shouldn't add either, or open a pull request with the label on it. The handover only counts someone with write access, and only after the last commit.
- **Reviewing pull requests**, including the commit subjects, which become the release notes, and the Exceptions list.
- **The settings that decide what passes.** An assistant shouldn't lower a coverage target or drop a rule set from `ProjectRulesMustPass` to get a check through. On a pull request it wouldn't work anyway: the checks read those settings from the branch being merged into.
- **The rules themselves.** If a rule in `CONVENTIONS.md` seems wrong for a task, it tells assistants to ask rather than work around it.

---

## Does reading all this cost more?

Less, over time. `AGENTS.md` is under 100 tokens, and the Project facts and Rules, which are what an assistant needs first, are under 2,000. All of `CONVENTIONS.md` is about 8,000. Without them, an assistant works the project out by reading its files, and by trying things that fail: a function in the wrong folder, a test that needs an installed module, a commit prefix the release notes drop, a manifest made by hand. Each costs a failed run, its output, the fix and another run. Avoiding one of those usually pays for the reading, and `Get-MFProject` gets a new session going without exploring again.
