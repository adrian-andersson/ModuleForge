---
layout: default
title: Finding Repeated and Similar Code
parent: Tutorials
nav_order: 2.7
---
# Finding Repeated and Similar Code

The same code in two functions gets fixed in one of them. It's an easy thing to add without noticing, and easier still for an AI assistant, which writes a new helper more readily than it looks for the one that's there.

ModuleForge 1.7 has five ways to find it, for five different moments:

| | Finds | When to use it |
| --- | --- | --- |
| **`Find-MFSimilarFunction -Text`** | A function that **may already do the job**, from a description of it | Before you write one |
| **`Find-MFSimilarFunction -Name`** | A function that **does the same job**, even when it's written differently | On each new function, before you commit it |
| **The audit's Similar check** | Code that was **copied**, even with its variable names changed | It runs by itself, in `Invoke-MFPreFlight` |
| **`Find-MFSimilarFunction -All`** | Every **pair of functions** that share code, even with edits spread through it | When you're tidying a module |
| **`Find-MFRepeatedCode -Name`** | Each **block in one function** that's repeated, there or anywhere else | When you're tidying a function |

None of them ever fails a check. They point at code for a person to read.

---

## Before you write a function

```powershell
Find-MFSimilarFunction -Text 'turn a title into a safe file name'
```

```text
Function             Source  CalledBy Summary
--------             ------  -------- -------
ConvertTo-ABCSlug    Private        6 Turn a title into a name that's safe for a file
Get-ABCArticleTitle  Public         2 Read the title of an article from its file
```

Say what the function should do, and it searches the names, synopses and descriptions of the module's functions, public and private, best match first. `CalledBy` is how many of the module's functions call it, which tells a shared helper from a one-off.

`Format-List -Property *` shows its parameters, the words it matched, and its file and line, so you can tell whether to call it without opening it.

**It matches words, not meaning**, so a search for "mask" misses a function whose help says "hide". Give it a few wordings at once:

```powershell
Find-MFSimilarFunction -Text 'mask credentials', 'remove passwords from text' -AsJson
```

With `-AsJson`, `Unmatched` lists the words that no function has, so you know which to say another way. Several wordings are worth it: in a trial on a module of 242 functions, one wording put the right function in the top five 63% of the time, and three wordings 75%. Finding nothing doesn't mean there's nothing there.

It can only find what the help says. A synopsis that says what a function does, in everyday words, is what makes it findable.

---

## Before you commit a new function

```powershell
Find-MFSimilarFunction -Name Import-ABCWorkbook
```

```text
Function           Source Similarity Covered
--------           ------ ---------- -------
Export-ABCWorkbook Public         75      62
```

It compares the function with every other in the module, public and private: the commands each calls, their parameters, the types and members they use, the words in their strings, and their names and help. What few functions have in common counts for more than what they all do. That's `Similarity`, a percentage.

`Covered` compares the structure of the code instead, whatever its variables and values: how much of the smaller function is in the larger. It finds a function that a bigger one could replace, which `Similarity` can rank low.

Functions at 25% `Similarity` or 50% `Covered` are listed, up to five. Change those with `-Threshold`, `-CoveredThreshold` and `-First`.

`Format-List -Property *` shows the rest: `Alike`, how much of the code in either is in both, what the two share, the other function's synopsis and parameters, how many functions call it, and its file and line. `-AsJson` gives it all to a script or an AI assistant.

**It's a place to look, not a verdict.** `Import-` and `Export-` above score well because they work on the same thing, and both belong. And it misses some: a rewrite that uses neither the same commands nor the same words scores low. In a trial on a module of 242 functions, 12 were rewritten under new names, and it found the original for 9.

It needs no build, and reads files git doesn't have yet.

---

## Code that's been copied

`Invoke-MFPreFlight`'s [Audit](./preflight.md#audit-loose-ends) lists runs of code that appear in more than one function. It ignores variable names, strings and numbers, so a copy with its names changed is still a copy:

```text
Audit   Passed   Nothing left out of the build, every file has a test, ... A hint: 2 places where functions repeat the same code
```

The step's `Detail` names every function in each block, with the line it starts on. Blocks in files your branch changed come first, so you see what you're adding before what was there. Where the copies have different strings or numbers, it says which, as that's often where one was fixed and the other missed:

```text
Changed on this branch. The same code, but for names and values: 9 lines in Get-One (source/functions/Get-One.ps1:7),
Get-Two (source/private/Get-Two.ps1:7). Their values differ: 10 at line 9 and 25 at line 9
```

`Get-MFProject -Audit` gives the same, without running the other checks. It's only a hint, so it never changes the step's status. Short runs, under 40 tokens of code, and plain tables of values aren't listed.

---

## Looking over a whole module

```powershell
Find-MFSimilarFunction -All
```

```text
Function           Other              Alike Covered
--------           -----              ----- -------
Get-ABCNextWorkday Get-ABCForecast       16      81
Read-ABCTagGroup   Read-ABCOwnerGroup    57      75
```

It lists each pair once, the smaller function first, where half or more of its code is in the other. The two numbers together say what to look for:

- **High for both:** near copies. One function, with an extra parameter, may do for both.
- **High `Covered`, low `Alike`:** a small function's job is also done inside a bigger one. Have the bigger one call it.

Some of what it lists will be nothing: a small function's few steps can turn up in a bigger one by chance. It finds more than the audit's check, which needs an unbroken run of code, and it doesn't read the justifications below, so pairs you've accounted for are still listed.

Functions with little code aren't compared, and neither are `param` and `begin` blocks, or pairs where one calls the other. `-CoveredThreshold` sets how much has to be shared.

---

## Tidying one function

```powershell
Find-MFRepeatedCode -Name New-ABCTask
```

```text
Line Times Also                         Code
---- ----- ----                         ----
  77     3 {New-ABCNote, New-ABCReport} $config = Get-ABCConfig
 114     2 {New-ABCNote}                if($Link){
```

It lists each block of the function that's somewhere else too: one statement, or several in a row, that do the same thing whatever their variables and values. The block that would save the most code is first. `Also` is the other functions it's in. When it's empty, every copy is in this one.

`Format-List -Property *` shows what you need to move it out:

- **`Needs`** is the variables the block reads from the code around it: the new function's parameters.
- **`Gives`** is the variables it sets that the rest of the function reads: what the new function returns.
- **`Places`** is every copy, with its file and lines.

```powershell
Find-MFRepeatedCode -Name New-ABCTask -First 1 | Select-Object -ExpandProperty Places
```

Read each place before moving anything. Blocks match when only their values differ, and those values become parameters too. A block with a `return` needs its caller to do that part, and one that needs `PSBoundParameters` can't have its caller's.

A block that's only repeated inside one function may be tidier as a loop than as another function. And blocks overlap, so run it again after moving one.

Small blocks aren't listed, and neither are those that name little, such as the rows of a table.

---

## What to do about it

In this order:

1. **Move the shared code into a private function.** Each of the others calls it, with its own values as parameters. Then there's one place to fix, and one place to test.
2. **Give one function an extra parameter.** When two functions do nearly the same job, a small change to one can do for both.
3. **Keep both, and say why.** Some code is alike and shouldn't be joined: two platforms' versions of the same step, or code that has to stand alone.

For the third, say so above the function's `param` block, naming the function it's like:

```powershell
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('MFAuditSimilar', 'Get-Two', Justification = 'Each platform changes on its own')]
```

One is enough for a pair, on either function. A function that's like several can have several. The audit then lists that block as **justified**, with your reason, rather than as something to look at.

It also checks the claim. When the two stop being alike, or the other function goes, the audit says the suppression is out of date. When a block is shared by three functions and only two are accounted for, it stays listed.

A new justification shows under [Exceptions](./preflight.md#exceptions-what-this-work-loosened) on the pull request that adds it, like any suppression, so a reviewer reads the reason.

---

## Related

- [Checking Your Work with Preflight](./preflight.md)
- [Working with AI](../working-with-ai.md)
- [`Find-MFSimilarFunction`](../functions/Find-MFSimilarFunction.md)
- [`Find-MFRepeatedCode`](../functions/Find-MFRepeatedCode.md)
