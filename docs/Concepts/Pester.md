---
layout: default
title: Writing Pester Tests
parent: Concepts
nav_order: 4
---
# Writing Pester Tests

[Pester](https://pester.dev) is the standard testing framework for PowerShell. ModuleForge is built around Pester 6, and by default expects tests to live alongside their functions in the source folder - each `FunctionName.ps1` has a corresponding `FunctionName.Tests.ps1` in the same directory. This convention keeps tests close to the code they cover and makes the dependency between them explicit. If you'd rather keep them in a root `tests` folder, `Update-MFProject -PreferredTestFileLocation TestsFolder` makes `New-MFFunction` put new tests there.

## Role in the CI/CD Pipeline

Pester tests are a hard-fail gate in the CI pipeline - a failed test fails the pull request's check, and on GitHub, Build and Release won't release code whose tests failed. The pull request comment leads with each failed test, its file and its error, then any test files that couldn't run, and lists skipped tests below them.

Code coverage is reported in the same comment, under a badge about coverage alone. Whether a miss fails the check is your project's choice, set with `Update-MFProject`, and no longer a line to delete from the workflow:

| Setting | Decides | New projects |
| --- | --- | --- |
| `-CoverageTarget` | The total coverage to aim for, as a percent | 75 |
| `-CoverageMustPass` | Whether coverage below the target fails the check | On |
| `-FileCoverageTarget` | The coverage to aim for in each file | 75 |
| `-FileCoverageMustPass` | Whether a file below its target fails the check | On |
| `-NoFilesWithZeroCoverage` | Whether a file no test reaches fails the check, whatever the file target | Off |

A project made before ModuleForge 1.6 has none of these settings, and keeps the old behaviour: coverage is advisory, and a miss is a warning. Turn a setting on when you're ready for it. See [Deciding What a Pull Request Must Pass](../tutorials/pull-request-checks.md) for these, the runners the tests use, and the same choice for lint and Project Rules.

The total can hide a file nobody tested: ten well-covered files carry one at 0%. The per-file target is there for that, and `-NoFilesWithZeroCoverage` is the gentlest way to start, as it only asks that every file has some test.

> **Scope of coverage:** ModuleForge runs tests and measures code coverage against both your exported functions (`source/public`, or `source/functions` in older projects) and your private functions (`source/private`). Classes, enums, and validation classes are deliberately excluded - Pester's coverage instrumentation for PowerShell classes is unreliable, so their tests run but aren't measured - as are the binary and template folders (`bin`, `lib`, `resource`), which hold no PowerShell logic. This scope covers the code paths that matter while keeping the automation simple.
>
> Because private functions are in scope, you can practise test-driven development at the private function level and have the pipeline pick it up automatically - write `PrivateHelper.Tests.ps1` alongside `PrivateHelper.ps1` in `source/private` and it is discovered, run, and measured for coverage exactly like an exported function. Tests against exported functions still behave more like integration tests (they exercise the whole call chain), but you are no longer limited to that style.
>
> If you prefer a separate home for tests - integration tests, for example - a root-level `tests` folder (matched case-insensitively) is auto-detected and added to test discovery. Tests stored in this location are run in addition to co-located tests, so mixing both methods will not break testing functionality. Coverage is measured on the code in `source`, wherever its tests are.
>
> **Constrained Language Mode:** Pester's coverage instrumentation cannot run under CLM. Pass `-SkipCodeCoverage` to `Invoke-MFPester.ps1` to run tests without coverage on locked-down systems.

The typical flow looks like this:

1. Commit changes and open a PR
2. Pester tests run automatically - hard fail if any test fails
3. Code coverage is reported in the PR, and fails the check if your settings say so
4. Merge, then run Build and Release. It checks Pester passed on what it's releasing before it builds, on GitHub, and from 1.7 on Azure DevOps too
5. It builds the module with a new prerelease version, and runs your build tests against the package
6. It publishes to your package feed, to test it
7. Promote to a stable release when ready

## Running tests locally

| To | Run |
| --- | --- |
| Run one test file | `Invoke-Pester ./source/public/Get-Thing.Tests.ps1` |
| Run every test, with coverage, as the pipeline does | `./scripts/Invoke-MFPester.ps1` |
| Run every test at once in several processes, without coverage | `./scripts/Invoke-MFPester.ps1 -SkipCodeCoverage -Parallel`. See [Faster Checks for Larger Projects](../tutorials/faster-checks.md) |
| Run the tests for what you've changed, and for everything that uses it, while you work | `Invoke-MFPreFlight -TestScope Affected -Skip Build,BuildTest` |
| Check everything the pipelines will, before a pull request | `Invoke-MFPreFlight -Snapshot` |

`Invoke-MFPreFlight` runs the tests in a new PowerShell process, so a module or variable left in your session can't change the result. With `-Snapshot` it checks a copy of the project, so you can keep working while it runs. See [Checking Your Work with Preflight](../tutorials/preflight.md).

## What deserves a test

Coverage counts lines that ran. It doesn't know whether a test would notice if the code were wrong. Aim tests at **what a caller relies on**, so a test fails when something a caller would notice changes:

| Worth a test | Not worth one |
| --- | --- |
| What the function returns, writes or changes | That a parameter is mandatory, or has a `ValidateSet`. That restates the declaration |
| Edge cases: `$null`, one item, many | That the command exists |
| Its error paths: what it throws, and when | What a mock returns. That tests the mock |
| A fixed bug, with a test that fails without the fix | PowerShell itself |

Two tools help keep tests honest:

- The **PesterIntegrity** [rule set](./ProjectRuleSets.md) finds tests that can't fail, such as an `It` with no assertion.
- `Invoke-MFPreFlight`'s **Audit** step notes a test many times longer than the code it tests. That's a hint to read the test, and never a failure: many cases can be exactly right.

Don't add tests only to raise the number. A file at 60% whose tests cover what callers rely on is in better shape than one at 100% whose tests check nothing.

## The Problem with Testing Module Source

Testing a compiled `.psm1` is one option, but it creates scoping problems - `InModuleScope` produces complicated code coverage results, and it is harder to isolate whether a failure is in a dependency or the function under test.

The better approach is to test directly against the source `.ps1` files, but this introduces its own dependency problem. If `function1.ps1` calls `privateFunction2.ps1`, that private function needs to be loaded before the test can run. With a small module this is manageable, but as dependencies grow - many small functions composing into a larger one - loading everything by hand in each test's `BeforeAll` becomes unmanageable.

## Finding what a function depends on

ModuleForge includes [`Get-MFDependencyTree`](../functions/Get-MFDependencyTree.md) to map function dependencies. Run it from your project root to see exactly what each function depends on:

```powershell
Get-MFDependencyTree
```

Example output:

```text
.\source\functions\build\Build-MFProject.ps1
     >--DEPENDS-ON--> .\source\functions\insights\Get-MFDependencyTree.ps1
     >--DEPENDS-ON--> .\source\functions\build\Get-MFFolderItemDetails.ps1
         >--DEPENDS-ON--> .\source\functions\build\Get-MFFolderItems.ps1
     >--DEPENDS-ON--> .\source\functions\build\Get-MFFolderItems.ps1
.\source\functions\build\Get-MFFolderItemDetails.ps1
     >--DEPENDS-ON--> .\source\functions\build\Get-MFFolderItems.ps1
```

Use the output to fill in the dependencies in each test's `BeforeAll`, with only what it needs.

## BeforeAll Pattern

`New-MFFunction` makes every new function's test with this `BeforeAll`, so for your own functions you only add the dependencies:

```powershell
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory, wherever the test is
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'
    #Functions that read source/resource use this in place of the built module's folder
    $mockPsScriptRoot = $sourcePath

    #The function under test, and anything it needs, by file name anywhere under source/, loaded in this order.
    #Put the files it depends on before it. Throws if a name is missing or found more than once
    $functionName = 'Get-Thing'
    $dependencies = & (Join-Path -Path $projectRoot -ChildPath 'scripts' -AdditionalChildPath 'Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ThingType.ps1'
        'Get-ThingHelper.ps1'
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }
}
```

It does three things:

- **Finds the project root** by walking up to `moduleForgeConfig.xml`, so the test runs the same from any working directory, and from a root `tests` folder as well as beside the function.
- **Finds each file by name, anywhere under `source/`**, with `scripts/Get-MFTestDependency.ps1`, which the scaffolds add to your project. A dependency can move between folders, or from `functions` to `public`, without breaking the test. It throws, rather than warns, when a name is missing, found more than once, or listed twice, so a test can never quietly load the wrong file.
- **Loads them in the order listed**, with the function under test last.

Order matters: list dependencies so that types (enums, classes, validation classes) load before the functions that reference them - PowerShell needs those types defined at parse time. `New-MFFunction -Type Classes`, `Enums` or `ValidationClasses` makes a test for a type in the same way.

## Check Clean Environment

It is good practice to add a `Describe 'Check Clean Environment'` block as the first test in every test file, as `New-MFFunction` does. This verifies that the function under test was loaded from the source file directly rather than from an installed or imported version of the module - a subtle but important distinction that can cause tests to pass against stale code if the module happens to be imported in the same session.

```powershell
Describe 'Check Clean Environment' {
    It 'Should have loaded the function from its file, not from an installed module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}
```

If `(Get-Command $functionName).Source` returns a value, the function is being resolved from an imported module rather than the dot-sourced file, which means the test is not running against the code you think it is.

## Further Reading

- [Classes, Enums and Validators - Scoping Concerns](./Classes_Enums_And_Validators.md) - why load order in your `BeforeAll` matters, and how PowerShell scopes special types
- [Pester documentation](https://pester.dev/docs/quick-start) - the official Pester quick start
