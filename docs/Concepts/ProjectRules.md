---
layout: default
title: Project Rules
parent: Concepts
nav_order: 8
---

# Project Rules

The default PSScriptAnalyzer lint checks your code follows common PowerShell practice. **Project Rules** are scoped rule sets that run beside it, checking what a general-purpose linter doesn't, such as secrets in the code, errors that never reach their `catch`, or tests that can't fail. ModuleForge ships 17 that are ready to use, and you're encouraged to [add your own](#writing-your-own-rules) where these don't meet your team's or organization's requirements.

It is optional, additive and advisory:

- **Optional.** Nothing runs until you add rules and enable the workflow.
- **Additive.** It runs only the rules you give it, never the default ones again, and posts its own pull request comment beside the default lint comment.
- **Advisory.** Findings are reported, not a reason to fail a pull request, unless you name a rule set in your project's `ProjectRulesMustPass` setting, such as `Update-MFProject -ProjectRulesMustPass SecretsScan`.

---

## Quick start: `Add-MFProjectRules`

```powershell
Add-MFProjectRules
```

This adds ModuleForge's ready-made rule sets, all but CLM, to a `PSScriptAnalyzer` folder in your project root, and enables the Project Rules workflow (GitHub) or pipeline (Azure DevOps) for each platform your project uses, as `Add-MFProjectWorkflow -Name ProjectRules` does. In a project from before ModuleForge 1.5, it renames `projectRules.yml.example`, keeping any changes you made to it. On Azure DevOps you still need to create a pipeline for the file, and add it to your branch policy, as with the others.

Starting a new project? `New-MFProject -ProjectRules` does the same as part of creating it. Pass `-Scaffold` too, and the Project Rules workflow is enabled in the CI scaffold it adds, so one command sets up everything:

```powershell
New-MFProject -ModuleName 'MyModule' -Description 'My module' -Scaffold GitHub,AzureDevOps -ProjectRules
```

ModuleForge ships 17 rule sets, covering security, correctness, compatibility, tests and help. [Project Rule Sets](./ProjectRuleSets.md) says what each one checks, and what to do about its findings. Pick some with `-RuleSet`:

```powershell
Add-MFProjectRules -RuleSet SecretsScan,Pitfalls,PesterIntegrity
```

[CLM](./ProjectRuleSets.md#clm) is only added when you name it, with `Add-MFProjectRules -RuleSet CLM`, as it's for a module that has to run in Constrained Language Mode.

Run it again to add rule sets from a newer ModuleForge: existing files are kept unless you pass `-Force`.

`Remove-MFProjectRules -RuleSet Verbosity` takes a rule set out, and it stays out. The project's settings record it, so running `Add-MFProjectRules` again leaves it out, and says so. To have it back, name it: `Add-MFProjectRules -RuleSet Verbosity`. `Get-MFProject` lists what's been taken out, as `RemovedProjectRules`.

To keep a finding on purpose, suppress it on the function it's in, with the rule's name, and say why:

```powershell
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFNestedFunction', '', Justification = 'Why')]
```

Each check has its own rule, so you can suppress one and keep the rest. The finding's rule name is the one to use, such as `Measure-MFCrossPlatformEnvironmentVariable`.

---

## How it decides what to run

The files in `PSScriptAnalyzer/` decide everything. Each one is a **rule set**, with its own line in the report:

| File | Is |
| --- | --- |
| `PSScriptAnalyzer/*.psd1` | A [settings file](https://learn.microsoft.com/powershell/utility-modules/psscriptanalyzer/using-scriptanalyzer) naming the rules to run, in `IncludeRules` or `Rules` |
| `PSScriptAnalyzer/rules/<Name>/` | A custom rule module |

With no files, Project Rules does nothing and posts no comment. With ready-made rule sets, the comment on a pull request looks like this:

![Project Rules pull request comment with a line for each rule set, its type, status and number of findings](./img/projectRulesComment.png)

Below the table, each rule set with findings gets its own short tables: the most common findings, and the files with the most.

It scans `source/public`, `functions`, `private`, `classes`, `enums` and `validationClasses`. That is wider than the default lint, as a class anywhere in a module can matter as much as a function. Rule sets in `PSScriptAnalyzer/testRules` check your `*.Tests.ps1` files instead, as PesterIntegrity does.

So it never repeats the default lint:

- A settings file only runs the rules it names. Naming a default rule is the one way to run it here.
- `IncludeDefaultRules`, `CustomRulePath` and `RecurseCustomRulePath` are ignored in settings files. Custom rules belong in the `rules` folder.
- A `PSScriptAnalyzerSettings.psd1` beside a source file isn't picked up.

A rule set that reports nothing is only shown as clean when it can be shown to have run. A misspelled rule name, or a missing `Enable = $true`, also produces zero findings, and the report says so rather than calling it clean.

---

## Writing your own rules

A custom rule is a PowerShell module of `Measure-*` functions that take an AST and return diagnostic records. The `HelpExamples` rule is a short, complete example to copy:

```powershell
# PSScriptAnalyzer/rules/MyRules/MyRules.psm1
function Measure-MyRule
{
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [System.Management.Automation.Language.ScriptBlockAst]$ScriptBlockAst
    )
    process{
        # Inspect $ScriptBlockAst, and for each problem output a DiagnosticRecord:
        # [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
        #     Message = '...'; Extent = $someAst.Extent; RuleName = 'Measure-MyRule'; Severity = 'Warning'
        # }
    }
}
Export-ModuleMember -Function Measure-*
```

See [Creating custom rules](https://learn.microsoft.com/powershell/utility-modules/psscriptanalyzer/create-custom-rule) in the PSScriptAnalyzer docs for the details.

> **Custom rules are code, and they run in CI.** The workflow runs them in a job with read-only access and no write token, and posts the comment from a separate job that never runs your code. Even so, treat `PSScriptAnalyzer/` like workflow files: consider adding it to `CODEOWNERS`, so changes to it need review.

---

## Run it locally

Project Rules is a script in your project, so you can run exactly what CI runs before you open a pull request:

```powershell
# Each finding, with its line number
./scripts/Invoke-MFProjectRules.ps1

# The same markdown report CI posts to a pull request
(./scripts/Invoke-MFProjectRules.ps1).Report
```

---

## Related

- [Project Rule Sets](./ProjectRuleSets.md)
- [`Add-MFProjectRules`](../functions/Add-MFProjectRules.md)
- [CI Security Model](./CISecurityModel.md)
- [PowerShell Style Recommendations](./PowerShellStyle.md)
