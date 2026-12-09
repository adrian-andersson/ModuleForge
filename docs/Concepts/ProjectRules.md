---
layout: default
title: Project Rules
parent: Concepts
nav_order: 8
---

# Project Rules

The default PSScriptAnalyzer lint checks your code follows common PowerShell practice. **Project Rules** checks it follows *your* standards: rules your team or organization cares about that a general-purpose linter doesn't, such as code that must run under Constrained Language Mode, or every public function having a help example.

It is optional, additive and advisory:

- **Optional.** Nothing runs until you add rules and enable the workflow.
- **Additive.** It runs only the rules you give it, never the default ones again, and posts its own pull request comment beside the default lint comment.
- **Advisory.** Findings are reported, never a reason to fail a pull request.

---

## Quick start: `Add-MFProjectRules`

```powershell
Add-MFProjectRules
```

This adds six ready-made rule sets to a `PSScriptAnalyzer` folder in your project root, and enables the Project Rules workflow (GitHub) or pipeline (Azure DevOps) for each platform your project uses, as `Add-MFProjectWorkflow -Name ProjectRules` does. In a project from before ModuleForge 1.5, it renames `projectRules.yml.example`, keeping any changes you made to it. On Azure DevOps you still need to create a pipeline for the file, and add it to your branch policy, as with the others.

Starting a new project? `New-MFProject -ProjectRules` does the same as part of creating it. Pass `-Scaffold` too, and the Project Rules workflow is enabled in the CI scaffold it adds, so one command sets up everything:

```powershell
New-MFProject -ModuleName 'MyModule' -Description 'My module' -Scaffold GitHub,AzureDevOps -ProjectRules
```

Pick rule sets with `-RuleSet`:

```powershell
Add-MFProjectRules -RuleSet CLM
```

| Rule set | Adds | Checks |
| --- | --- | --- |
| `CLM` | `PSScriptAnalyzer/clm.psd1` | Compatibility with [Constrained Language Mode](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_language_modes), with PSScriptAnalyzer's `PSUseConstrainedLanguageMode` rule. Needs PSScriptAnalyzer 1.25.0 or newer |
| `HelpExamples` | `PSScriptAnalyzer/rules/HelpExamples/HelpExamples.psm1` | Every public function, in `source/functions` or `source/public`, has at least one `.EXAMPLE` in its comment-based help. Your docs are generated from that help, and an example is the first thing most people look for. It also checks each example, in any function under `source`, only uses parameters its function has, allowing aliases, shortened names and common parameters, so an example isn't left behind when a parameter is renamed |
| `ArrayAddition` | `PSScriptAnalyzer/rules/ArrayAddition/ArrayAddition.psm1` | Adding to an array with `+=`, which copies the whole array every time, and recommends a generic list instead. See [ArrayAddition](#arrayaddition) |
| `NestedFunctions` | `PSScriptAnalyzer/rules/NestedFunctions/NestedFunctions.psm1` | A function defined inside another function or a class method, which can't be tested or reused on its own. See [NestedFunctions](#nestedfunctions) |
| `CrossPlatform` | `PSScriptAnalyzer/rules/CrossPlatform/CrossPlatform.psm1` | Code that only works on some platforms: Windows-only paths, environment variables, commands and tools, and their Linux and macOS equivalents. See [CrossPlatform](#crossplatform) |
| `SecretsScan` | `PSScriptAnalyzer/rules/SecretsScan/SecretsScan.psm1` | Tokens, API keys, private keys and passwords written into your code. See [SecretsScan](#secretsscan) |

To add the newer rule sets to a project that already has the others:

```powershell
Add-MFProjectRules -RuleSet CrossPlatform,SecretsScan
```

Existing files are kept unless you pass `-Force`. A CLM finding is a prompt, not proof: a clean static check doesn't guarantee your module works under CLM, so test it there too if it matters.

To keep a finding on purpose, suppress it on the function it's in, with the rule's name:

```powershell
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFNestedFunction', '', Justification = 'Why')]
```

`CrossPlatform`, `SecretsScan` and `HelpExamples` have a rule for each check, so you can suppress one check and keep the rest. The finding's rule name is the one to use, such as `Measure-MFCrossPlatformEnvironmentVariable`. `HelpExamples` has `Measure-MFHelpExample`, for a function with no example, and `Measure-MFHelpExampleParameter`, for an example that uses a parameter its function doesn't have.

### ArrayAddition

Arrays are a fixed size, so `$results += $item` makes a new array and copies every item into it. In a loop, that work grows with the square of the item count. PowerShell 7.5 made `+=` faster, but it still copies, and Windows PowerShell 5.1 has no such improvement. The rule recommends either of these instead:

```powershell
# A generic list, added to in place
$results = [System.Collections.Generic.List[string]]::new()
foreach($item in $items){ $results.Add($item) }

# Or the loop's output, collected directly
$results = foreach($item in $items){ $item }
```

It flags `+=` only on a variable the same function or script sets up as an array, such as `$results = @()`, `[string[]]$names = ...` or an `[array]` parameter. `+=` on a number or a string is fine, and isn't reported. Its findings are:

| Where | Severity |
| --- | --- |
| In a loop: `foreach`, `for`, `while`, `do`, a `ForEach-Object` block or `.ForEach()` | Warning |
| Anywhere else | Information |

An addition outside a loop copies once, so it costs little. It's still reported, as Information, so the habit is visible before it ends up in a loop.

### NestedFunctions

A function defined inside another can't be tested on its own, can't be reused, and is easy to miss, as it has no file named after it. It's also defined again every time the outer function runs. Move it to its own file, such as `source/private/<area>/<name>.ps1` with its own `.Tests.ps1`, and ModuleForge builds it into the module as usual.

Functions inside a script block, such as one passed to `Start-Job` or `Invoke-Command`, aren't reported, as that code runs somewhere the module's functions can't be seen. Functions inside a class method are reported, named as `Class::Method`.

### CrossPlatform

PowerShell 7 runs on Windows, Linux and macOS, but code written on one often assumes it. The scaffolded workflows run on Linux, so code that only works there passes CI and then fails for Windows users, and the reverse catches people developing on Windows. Each finding says what to use instead.

| Rule | Flags | Use instead |
| --- | --- | --- |
| `Measure-MFCrossPlatformPath` | `\` in a path, such as `"$root\source"` or `'C:\Temp'`, and Linux and macOS folders, such as `'/tmp'` | `Join-Path`, or `/`, which works everywhere. `[IO.Path]::GetTempPath()` and `$HOME` |
| `Measure-MFCrossPlatformPathSeparator` | Splitting or setting `$env:PATH` or `$env:PSModulePath` with `;` or `:` | `[IO.Path]::PathSeparator` |
| `Measure-MFCrossPlatformEnvironmentVariable` | `$env:USERPROFILE`, `$env:TEMP`, `$env:COMPUTERNAME` and others only Windows sets, and `$env:HOME`, `$env:USER` and others only Linux and macOS set | `$HOME`, `[IO.Path]::GetTempPath()`, `[Environment]::MachineName`, `[Environment]::UserName` |
| `Measure-MFCrossPlatformCommand` | Windows-only commands and modules, such as `Get-CimInstance`, `Get-Service` and `ActiveDirectory`, and aliases such as `ls` and `cat`, which run the native command on Linux and macOS, not the cmdlet | The cmdlet's full name, or a cross-platform alternative |
| `Measure-MFCrossPlatformRegistry` | Registry paths, such as `HKLM:\`, and the registry classes | An `$IsWindows` check |
| `Measure-MFCrossPlatformExe` | `.exe` in a command or file name, Windows-only tools such as `cmd` and `robocopy`, and Linux and macOS tools such as `grep`, `sed` and `chmod` | The name without `.exe`, or the PowerShell command, such as `Select-String` for `grep` |
| `Measure-MFCrossPlatformFileNameCase` | A path whose case doesn't match your project's files, such as `'Resource'` for `source/resource`. Windows and macOS don't mind, Linux does | The case the file or folder has |

Code inside a platform check, such as `if($IsWindows){ ... }`, or after a check that stops the function, such as `if(!$IsWindows){ throw 'Windows only' }`, might be deliberate, so it's reported as Information. Everything else is a Warning. Regular expressions aren't read as paths, and replacing `\` with `/` isn't flagged, as that's what cross-platform code should do.

### SecretsScan

A secret written into your code is in every copy of the repository and every package built from it, and stays in the git history after you remove it. SecretsScan checks your strings, comments and bare arguments for them:

| Rule | Flags | Severity |
| --- | --- | --- |
| `Measure-MFSecretsScanToken` | Tokens and API keys with a recognisable shape: GitHub, AWS, Azure AD and Azure DevOps, NuGet and PowerShell Gallery, npm, PyPI, Slack, Google and Stripe, and JSON web tokens | Error |
| `Measure-MFSecretsScanPrivateKey` | A private key block, such as `-----BEGIN RSA PRIVATE KEY-----` followed by the key. A header on its own, such as in documentation, isn't reported | Error |
| `Measure-MFSecretsScanConnectionString` | Azure `AccountKey=`, `SharedAccessKey=` and SAS signatures in a connection string, and `Password=` | Error, and Warning for `Password=` |
| `Measure-MFSecretsScanPassword` | A literal value given to something named like a secret: a variable, parameter default or hashtable key ending in `Password`, `Secret`, `Token`, `ApiKey` or similar, and `ConvertTo-SecureString -AsPlainText` given a literal | Warning |

Placeholders, such as `'<token>'`, `'xxxx'` and `'your-password'`, aren't reported.

**Findings never show the secret.** They're posted in pull request comments, so each one names the kind of secret, its first four characters and its length, and nothing more.

**If it finds a real secret, removing it isn't enough.** It's in the git history and in any package already built. Revoke or rotate it first, then read it at runtime from a secret store or an environment variable, or pass it in as a `[SecureString]` or `[PSCredential]`.

SecretsScan checks your module's source, as all Project Rules do, so it doesn't see your tests, scripts or workflow files. It's a check on the code you ship, not a replacement for your platform's own secret scanning, such as GitHub secret scanning and push protection.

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

It scans `source/public`, `functions`, `private`, `classes`, `enums` and `validationClasses`. That is wider than the default lint, as a class anywhere in a module can matter as much as a function.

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

- [`Add-MFProjectRules`](../functions/Add-MFProjectRules.md)
- [CI Security Model](./CISecurityModel.md)
- [PowerShell Style Recommendations](./PowerShellStyle.md)
