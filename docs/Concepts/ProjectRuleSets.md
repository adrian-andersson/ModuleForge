---
layout: default
title: Project Rule Sets
parent: Concepts
nav_order: 8.5
---

# Project Rule Sets

[Project Rules](./ProjectRules.md) are scoped rule sets that run beside the default PowerShell lint. ModuleForge ships 17 that are ready to use, and you're encouraged to [add your own](./ProjectRules.md#writing-your-own-rules) where these don't meet your requirements. This page says what each one checks, why, and what to do about a finding.

`Add-MFProjectRules` adds them all but [CLM](#clm), which is only added by name. To add only some, name them:

```powershell
Add-MFProjectRules -RuleSet Pitfalls,ErrorHygiene,PesterIntegrity
```

> Six rule sets came in ModuleForge 1.5: CLM, HelpExamples, ArrayAddition, NestedFunctions, CrossPlatform and SecretsScan. The other eleven, and two of HelpExamples' rules, are new in 1.6.0. To add them to a project that already has the first six, run `Add-MFProjectRules` again: it keeps the files you have, unless you pass `-Force`.

---

## At a glance

| Rule set | Checks | Kind | When to add it |
| --- | --- | --- | --- |
| [ArrayAddition](#arrayaddition) | `+=` on arrays, which copies the whole array each time | Performance | Any module. Additions outside a loop are only Information, so it stays quiet where the cost is small |
| [CLM](#clm) | Code that won't run under Constrained Language Mode | Compatibility | Only when both are true: the module must run on machines locked down with App Control for Business or AppLocker, and signing it isn't viable. A module signed with a certificate the policy trusts runs in Full Language mode, so it doesn't need this. Otherwise leave it out: its findings are about code that's fine everywhere else, and having it holds back three of Modernize's suggestions |
| [Compatibility](#compatibility) | Syntax, commands and types your `MinimumPsVersion` doesn't have | Compatibility | When `MinimumPsVersion` is below 7.0, and most of all for Windows PowerShell 5.1. Above 7.0 it has nothing to check, so it can be left out |
| [Complexity](#complexity) | Very long functions, and deep nesting | Readability | Any module that several people, or AI assistants, work on. Its findings are only Information, so drop it if long functions are a choice you've made, such as generated code |
| [Contract](#contract) | Functions that don't behave as a caller expects | Correctness | Any module. A finding is rarely deliberate, so there's little reason to drop it |
| [CrossPlatform](#crossplatform) | Code that only works on Windows, or only on Linux and macOS | Compatibility | When the module should run on more than one platform. Drop it for a module that's Windows-only by design, such as one built on Active Directory or the registry, where nearly every line would be reported |
| [DynamicCode](#dynamiccode) | Code built or loaded at runtime, which can't be reviewed where it's written | Security | Any module, and most of all one run with elevated rights or shared across an organization. A deliberate plugin loader is a reason to suppress one finding, not to drop the set |
| [ErrorHygiene](#errorhygiene) | Errors that are hidden, or never reach the `catch` meant for them | Correctness | Any module. Expect findings in older code, as quiet catches and `try` without `-ErrorAction Stop` are common habits |
| [HelpExamples](#helpexamples) | Missing or out-of-date help | Documentation | Every module. Help and examples save the next person to call a function, its author included, and the docs site is generated from them |
| [Modernize](#modernize) | Older ways of doing things your `MinimumPsVersion` has a better way for | Style | Most useful after raising `MinimumPsVersion`, such as from 5.1 to 7, as it finds the code that still works the old way. Mostly Information, so it's easy to keep or drop. With CLM in the project, it leaves out its PSCustomObject, ArrayList and NewObject findings, as their suggestions may not run under Constrained Language Mode |
| [NestedFunctions](#nestedfunctions) | Functions defined inside other functions | Structure | Any module, as ModuleForge builds one function per file. Drop it only if nesting helpers is a deliberate style |
| [PesterIntegrity](#pesterintegrity) | Tests that can't fail, or don't test what they say | Tests | Every project, and most of all one where AI assistants write tests. An older suite may have many Information findings to start with: the Warnings are the ones to fix first |
| [Pitfalls](#pitfalls) | Code that runs, but does something other than what it looks like | Correctness | Any module. Each finding is a likely bug, so there's little reason to drop it |
| [Placeholders](#placeholders) | Work left unfinished | Completeness | Any module, and most of all one with AI-assisted code, where a stub can look finished. If your team keeps `TODO` comments on purpose, expect Information findings for them |
| [SecretsScan](#secretsscan) | Tokens, keys and passwords written into the code | Security | Every module. Never drop it: name it in `ProjectRulesMustPass` instead, so a finding fails the check |
| [Suppressions](#suppressions) | Suppressions that don't say why | Review | Every module with other rule sets, as it keeps every exception to them, and to the default lint, explained |
| [Verbosity](#verbosity) | Long functions and loops that `-Verbose` shows nothing of | Diagnostics | Any module people troubleshoot with `-Verbose`. A warning, an error, information or progress counts as a message too, so a function that already says what it's doing isn't reported. Its findings are only Information |

The rule sets check your module's source, in `source/public`, `functions`, `private`, `classes`, `enums` and `validationClasses`. PesterIntegrity is the exception: it checks your `*.Tests.ps1` files.

### Severity

Each finding has a severity, which says how sure the rule is:

- **Error**: almost certainly wrong. Of ModuleForge's own rules, only SecretsScan uses it.
- **Warning**: probably wrong, or worth changing.
- **Information**: worth a look. It's often right as it is, and the finding says what to check.

Findings are advisory, unless you name the rule set in your project's `ProjectRulesMustPass` setting. Then its findings fail the check, whatever their severity:

```powershell
Update-MFProject -ProjectRulesMustPass SecretsScan
```

### Keeping a finding on purpose

Every rule can be suppressed on its own, by its full name, on the function it's in. Say why in the `Justification`: the [Suppressions](#suppressions) rule set reports any suppression that doesn't.

```powershell
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFPitfallOutputLeak', '', Justification = 'The index is the output')]
```

The rule names below are the names to use. Rules from PSScriptAnalyzer itself, in CLM and Compatibility, are suppressed by their own names, such as `PSUseCompatibleCommands`.

---

## ArrayAddition

Arrays are a fixed size, so `$results += $item` makes a new array and copies every item into it. In a loop, that work grows with the square of the item count. PowerShell 7.5 made `+=` faster, but it still copies, and Windows PowerShell 5.1 has no such improvement.

| Rule | Flags | Severity |
| --- | --- | --- |
| `Measure-MFArrayAddition` | `+=` on a variable the same function or script sets up as an array, such as `$results = @()`, `[string[]]$names` or an `[array]` parameter | Warning in a loop: `foreach`, `for`, `while`, `do`, `ForEach-Object` or `.ForEach()`. Information anywhere else |

`+=` on a number or a string is fine, and isn't reported. An addition outside a loop copies once, so it costs little, but it's still shown, so the habit is visible before it ends up in a loop.

**Instead:**

```powershell
# A generic list, added to in place
$results = [System.Collections.Generic.List[string]]::new()
foreach($item in $items){ $results.Add($item) }

# Or the loop's output, collected directly
$results = foreach($item in $items){ $item }
```

---

## CLM

[Constrained Language Mode](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_language_modes) is what PowerShell runs in on machines locked down with App Control for Business or AppLocker. It blocks most .NET types, `Add-Type`, and other things a module may rely on.

| Adds | Runs |
| --- | --- |
| `PSScriptAnalyzer/clm.psd1` | PSScriptAnalyzer's `PSUseConstrainedLanguageMode` rule, which needs PSScriptAnalyzer 1.25.0 or newer |

Code the policy trusts, such as a module signed with a certificate it allows, runs in Full Language mode instead. So CLM is a check for modules that must run on such machines **and** can't be signed, such as scripts and modules handed around a team with no signing certificate, or run where the policy can't be changed to trust one. If signing is viable, sign the module and leave this out. If yours never runs on such machines, leave it out too. A clean result is a prompt, not proof: a static check can't see everything, so test the module under CLM too if it matters.

This rule set reads the source, and has `IgnoreSignatures` on, so it checks everything as unsigned code. [Sign Release](../tutorials/signing-releases.md#on-locked-down-machines) runs the same rule with it off, before and after signing, and says in the signed release's notes whether signing is enough: `CLMCheck: Pass` or `Fail`. You don't need this rule set for that.

When the project has CLM, the [Modernize](#modernize) rules that would recommend something CLM blocks are left out.

---

## Compatibility

Your project's `MinimumPsVersion` says the oldest PowerShell the module runs on. This checks the code only uses what that version has.

| Adds | Runs |
| --- | --- |
| `PSScriptAnalyzer/compatibility.psd1` | PSScriptAnalyzer's `PSUseCompatibleSyntax`, `PSUseCompatibleCommands` and `PSUseCompatibleTypes` |

- **`PSUseCompatibleSyntax`**: syntax older versions can't read, such as `??`, `?.` and ternaries on Windows PowerShell 5.1.
- **`PSUseCompatibleCommands`**: commands and parameters older versions don't have.
- **`PSUseCompatibleTypes`**: .NET types and members older versions don't have.

You don't set the target versions: Project Rules fills them in from `MinimumPsVersion`. To check against others, give the rule its own `TargetVersions` or `TargetProfiles` in `compatibility.psd1`, and those are used instead.

PSScriptAnalyzer knows of no changes after PowerShell 7.0. For a `MinimumPsVersion` above 7.0, there's nothing to check, and the report says so rather than showing it as checked.

---

## Complexity

A function that does many things, or code nested many levels deep, is hard to read, test and change. Neither is wrong by itself, so these are Information.

| Rule | Flags | Severity |
| --- | --- | --- |
| `Measure-MFComplexityLength` | A function or class method with more than 150 lines of logic. Help, comments, the param block, blank lines and lines holding only braces don't count | Information |
| `Measure-MFComplexityNesting` | Code nested more than 4 deep in `if`, loops, `switch` and `try` | Information |

**Instead:** check whether a long function does more than one job, and give each its own function, in `source/private` if it's a helper. For deep nesting, return or `continue` early, so the main path isn't indented, or move the inner part into a function of its own.

```powershell
# Rather than wrapping the whole loop body in an if
foreach($file in $files)
{
    if(!$file.Exists){ continue }
    ...
}
```

---

## Contract

What a caller expects from a PowerShell function: common parameters such as `-Verbose` and `-ErrorAction`, and pipeline input handled one item at a time.

| Rule | Flags | Severity |
| --- | --- | --- |
| `Measure-MFContractCmdletBinding` | A function without `[CmdletBinding()]`, so `-Verbose`, `-ErrorAction` and the other common parameters do nothing | Warning |
| `Measure-MFContractPipelineProcess` | A function that takes pipeline input but has no `process` block, so it only sees the last item piped to it | Warning |

**Instead:**

```powershell
function Get-Thing
{
    [CmdletBinding()]
    param(
        [Parameter(ValueFromPipeline)]
        [string]$Name
    )
    process{
        # Runs once for each item piped in
    }
}
```

---

## CrossPlatform

PowerShell 7 runs on Windows, Linux and macOS, but code written on one often assumes it. The scaffolded workflows run on Linux, so code that only works there passes CI and then fails for Windows users, and the reverse catches people developing on Windows. Each finding says what to use instead.

| Rule | Flags | Use instead |
| --- | --- | --- |
| `Measure-MFCrossPlatformPath` | `\` in a path, such as `"$root\source"` or `'C:\Temp'`, and Linux and macOS folders, such as `'/tmp'` | `Join-Path`, or `/`, which works everywhere. `[IO.Path]::GetTempPath()` and `$HOME` |
| `Measure-MFCrossPlatformPathSeparator` | Splitting or setting `$env:PATH` or `$env:PSModulePath` with `;` or `:` | `[IO.Path]::PathSeparator` |
| `Measure-MFCrossPlatformEnvironmentVariable` | `$env:USERPROFILE`, `$env:TEMP`, `$env:COMPUTERNAME` and others only Windows sets, and `$env:HOME`, `$env:USER` and others only Linux and macOS set | `$HOME`, `[IO.Path]::GetTempPath()`, `[Environment]::MachineName`, `[Environment]::UserName` |
| `Measure-MFCrossPlatformCommand` | Windows-only commands and modules, such as `Get-CimInstance`, `Get-Service` and `ActiveDirectory`, and aliases such as `ls` and `cat`, which run the native command on Linux and macOS, not the cmdlet | The cmdlet's full name, or a cross-platform alternative |
| `Measure-MFCrossPlatformRegistry` | Registry paths, such as `HKLM:\`, and the registry classes. Only Windows has a registry | An `$IsWindows` check, or a settings file, which works everywhere |
| `Measure-MFCrossPlatformExe` | `.exe` in a command or file name, Windows-only tools such as `cmd` and `robocopy`, and Linux and macOS tools such as `grep`, `sed` and `chmod` | The name without `.exe`, or the PowerShell command, such as `Select-String` for `grep` |
| `Measure-MFCrossPlatformFileNameCase` | A path whose case doesn't match your project's files, such as `'Resource'` for `source/resource`. Windows and macOS don't mind, Linux does | The case the file or folder has |

Findings are Warnings. Code inside a platform check, such as `if($IsWindows){ ... }`, or after a check that stops the function, such as `if(!$IsWindows){ throw 'Windows only' }`, is likely deliberate, so it's Information: if the check keeps it to the platforms it works on, nothing needs changing. Regular expressions aren't read as paths, and replacing `\` with `/` isn't flagged, as that's what cross-platform code should do.

---

## DynamicCode

Code built from text, or loaded from a path worked out at runtime, can't be reviewed where it's written, and whoever controls that text or path controls what runs. These rules find the places that happens, so each one is either changed or explained.

| Rule | Flags | Severity |
| --- | --- | --- |
| `Measure-MFDynamicCodeScriptBlock` | A script block made from text, with `[scriptblock]::Create()` or `NewScriptBlock()` | Warning |
| `Measure-MFDynamicCodePath` | `&` or `.` on a script whose path is built at runtime | Warning |
| `Measure-MFDynamicCodeAddType` | `Add-Type -TypeDefinition` or `-MemberDefinition` given code that isn't literal text in the file | Warning |
| `Measure-MFDynamicCodeClixml` | `Import-Clixml` or `[PSSerializer]::Deserialize()`, which rebuild objects from a file or text, and can be made to run code | Warning |
| `Measure-MFDynamicCodeBinaryFormatter` | `BinaryFormatter`, which .NET calls unsafe, and which throws from .NET 9 | Warning |

**Instead:**

- **ScriptBlock:** take a `[scriptblock]` parameter in place of text, or call a function. If the text is the module's own, say so in a suppression.
- **Path:** call a function from the module. If running the file is the point, as with a plugin folder or the project's own script, that's a fair reason: suppress it, and say so, and who controls the folder.
- **AddType:** keep the C# as literal text in the file, a here-string included, or ship it compiled in the module's `bin` folder.
- **Clixml:** CLIXML records types as well as values, so whoever can write the file decides what comes back. For data from elsewhere, use `ConvertFrom-Json` or `Import-PowerShellDataFile`. If the file is the module's or the project's own, say so in a suppression.
- **BinaryFormatter:** use `ConvertTo-Json` and `ConvertFrom-Json`.

```powershell
# Flagged: the text could come from anywhere
$check = [scriptblock]::Create($filterText)

# Instead: the caller passes the script block itself
param([scriptblock]$Filter)
```

---

## ErrorHygiene

An error that's caught and dropped, or one that never reaches the `catch` written for it, turns a clear failure into a wrong result somewhere later.

| Rule | Flags | Severity |
| --- | --- | --- |
| `Measure-MFErrorHygieneQuietCatch` | A `catch` that only writes verbose, debug or information messages, or does nothing, so the error goes unseen | Warning |
| `Measure-MFErrorHygieneTryWithoutStop` | A `try` whose commands' errors never reach its `catch`, because they aren't terminating | Warning |
| `Measure-MFErrorHygieneSilentNoReason` | `-ErrorAction SilentlyContinue` or `Ignore` on a command that changes something, with no comment saying why | Information |

Most cmdlet errors aren't terminating, so a `try` around them never sees them, and the `catch` never runs. Add `-ErrorAction Stop` to the commands inside it. Then check the `catch` does what's meant, now that it runs, and change any test that expected the error to be skipped past.

```powershell
try{
    $content = Get-Content -Path $path -ErrorAction Stop
}catch{
    # Rethrow, or say what failed: Write-Error or Write-Warning, not only Write-Verbose
    throw "Couldn't read $path. $_"
}
```

For a quiet catch, rethrow, write an error or a warning, or say in a comment why the error doesn't matter. For `SilentlyContinue`, the comment is all it needs: `# A missing folder is fine, it's made below`.

---

## HelpExamples

Your docs, `Get-Help`, and the AI assistants that read your code all go by your comment-based help. Help that's missing, or that names parameters the function no longer has, misleads all three.

| Rule | Flags | Checks | Severity |
| --- | --- | --- | --- |
| `Measure-MFHelpExample` | A public function with no `.EXAMPLE` | `source/functions` or `source/public` | Warning |
| `Measure-MFHelpExampleParameter` | An example that uses a parameter its function doesn't have | Everything under `source` | Warning |
| `Measure-MFHelpParameterUnknown` | A `.PARAMETER` entry for a parameter the function doesn't have. New in 1.6.0 | Everything under `source` | Warning |
| `Measure-MFHelpParameterMissing` | A public function's parameter with no help. New in 1.6.0 | `source/functions` or `source/public` | Warning |

An example's parameters can be aliases, shortened names, or the common parameters. Help for a parameter can be a `.PARAMETER` entry, or a comment just above it in the `param` block, which PowerShell reads the same way. Parameters marked `DontShow`, and functions with a `dynamicparam` block, are left alone.

---

## Modernize

Ways of doing things that made sense on older PowerShell, where your `MinimumPsVersion` has a shorter, faster or clearer one.

| Rule | Flags | Use instead | Severity |
| --- | --- | --- | --- |
| `Measure-MFModernizeVersionCheck` | A check of `$PSVersionTable` or the edition whose answer `MinimumPsVersion` already decides, so one branch never runs | Remove the check, and the branch that can't run | Warning |
| `Measure-MFModernizePSCustomObject` | `New-Object PSObject` | `[PSCustomObject]@{ ... }` | Information |
| `Measure-MFModernizeArrayList` | `System.Collections.ArrayList`, whose `.Add()` writes to the output | `[System.Collections.Generic.List[T]]::new()` | Information |
| `Measure-MFModernizeNewObject` | `New-Object` for a .NET type | `[Type]::new()`, which calls its constructor directly | Information |
| `Measure-MFModernizeJoinPath` | `Join-Path` inside `Join-Path` | One `Join-Path` with every part, from PowerShell 6.0 | Information |
| `Measure-MFModernizeUseBasicParsing` | `Invoke-WebRequest -UseBasicParsing` | Leave it out: it does nothing from PowerShell 6.0 | Information |
| `Measure-MFModernizePlatformCheck` | `[Environment]::OSVersion.Platform` | `$IsWindows`, `$IsLinux` and `$IsMacOS` | Information |

Each rule only reports what your `MinimumPsVersion` supports, so a module that still runs on Windows PowerShell 5.1 isn't told to use what 5.1 doesn't have. When the project has the [CLM](#clm) rule set, PSCustomObject, ArrayList and NewObject are left out, as their recommendations may not run under Constrained Language Mode.

---

## NestedFunctions

A function defined inside another can't be tested on its own, can't be reused, and is easy to miss, as it has no file named after it. It's also defined again every time the outer function runs.

| Rule | Flags | Severity |
| --- | --- | --- |
| `Measure-MFNestedFunction` | A function defined inside another function or a class method, named as `Class::Method` for a method | Warning |

**Instead:** move it to its own file, such as `source/private/<area>/<name>.ps1` with its own `.Tests.ps1`, and ModuleForge builds it into the module as usual.

Functions inside a script block, such as one passed to `Start-Job` or `Invoke-Command`, aren't reported, as that code runs somewhere the module's functions can't be seen.

---

## PesterIntegrity

A test that can't fail is worse than none: it reports a pass, and coverage counts the code as tested. These rules check your `*.Tests.ps1` files for tests that can't fail, or that test something other than your code.

| Adds | Checks |
| --- | --- |
| `PSScriptAnalyzer/testRules/PesterIntegrity/PesterIntegrity.psm1` | `*.Tests.ps1` files under `source` and in `tests` |

Rule sets in `testRules` check tests rather than source. That's the only difference: you can add your own there too.

| Rule | Flags | Severity |
| --- | --- | --- |
| `Measure-MFPesterNoAssertion` | A test that never asserts, with no `Should` | Warning |
| `Measure-MFPesterEmptyTest` | A test with an empty body | Warning |
| `Measure-MFPesterTautology` | A `Should` that checks a constant, such as `$true \| Should -BeTrue` | Warning |
| `Measure-MFPesterThrowAnyError` | `Should -Throw` with no expected message, error ID or exception type, so any error passes, a typo included | Warning |
| `Measure-MFPesterMockedSubject` | A `Should` that checks the output of a command the test mocked, so it tests the mock | Warning |
| `Measure-MFPesterSkipNoReason` | A test skipped with no condition and no reason | Information |
| `Measure-MFPesterInvokeNoCount` | `Should -Invoke` with no `-Times` or `-Exactly`, which passes for any number of calls above none | Information |
| `Measure-MFPesterInvokeQuery` | `Should -Invoke` on a command that only reads, such as `Get-Date` or `Get-ChildItem`. Check what the function did with it instead | Information |
| `Measure-MFPesterSleep` | `Start-Sleep` in a test, which slows every run and can still be too short | Information |
| `Measure-MFPesterDeclaration` | A test that checks a function's parameter declarations, which PowerShell enforces already | Information |
| `Measure-MFPesterExistenceTest` | A test whose only check is that a command exists | Information |
| `Measure-MFPesterNotThrowOnly` | A test whose only check is `Should -Not -Throw` | Information |
| `Measure-MFPesterDuplicate` | Two tests in one block with the same name or the same body | Information |

The Information rules find tests that pass but say little: they check the declaration, that something exists, or that it ran without an error, rather than what a caller relies on. The conventions `Add-MFConventions` writes, from 1.6.0, say more about what deserves a test.

```powershell
# Flagged: passes on any error, a typo in the function's name included
{ Get-Thing -Name '' } | Should -Throw

# Instead: the error a caller would see
{ Get-Thing -Name '' } | Should -Throw -ExpectedMessage '*Name*empty*'
```

---

## Pitfalls

Code that runs without an error, and looks right, but does something else. These are the PowerShell behaviours that surprise people who know other languages, and catch people who know PowerShell when they're in a hurry.

| Rule | Flags | Severity |
| --- | --- | --- |
| `Measure-MFPitfallOutputLeak` | A collection method whose return value becomes the function's output, such as `ArrayList.Add()`, `HashSet.Add()`, `List.Remove()` and `StringBuilder.Append()` | Warning |
| `Measure-MFPitfallPipelineBreak` | `break` or `continue` in a `ForEach-Object` or `Where-Object` script block, which stops the whole loop or script around it, not the item | Warning |
| `Measure-MFPitfallPipelineReturn` | `return` with a value in a `ForEach-Object` script block, which outputs the value and goes on to the next item, rather than returning from the function | Information |
| `Measure-MFPitfallWildcardBracket` | Square brackets in a `-like` or `-match` pattern that look meant as text, such as `-like '*[#12]*'`, which they read as a set of characters | Warning |
| `Measure-MFPitfallCountOnOutput` | `.Count` on a command's output not wrapped in `@()`. One result is the object, not a list of one, so `.Count` can count the wrong thing, such as a hashtable's keys, and under `Set-StrictMode` one result or none fails | Warning |

**Instead:**

```powershell
# OutputLeak: assign the return value, or cast it away
[void]$seen.Add($name)

# PipelineBreak and PipelineReturn: use a foreach loop
foreach($item in $items){ if($item.Done){ break } }
# Or, to take only the first item
$items | Select-Object -First 1

# WildcardBracket: escape the brackets, or use .Contains()
$text -like "*$([WildcardPattern]::Escape('[#12]'))*"
$text.Contains('[#12]')

# CountOnOutput: @() always makes a list
$count = @(Get-ChildItem -Path $folder).Count
```

---

## Placeholders

Work that was started and left unfinished: a stub, a `TODO`, or help still holding the template text. Each is easy to miss in a review, and easy for an AI assistant to fill in by making something up.

| Rule | Flags | Severity |
| --- | --- | --- |
| `Measure-MFPlaceholderNotImplemented` | A `throw` that says the work isn't done, such as `'Not implemented'` or a `NotImplementedException` | Warning |
| `Measure-MFPlaceholderComment` | A `TODO`, `FIXME` or `HACK` comment, in capitals | Information |
| `Measure-MFPlaceholderBody` | A function that does nothing yet: an empty body, or only verbose or debug messages | Warning |
| `Measure-MFPlaceholderHelp` | Help that still holds `New-MFFunction`'s template text | Warning |

**Instead:** write it from what the project says it should do, or take it out until it's ready. If nothing says what it should do, find out rather than make it up: made-up behaviour, such as a placeholder return value or a reworded error, leaves it just as unfinished, and harder to find.

---

## SecretsScan

A secret written into your code is in every copy of the repository and every package built from it, and stays in the git history after you remove it. SecretsScan checks your strings, comments and bare arguments for them.

| Rule | Flags | Severity |
| --- | --- | --- |
| `Measure-MFSecretsScanToken` | Tokens and API keys with a recognisable shape: GitHub, AWS, Azure AD and Azure DevOps, NuGet and PowerShell Gallery, npm, PyPI, Slack, Google and Stripe, and JSON web tokens | Error |
| `Measure-MFSecretsScanPrivateKey` | A private key block, such as `-----BEGIN RSA PRIVATE KEY-----` followed by the key. A header on its own, such as in documentation, isn't reported | Error |
| `Measure-MFSecretsScanConnectionString` | Azure `AccountKey=`, `SharedAccessKey=` and SAS signatures in a connection string, `Password=`, and, from 1.7, a password in a web address, such as `https://user:password@host` | Error, and Warning for `Password=` and a web address |
| `Measure-MFSecretsScanPassword` | A literal value given to something named like a secret: a variable, parameter default or hashtable key ending in `Password`, `Secret`, `Token`, `ApiKey` or similar, and `ConvertTo-SecureString -AsPlainText` given a literal | Warning |

Placeholders, such as `'<token>'`, `'xxxx'` and `'your-password'`, aren't reported.

**Findings never show the secret.** They're posted in pull request comments, so each one names the kind of secret and its length, and nothing more. Before 1.7, it gave the first four characters too.

**If it finds a real secret, removing it isn't enough.** It's in the git history and in any package already built. Revoke or rotate it first, then read it at runtime from a secret store or an environment variable, or pass it in as a `[SecureString]` or `[PSCredential]`.

It's the rule set most worth naming in `ProjectRulesMustPass`, so a finding fails the check. A project made with 1.7 or newer starts that way once it has Project Rules. In an older one that hasn't chosen, from 1.7 the check shows as a warning when SecretsScan finds something, rather than a plain pass.

### What SecretsScan covers, and what it doesn't

**SecretsScan is for finding problems in your module's PowerShell code. It isn't a replacement for a scan of the whole repository.** It's an added check for code, which reads PowerShell the way PowerShell does, so it can tell a literal given to `-Password` from a variable.

| It reads | It doesn't read |
| --- | --- |
| The `.ps1` files in `source/`'s code folders: `functions` or `public`, `private`, `classes`, `enums` and `validationClasses` | `source/resource/` and `source/bin/`, which are copied into the module, and published, as they are |
| Those files as they are now | Data files, such as `.json`, `.psd1`, `.xml` and `.env` |
| | Your tests, `scripts/`, workflows and pipelines |
| | The git history, other branches, issues and pull requests |

So a clean SecretsScan says your module's code holds no secret it recognises. It doesn't say the repository holds none. Use a second scanner for the whole repository, alongside it:

- **On GitHub**, secret scanning and push protection. See [Locking Down Your GitHub Repository](../tutorials/github/github-securing-your-repository.md#7-turn-on-secret-scanning).
- **On Azure DevOps**, GitHub Advanced Security for Azure DevOps. See [Locking Down Your Azure DevOps Project](../tutorials/azureDevOps/azureDevOps-securing-your-repository.md#8-turn-on-secret-scanning-if-you-have-it).
- **Anywhere**, an open source scanner such as [gitleaks](https://github.com/gitleaks/gitleaks) or [TruffleHog](https://github.com/trufflesecurity/trufflehog), in a workflow of your own or as a pre-commit hook.

From 1.6.0, the Project Rules report on a pull request, and `Invoke-MFPreFlight`'s Project Rules step, say this wherever SecretsScan ran, clean or not:

> _⚠️ Warning: SecretsScan only covers the module's PowerShell code. Use a second secret scanner for the whole repository._

Never put a token, key, password or connection string in a resource file. Read it at runtime, from an environment variable or a secret store.

---

## Suppressions

A suppression is a decision that the rule is wrong here. Without a reason, nobody reviewing it, later or now, can tell whether it was right, or a way to make a finding go away.

| Rule | Flags | Severity |
| --- | --- | --- |
| `Measure-MFSuppressionJustification` | A `SuppressMessageAttribute` with no `Justification`, an empty one, or one that gives no reason, such as `'TODO'` or `'n/a'`. A comment beside it isn't read | Warning |

It checks suppressions of any rule: the default lint's, PSScriptAnalyzer's, and every rule on this page.

**Instead:** first check whether the code can follow the rule. If it can, change the code and take the suppression out. If the exception is right, say why the rule doesn't fit here:

```powershell
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive menu: colour output is the point')]
```

---

## Verbosity

`-Verbose` is how someone finds out what a function did, and why. A long function that writes no messages leaves them reading the source instead.

| Rule | Flags | Severity |
| --- | --- | --- |
| `Measure-MFVerbosityFunction` | A function or class method with more than 10 statements that writes no message, so `-Verbose` shows nothing. `Write-Verbose`, `Write-Information`, `Write-Warning`, `Write-Error` and `Write-Progress` all count. `Write-Debug` doesn't, as it only shows with `-Debug`, and nor does `Write-Host` | Information |
| `Measure-MFVerbosityLoop` | A loop with more than 15 statements that writes no message, in a function that writes them elsewhere | Information |

**Instead:** add a `Write-Verbose` where the function makes a decision or starts a step, saying what it found or chose, such as `Write-Verbose "Found $($files.Count) files in $folder"`. Not one for every line: one for each thing someone debugging would want to know.

---

## Related

- [Project Rules](./ProjectRules.md): how Project Rules runs, its report, and writing your own rules
- [`Add-MFProjectRules`](../functions/Add-MFProjectRules.md)
- [PowerShell Style Recommendations](./PowerShellStyle.md)
- [Pester](./Pester.md)
