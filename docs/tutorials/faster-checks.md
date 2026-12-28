---
layout: default
title: Faster Checks for Larger Projects
parent: Tutorials
nav_order: 2.8
---
# Faster Checks for Larger Projects

As a module grows, so do its tests, and so does the wait for every check. ModuleForge 1.7 makes some checks quicker by itself, and adds a setting that runs your tests in parallel.

**In parallel, ModuleForge's own 3,999 tests take 113 seconds on an 8 core laptop, instead of 318.** No test is skipped to do it.

---

## Is it for you?

**Turn it on when your tests take minutes.** It's off by default, because a small project gains little and can end up slower: each extra PowerShell process takes a second or so to start.

It only applies to runs that **don't measure coverage**. A run that measures coverage always uses one process.

| Run | In parallel, with the setting on |
| --- | --- |
| `Invoke-MFPreFlight` | No, it measures coverage |
| `Invoke-MFPreFlight -SkipCodeCoverage` | Yes |
| `Invoke-MFPreFlight -TestScope Affected` or `Changed` | Yes |
| Pull request, the runner that measures coverage | No |
| Pull request, [additional runners](./pull-request-checks.md) | Yes |

So if your pull requests test on one runner, and it measures coverage, you'll see the gain on your own machine but not on the pull request.

---

## Turn it on

1. Update to ModuleForge 1.7, then bring your project's scripts and workflows up to date. See [Updating Your Workflows and Templates](./updating-scaffold.md).
2. Try it on one run first, without changing any setting:

   ```powershell
   ./scripts/Invoke-MFPester.ps1 -SkipCodeCoverage -Parallel
   ```

3. Run it several more times. A clash between two tests only shows up when they happen to run at the same moment, so one clean run doesn't prove much. If something fails, see [When tests clash](#when-tests-clash).
4. Turn it on for the project, and commit the change:

   ```powershell
   Update-MFProject -PesterParallel $true
   ```

`-Parallel:$false` puts a single run back to one process, which is useful when you're looking into a failure.

It starts one process for each processor, up to 12. More was slower for us, even on a machine with 24 threads. `-ThrottleLimit` sets a different number for one run.

---

## A quicker preflight while you work

`-SkipCodeCoverage`, also new in 1.7, runs every check and every test, but doesn't measure coverage:

```powershell
Invoke-MFPreFlight -SkipCodeCoverage
```

For ModuleForge itself, that takes the tests from about 5 minutes to about 2. Use it as often as you like while working, then run `Invoke-MFPreFlight` in full before the pull request, so you see the coverage too.

---

## When tests clash

Each process has its own environment variables, loaded modules, current folder and temporary folder, so `TestDrive` and most tests need no changes. **Anything kept outside the process is still shared.** Common examples:

- a file at a fixed path, in the project or your user profile
- PSResourceGet's list of repositories, which `Register-PSResourceRepository` changes
- your global `git` settings, or the Windows registry
- a network port, a database or a test account

The usual sign is a test that fails on some runs, passes on others, and always passes by itself.

**If a file can't run beside any other**, put this comment on a line of its own, such as at the top of the file. It then runs alone, after the rest:

```powershell
#pester:no-parallel
```

**If some files only clash with each other**, give them the same group, with any name you like. One process runs them one after another, while the rest carry on beside them, so nothing waits:

```powershell
#pester:no-parallel group=PSResourceGet
```

Prefer a group where you can. Each file that runs alone adds its whole time to the end of the run.

### One we hit ourselves

ModuleForge's own tests passed in parallel on one machine, then failed on 4 runs out of 10 on another. Each time it was a test that registers a PSResourceGet repository. PSResourceGet keeps that list in one file for each user, with nothing to stop two processes changing it at once. The eight test files that use the list are now one group, and it hasn't failed since.

If your tests register a repository, group them from the start.

---

## How it works

1. Your test files are listed, largest first. A group counts as one item.
2. Each process takes the next item that's free, runs it, and comes back for another, so none sits idle while there's work left.
3. The results are joined into one, so preflight and the pull request comment look the same as before.
4. If a process ends early, the files it hadn't finished count as **failed**. A test can't go missing quietly.

A run can't finish before its longest test file does. If more processors stop helping, splitting that file is the next thing to try.

**Why not Pester's own `Run.Parallel`?** It runs tests in threads, inside one process, where they share environment variables. PSScriptAnalyzer can't be used by two threads at once either. When we tried it, 45 to 60 of our tests failed, different ones each time. Separate processes don't have that problem.

---

## What we measured

ModuleForge's own tests, all of them, without coverage:

| Machine | Processes | Time |
| --- | --- | --- |
| Laptop, 8 cores | 1 | 318s |
| | 8 | 113s |
| Desktop, 12 cores and 24 threads | 6 | 86s |
| | 12 | 78 to 80s |
| | 24 | 83 to 87s |

And its pull request checks on GitHub's free runners:

| Check | Before | After |
| --- | --- | --- |
| Tests on Windows | 5m24s to 7m58s | 3m57s |
| Tests on macOS | 5m56s to 7m35s | 3m03s |
| Project Rules | 3m25s to 6m39s | 53s |

"Before" is a range over recent pull requests, and "after" is one run with all of 1.7's performance work in it, not only the parallel tests. Your times will depend on your tests: a few long files gain less than many short ones.

---

## What's quicker without a setting

- **Project Rules** load each rule set once, not again for every rule and file. ModuleForge's own took 38 seconds on a laptop, down from 181, with the same rules.
- **Release notes, and anything that reads your commits**, call `git` far less often. Reading ModuleForge's whole history went from 5.8 seconds to 0.3.

---

## Related

- [Checking Your Work with Preflight](./preflight.md)
- [Deciding What a Pull Request Must Pass](./pull-request-checks.md)
- [Writing Pester Tests](../Concepts/Pester.md)
