---
layout: default
title: Commit Prefixes
nav_order: 7
---

# Commit Prefixes

Commit messages in ModuleForge follow a prefix convention that does two things: it builds your release notes, through `Get-MFGitChangeLog`, and it guides the Release choice you make in Build and Release. Prefixes never choose the version themselves.

A well-prefixed commit history produces accurate, zero-effort release notes on every tag - no manual changelog writing required.

> **Quick reference in your terminal:** run `Get-MFGitPrefixHelp` for the prefixes, an example of each, and the common gotchas. `Get-MFGitPrefixHelp -Section Gotchas` shows just the gotchas.
>
> **Check a message before you commit:** `Test-MFCommitMessage 'feat(Get-Thing): adds -Force'` says whether the release notes will list it, and under which heading, or why not, with a fix.
>
> **Check a branch before you push:** `Test-MFCommitMessage -Range main..HEAD` checks every commit on it. See [Checking before you push](./Concepts/CommitStrategy_And_PRProcess.md#checking-before-you-push).

---

## Prefix Reference

| Prefix | Changelog Section | Default Changelog | Type of change |
| --- | --- | --- | --- |
| `feat:` | New Features | Yes | Feature |
| `fix:` | Bug Fixes | Yes | Fix |
| `perf:` | Performance Improvements | Yes | Fix |
| `refactor:` | Code Rewrite/Refactor | Yes | Fix |
| `docs:` | Documentation Changes | Yes | Non-module |
| `chore:` | Chores | No | Non-module |
| `ci:` | CI and Pipeline Changes | No | Non-module |
| `test:` | Testing | No | Non-module |

`chore`, `ci` and `test` are known, but left out of the release notes by default, to keep them about what changed in the module. Each project can change that: list any of them, leave out any of the others, or add prefixes of its own. See [Choosing the prefixes for your project](#choosing-the-prefixes-for-your-project) below.

The **Type of change** column matches the pull request template, and the pull request's Commit Summary counts your commits by it. Any other prefix, such as `feature:` or `bugfix:`, is dropped from the changelog without a warning. `Get-MFGitPrefixHelp` shows this table, as your project has it, and the other gotchas, from the command line.

---

## Commit Format

```
<prefix>(<scope>)!: <what the change does, as it will read in the release notes>
```

The scope and `!` are optional, so many commits are just `<prefix>: <description>`.

Only the first line, the subject, appears in the release notes, so write it for someone reading them: **describe the result, in the present tense**, as the module now behaves. With the function as its scope, the subject reads as a sentence about it:

```
fix(Build-MFProject): fails when a source file can't be read, naming the file
```

rather than what you did to the code, such as `fix: handle IOException in file loop`.

**120 characters or fewer reads best**, as one line in the release notes. It's a suggestion, not a limit: `Invoke-MFPreFlight`'s Commits check notes a longer subject, but never fails it. The body is yours for the detail, and the notes can [link to each change](./tutorials/releases.md#after-the-run), so readers can find it.

**A subject is shown as you typed it.** From ModuleForge 1.6.0, the release notes write a subject's `<` and `>` so they show, and keep an `@name` from notifying anyone. Before, GitHub read `<string>` in `returns List<string>` as a tag, and dropped it. Text in a `` `code span` `` is left exactly as it is, so that's still the clearest way to write a type, a command or a parameter. The pull request's Commit Summary previews each line the same way.

> Older ModuleForge guidance asked for the imperative mood, "If applied, this commit will…", in under 72 characters, the git convention. It suits a commit log, but release notes read better when each line says what's different.

---

## Examples

### `feat:` - New function or capability

```
feat: Get-MFDependencyTree maps which functions call which
feat(Write-MFModuleDocs): -IncludeChangeLog adds the changelog to the docs site
```

Appears under **New Features** in the changelog. It's a Feature, so the first one since the last stable release is the time for **New Prerelease Series: minor**.

---

### `fix:` - Bug fix

```
fix(Get-MFNextSemver): a patch increment from a prerelease gives the next patch, not the same version
fix(Get-MFGitChangeLog): returns an empty changelog for a repository with no commits, rather than failing
```

Appears under **Bug Fixes** in the changelog. A Fix: it goes in the next prerelease.

**Is it a `fix`, or part of a `feat`?** A fix is for something a release has had. If the function was only added on this branch, or since the last release, nobody reading the notes ever had the bug, and a Bug Fixes line would describe repairing something they never saw. Commit it as part of the `feat` that adds the function. `Test-MFCommitMessage` suggests `feat` when a `fix` has a function as its scope that didn't exist at the last version tag.

---

### `docs:` - Documentation only

```
docs: the tutorials install with PSResourceGet
docs(Pester): the testing guide shows the BeforeAll pattern
```

Appears under **Documentation Changes** in the changelog. Documentation changes don't need a release on their own.

---

### `refactor:` - Code change with no behaviour change

```
refactor(Get-MFNextSemver): reads versions with a private function it shares with Get-MFGitLatestVersion
refactor: dependency resolution is simpler, with the same results
```

Appears under **Code Rewrite/Refactor** in the changelog. A Fix, as far as the Release choice goes: it goes in the next prerelease.

---

### `perf:` - Performance improvement

```
perf(Get-MFDependencyTree): caches its results, so large source folders map faster
perf(Get-MFGitLatestVersion): calls git once, not once per tag
```

Appears under **Performance Improvements** in the changelog. A Fix, as far as the Release choice goes: it goes in the next prerelease.

---

### `chore:` - Pipeline, tooling, or housekeeping

```
chore: tidy the .gitignore
chore: pin PSScriptAnalyzer 1.25.0 in BuildDependencies.psd1
```

Excluded from the default changelog. Doesn't need a release on its own.

---

### `ci:` - Workflows and pipelines

```
ci: the workflows run on ubuntu-24.04
ci: Pester runs stop after 30 minutes, so a hung test fails rather than holding a runner
```

Excluded from the default changelog, listed under **CI and Pipeline Changes** if your project turns it on. Doesn't need a release on its own.

---

### `test:` - Adding or updating tests only

```
test(New-MFProject): covers an empty parameter set
test: class-dependent functions' tests load the classes first
```

Excluded from the default changelog. Doesn't need a release on its own.

---

## Scopes

Put the part of your module a change is about in brackets after the prefix, usually the function's name:

```
feat(Get-LaunchSiteReport): the report says when it was made
fix(Get-LaunchSiteReport): counts only the search paths that aren't empty
docs: a tutorial for private feeds
```

The release notes group changes by scope, under each section:

```markdown
## New Features
- Get-LaunchSiteReport
  - the report says when it was made

## Bug Fixes
- Get-LaunchSiteReport
  - counts only the search paths that aren't empty

## Documentation Changes
- a tutorial for private feeds
```

Changes without a scope are listed first, as they are. Scopes are optional, so use them where grouping helps a reader.

---

## Breaking changes

Mark a change that breaks something released as stable with `!` after the prefix, or its scope:

```
feat(Get-LaunchCredential)!: reports the API key's length as ApiKeyCharacters, not ApiKeyLength
```

Or add a `BREAKING CHANGE:` line to the commit's body:

```
refactor(Get-Thing): -Path is now -LiteralPath, so wildcards are read as text

BREAKING CHANGE: -Path is now -LiteralPath
```

Either way, the change is listed under **Breaking Changes**, at the top of the release notes, whatever its prefix, and not again under its own section. A change only to something released in the current prerelease series isn't breaking, as prereleases make no compatibility promise.

Marking a change as breaking doesn't choose the version. Start a **New Prerelease Series: major** yourself, as below.

---

## Leaving a commit out

Add `skip-changelog: true` as a line in the body to leave a commit out of the release notes, whatever its prefix:

```
feat: the launch site report has a type name, for formatting later

Only groundwork, so it isn't worth a line in the release notes.

skip-changelog: true
```

It's also worth adding to a fix for something an earlier prerelease of the current series added. A stable release's notes list its whole series, so the fix would appear under **Bug Fixes** although no stable release ever had the bug.

---

## Squash merges

Squash merges keep their prefix. Azure DevOps starts a squash commit with `Merged PR 12:`, and GitHub ends one with ` (#12)`. The changelog reads past both, and keeps the pull request number for its links. With a squash, the pull request's title is the commit's subject, so give the title a prefix too.

---

## How Prefixes Connect to the Build Pipeline

Each prefix is a type of change, as in the pull request template, and the highest-impact type since the last stable release decides the Release choice in Build and Release:

- The first `feat:` commit since the last stable release → **New Prerelease Series: minor**
- The first breaking change since the last stable release → **New Prerelease Series: major** (mark it with `!`, or a `BREAKING CHANGE:` line in the body, so it heads the release notes)
- Anything else, including `fix:`, `refactor:` and `perf:` commits, or a series that's already started → **Next Prerelease**
- `docs:`, `chore:`, `ci:` and `test:` commits don't change the module, so they don't need a release on their own

When the prerelease is tested, **Promote to Stable**. See [Making the Most of Releases](./tutorials/releases.md) for the full rhythm.

You don't have to work this out by hand. The **Commit Summary** on each pull request counts the commits by type and names the Release choice, and `(Get-MFProject).NextRelease` says the same from the command line, or that no release is needed. With the optional [Release Handover](./tutorials/release-handover.md), a label on the pull request runs that choice when it merges.

See [Commit Strategy and PR Process](./Concepts/CommitStrategy_And_PRProcess.md) for how this fits into the full PR workflow.

---

## Choosing the prefixes for your project

`Update-MFProject -ChangeLogTypes` changes which prefixes your release notes list. It's kept in `moduleForgeConfig.xml`, so Build and Release, and the changelog in your docs, both follow it, with no change to your workflows:

```powershell
Update-MFProject -ChangeLogTypes @{
    ci       = $true             # list ci: commits, under CI and Pipeline Changes
    docs     = $false            # leave docs: commits out
    security = 'Security Fixes'  # add a prefix of your own, with its heading
}
```

Only the changes are kept, not the whole list, so the defaults you haven't changed stay as they are, including any added in later versions of ModuleForge:

- `$true` lists a known prefix under its usual heading
- `$false` leaves a prefix out
- text lists a prefix under that heading, renaming a known one, such as `fix = 'Fixes'`, or adding your own

Each call replaces the project's earlier changes, and `Update-MFProject -ChangeLogTypes @{}` goes back to the defaults. A change that can't be used, such as `$true` for a prefix ModuleForge doesn't know, is refused, as it would have no heading. Run `Get-MFGitPrefixHelp` to see the result.

For a one-off changelog, `Get-MFGitChangeLog -ChangeLogTypes` takes the full list of prefixes and headings, and lists exactly those, in place of the defaults and the project's changes:

```powershell
Get-MFGitChangeLog -FromLastTag -ChangeLogTypes @{ feat = 'New Features'; fix = 'Bug Fixes'; test = 'Testing' }
```
