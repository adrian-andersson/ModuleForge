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
| Where the project stands | `Get-MFProject`, in about a second, or `Get-MFProject -AsJson` |
| The right way to add things | `New-MFFunction`, and the commands in the Project facts |
| Commit messages the release notes will list | `Test-MFCommitMessage`, before each commit |
| Proof the change works | `Invoke-MFPreFlight`, which runs what the pipelines will |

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
- the commit prefixes, including your own `changeLogTypes`
- the ModuleForge version CI builds with
- the command for each step

Facts written by hand go stale. These don't: when a setting changes, such as a workflow turned on or a prefix added, `Get-MFProjectTemplate` shows the block as Outdated, `Invoke-MFPreFlight` warns about it, and `Update-MFProjectTemplate` rewrites the block, and only the block. So change the settings, with `Update-MFProject`, rather than the block.

### Make it yours

A few lines in `CONVENTIONS.md` are for you to set:

- **Whether lint and Project Rules findings are advisory or binding.** Advisory by default.
- **The test coverage to aim for.** 75% by default.
- **Whether the project is Windows-only.** Code is expected to run on Windows, Linux and macOS otherwise.

Add your own rules too. They're read by people and assistants alike.

### Other tools' instruction files

Some tools read a file of their own, such as `CLAUDE.md` or `.github/copilot-instructions.md`. Rather than copying the conventions into each, have it say "Read and follow CONVENTIONS.md", so there's one place to change.

---

## 2. Start each session: Get-MFProject

```powershell
Get-MFProject
```

It shows where the project stands, without running anything slow: the settings, with defaults filled in, the latest and last stable versions, the Release choice the changes since the last stable release need, and whether the workflows and scripts are up to date. Its output is objects, so an assistant can read any part of it:

```powershell
(Get-MFProject).NextReleaseDetail.Features   # the commits that call for a new minor series
```

An assistant working in a terminal reads JSON more reliably than a table, which cuts long values off. `Get-MFProject -AsJson` gives every field, including the version tags it read:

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

---

## 4. Before saying it's done: Invoke-MFPreFlight

```powershell
Invoke-MFPreFlight
```

It runs what a pull request and a release will, each check in a new process, so nothing an assistant loaded into its session affects the result:

| Check | What it does |
| --- | --- |
| ModuleForge | The ModuleForge you have, against the version CI builds with |
| Templates | Whether the workflows, scripts, Project Rules and Project facts are up to date, and any `.example` files left from an earlier ModuleForge |
| Commits | Whether each commit subject will be in the release notes |
| Tests | The project's own Pester script, with coverage |
| Lint | PSScriptAnalyzer, with the pipeline's settings. The Detail gives each finding's file, line and rule |
| ProjectRules | The project's own rules, with the file and line of each rule set's findings |
| Build | A local build |
| BuildTest | Build Test, against that build |
| NextRelease | The Release choice the changes need |
| ReleaseNotes | The next release's notes, as they'll appear |

Each result has a Status of Passed, Failed, Findings, Warning or Skipped, a Duration, a Summary, and a Detail, such as the tests that failed or the commits to look at. While it runs, a progress bar shows the check it's on, and how far through it is.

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

- **Releases.** Build and Release is run by hand, when a person decides a version is ready. `Invoke-MFPreFlight` and `Get-MFProject` say which Release choice to make, and `CONVENTIONS.md` tells assistants not to run it.
- **Reviewing pull requests**, including the commit subjects, which become the release notes.
- **The rules themselves.** If a rule in `CONVENTIONS.md` seems wrong for a task, it tells assistants to ask rather than work around it.

---

## Does reading all this cost more?

Less, over time. `AGENTS.md` is under 100 tokens, and the Project facts and Rules, which are what an assistant needs first, are about 1,600. All of `CONVENTIONS.md` is about 6,800. Without them, an assistant works the project out by reading its files, and by trying things that fail: a function in the wrong folder, a test that needs an installed module, a commit prefix the release notes drop, a manifest made by hand. Each costs a failed run, its output, the fix and another run. Avoiding one of those usually pays for the reading, and `Get-MFProject` gets a new session going without exploring again.
