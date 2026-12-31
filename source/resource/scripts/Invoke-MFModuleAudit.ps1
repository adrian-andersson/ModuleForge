<#
    .SYNOPSIS
        Checks a ModuleForge project across its files: what the build leaves out, what has no test, private functions
        nothing calls, commands it calls that nothing provides, names that clash, tests many times longer than their
        code, and code repeated across functions.

    .DESCRIPTION
        Checks a PSScriptAnalyzer rule can't make, as a rule sees one script block at a time. Each check reports what it
        finds, for a person to decide on. Nothing here fails a build.

          LeftOut     files in the folders the build reads (functions, public, private, classes, enums and
                      validationClasses) that the build leaves out without a warning, and why: not a .ps1 file, a
                      .skip.ps1 or .test.ps1 name, or listed in that folder's .mfignore. *.Tests.ps1 files are tests, as
                      expected, so they're not listed
          Untested    built files with no <Name>.Tests.ps1 anywhere in source or tests. Coverage then shows how well the
                      ones with tests are covered. A file tested in another file's test, such as a function only ever
                      tested with its pair, says so with a suppression for MFAuditUntested whose Justification names
                      that test file, and isn't listed. It's listed again, saying why, if that test file isn't there or
                      no longer mentions it
          Uncalled    private functions nothing calls as a command: not another built file, and not their own file outside
                      the function, such as a call at its end that runs when the module is imported. One whose name
                      appears elsewhere, but not as a command, such as in a string, may be called by a name built at
                      runtime, so it says so
          Undefined   commands the built files call that nothing provides: not a function or alias the project defines,
                      not part of PowerShell or a module the system ships, not a program on the PATH, and not exported
                      by a module in RequiredModules or BuildDependencies.psd1. Code brought in from elsewhere often calls
                      a helper that stayed behind, which otherwise only shows when it runs. A call inside
                      if(Get-Command <the same name>) is optional, so it isn't listed. A dependency whose exports can't
                      be read, as it isn't installed here or exports everything, is named as not checked, not as where
                      the command comes from, as nothing says it does. A command whose name is built at runtime, such
                      as & "Get-$Kind", can't be checked, so it's listed as unknown. What PowerShell and the system
                      provide is read on the machine running this, so a Windows-only command is found on Windows and
                      not elsewhere
          Clash       names that mean two things: a function, alias, class or enum defined twice, in one file or two, as the
                      build puts them in one module and only one can be used; a function or alias with the name of a
                      command PowerShell comes with; two files the build reads with the same name; two files or folders
                      under source or tests that differ only in case, which are one on Windows and macOS; and a file or
                      folder there whose name Windows can't have, such as one with a : in it, or called CON. A function
                      that replaces one of PowerShell's commands on purpose says so with a suppression for MFAuditClash
                      that names the command, and a Justification. It's then in Justified, with the reason
          TestSize    tests many times longer than the code they test: 5 times its code lines or more, and at least 50.
                      Only a hint, as a long test can be right, such as one with many cases, so it reports Hints, never
                      Findings. A test far longer than its function often re-states the code, or tests mocks or
                      PowerShell itself. Code lines leave out blank lines and comments, help included
          Similar     code repeated across functions: runs of 40 or more tokens that are the same once variable names,
                      strings and numbers are left out of it, so a copy with its names changed is found. Each finding is
                      one repeated block, naming every function that has it, longest first, those in files the branch
                      has changed before the rest. Where copies differ in a string or a number, it says so, as that's
                      where one was fixed and another missed. Only a hint, so it reports Hints, never Findings, with
                      what to do in Note. A function alike on purpose says so with a suppression for MFAuditSimilar that
                      names the other function, and a Justification. One in either function is enough, and a function can
                      have several. Those blocks are in Justified, with the reason, and a suppression for a function
                      that's no longer alike, or no longer there, is listed again as out of date

        Reads only, and needs nothing but PowerShell, so CI can run it without ModuleForge.

    .EXAMPLE
        .\scripts\Invoke-MFModuleAudit.ps1

        Runs every check, and returns each with its findings.

    .EXAMPLE
        (.\scripts\Invoke-MFModuleAudit.ps1 -Check Uncalled).Checks.Findings

        Lists the private functions nothing calls, with why each is listed.

    .EXAMPLE
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('MFAuditUntested', '', Justification = 'Tested with its pair, in Remove-Thing.Tests.ps1')]

        Put above a function's param block, in a file with no test of its own name, this tells the Untested check which
        test file tests it. The check then leaves the file out, while Remove-Thing.Tests.ps1 is there and names it.

    .EXAMPLE
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('MFAuditSimilar', 'Read-OtherThing', Justification = 'Why the two are alike on purpose')]

        Put above a function's param block, this tells the Similar check that its code is like Read-OtherThing's on
        purpose, and why. The check then lists the block they share as justified.

    .EXAMPLE
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('MFAuditClash', 'Get-Clipboard', Justification = 'Also reads images')]

        Put above the param block of the module's own Get-Clipboard, this tells the Clash check that it replaces
        PowerShell's on purpose, and why.

    .OUTPUTS
        [PSCustomObject] - ProjectPath, and Checks: each check's Name, Status (Clean or Findings, or Hints for TestSize
        and Similar), Findings, each with its Path from the project root, Name and Reason, Note, with what to do about
        them, and Justified, each block of repeated code that's alike on purpose, and each function that replaces one of
        PowerShell's commands on purpose, with its Path, Name and Reason

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #Root path of the project. Walks up from this script's directory to moduleForgeConfig.xml by default
    [Parameter()]
    [string]$ProjectPath,
    #The checks to run. Every one by default
    [Parameter()]
    [ValidateSet('LeftOut', 'Untested', 'Uncalled', 'Undefined', 'Clash', 'TestSize', 'Similar')]
    [string[]]$Check = @('LeftOut', 'Untested', 'Uncalled', 'Undefined', 'Clash', 'TestSize', 'Similar')
)

if(!$ProjectPath)
{
    $ProjectPath = $PSScriptRoot
    while($ProjectPath -and !(Test-Path -LiteralPath (Join-Path -Path $ProjectPath -ChildPath 'moduleForgeConfig.xml')))
    {
        $ProjectPath = Split-Path -Path $ProjectPath -Parent
    }
    if(!$ProjectPath){ throw "Unable to find moduleForgeConfig.xml above $PSScriptRoot. Give the project with -ProjectPath" }
}
$ProjectPath = (Resolve-Path -LiteralPath $ProjectPath -ErrorAction Stop).ProviderPath
Write-Verbose "Auditing $ProjectPath"
$source = Join-Path -Path $ProjectPath -ChildPath 'source'
$relative = { param([string]$Path) [IO.Path]::GetRelativePath($ProjectPath, $Path).Replace('\', '/') }
$newFinding = { param([string]$Path, [string]$Name, [string]$Reason) [PSCustomObject][ordered]@{ Path = $Path; Name = $Name; Reason = $Reason } }

#The folders the build reads code from, and the files it reads, as its Get-MFFolderItems does: each folder's own
#.mfignore, matched against file names in lower case, and the build's own files, which aren't code
$codeFolders = 'enums', 'validationClasses', 'classes', 'functions', 'public', 'private'
$buildFiles = '.gitignore', '.mfignore', '.btorderend', '.btorderstart', '.btignore'
$built = [Collections.Generic.List[psobject]]::new()
$leftOut = [Collections.Generic.List[psobject]]::new()
$sourceFolders = if(Test-Path -LiteralPath $source){ @(Get-ChildItem -LiteralPath $source -Directory) }else{ @() }
foreach($folderName in $codeFolders)
{
    #Case-insensitive, so it finds the folder the build finds on every platform
    $folder = $sourceFolders.Where({ $_.Name -ieq $folderName }, 'First')[0]
    if(!$folder){ continue }
    $ignoreFile = Join-Path -Path $folder.FullName -ChildPath '.mfignore'
    $ignored = if(Test-Path -LiteralPath $ignoreFile){ @((Get-Content -LiteralPath $ignoreFile).Where({ $_.Length -gt 1 }).ForEach({ $_.ToLower() })) }else{ @() }
    foreach($file in Get-ChildItem -LiteralPath $folder.FullName -Recurse -File)
    {
        $name = $file.Name.ToLower()
        if($name -in $buildFiles -or $name -like '*.tests.ps1'){ continue }
        $reason = if($file.Extension -ine '.ps1'){ 'Not a .ps1 file, so the build leaves it out' }
                  elseif($name -like '*.test.ps1'){ 'A .test.ps1 name, which the build leaves out as a test. Pester runs only .Tests.ps1 files, so it doesn''t run it either' }
                  elseif($name -like '*.skip.ps1'){ 'A .skip.ps1 name, which the build leaves out' }
                  elseif($name -in $ignored){ "Listed in $(& $relative $ignoreFile)" }
        if($reason){ $leftOut.Add((& $newFinding (& $relative $file.FullName) $file.Name $reason)) }
        else{ $built.Add([PSCustomObject]@{ File = $file; Folder = $folderName }) }
    }
}
Write-Verbose "$($built.Count) files built, $($leftOut.Count) left out"

#Every built file's syntax, the commands it calls and its text, read once for the checks that need them
$cache = @{}
$readBuilt = {
    if(!$cache.ContainsKey('Read'))
    {
        $cache.Read = @(foreach($item in $built)
        {
            $tokens = $errors = $null
            $ast = [Management.Automation.Language.Parser]::ParseFile($item.File.FullName, [ref]$tokens, [ref]$errors)
            #One walk of the syntax for every check, as each walk runs its script block for every part of it
            $nodes = $ast.FindAll({ $args[0] -is [Management.Automation.Language.CommandAst] -or $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -or $args[0] -is [Management.Automation.Language.AttributeAst] }, $true)
            $calls = @(foreach($node in $nodes){ if($node -is [Management.Automation.Language.CommandAst]){ $node } })
            $commands = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach($command in $calls)
            {
                $commandName = $command.GetCommandName()
                if($commandName){ $null = $commands.Add($commandName) }
            }
            [PSCustomObject]@{ Item = $item; Ast = $ast; Tokens = $tokens; Nodes = $nodes; Calls = $calls; Commands = $commands; Text = $ast.Extent.Text }
        })
    }
    $cache.Read
}

#Every command PowerShell comes with, whatever else is installed here: its cmdlets, functions and aliases, and what the
#modules in its own folder export
$findBuiltIn = {
    if(!$cache.ContainsKey('BuiltIn'))
    {
        $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach($entry in [initialsessionstate]::CreateDefault().Commands){ if($entry.CommandType -in 'Cmdlet', 'Function', 'Alias'){ $null = $names.Add($entry.Name) } }
        foreach($module in Get-Module -ListAvailable -Name (Join-Path -Path $PSHOME -ChildPath 'Modules/*') -ErrorAction SilentlyContinue)
        {
            foreach($name in $module.ExportedCommands.Keys){ $null = $names.Add($name) }
        }
        $cache.BuiltIn = $names
    }
    #As one value, not a list of names
    , $cache.BuiltIn
}

#Each test file by the name it tests. A test anywhere in source or tests counts, as projects keep them beside the code or
#in tests. The first found wins when two share a name
$findTests = {
    if(!$cache.ContainsKey('Tests'))
    {
        $tests = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach($folder in $source, (Join-Path -Path $ProjectPath -ChildPath 'tests'))
        {
            if(!(Test-Path -LiteralPath $folder)){ continue }
            foreach($test in Get-ChildItem -LiteralPath $folder -Recurse -File -Filter '*.Tests.ps1')
            {
                $testedName = $test.Name -ireplace '\.tests\.ps1$'
                if(!$tests.ContainsKey($testedName)){ $tests[$testedName] = $test.FullName }
            }
        }
        $cache.Tests = $tests
    }
    $cache.Tests
}
#Each SuppressMessageAttribute for one of this script's checks, with its target, the second argument, and Justification
$suppressionsOf = {
    param($Ast, [string]$Rule)
    foreach($attribute in $Ast.FindAll({ $args[0] -is [Management.Automation.Language.AttributeAst] -and $args[0].TypeName.Name -match '^(System\.)?(Diagnostics\.CodeAnalysis\.)?SuppressMessage(Attribute)?$' }, $true))
    {
        $values = @($attribute.PositionalArguments | ForEach-Object { if($_ -is [Management.Automation.Language.StringConstantExpressionAst]){ $_.Value }else{ '' } })
        if(!$values -or $values[0] -ne $Rule){ continue }
        $justification = $attribute.NamedArguments.Where({ $_.ArgumentName -eq 'Justification' -and $_.Argument -is [Management.Automation.Language.StringConstantExpressionAst] }, 'First')[0].Argument.Value
        [PSCustomObject]@{ Target = "$($values[1])"; Justification = "$justification".Trim(); Line = $attribute.Extent.StartLineNumber }
    }
}
#A file with no test of its own name can say which test file tests it, such as a function only ever tested with its
#pair: a SuppressMessageAttribute for MFAuditUntested whose Justification names that test file. The claim is checked, so
#it can't outlive the test: the file named must be in source or tests, and must name what it's said to test
$testedElsewhere = {
    param([IO.FileInfo]$File, $Tests)
    $ast = (& $readBuilt).Where({ $_.Item.File.FullName -eq $File.FullName }, 'First')[0].Ast
    $claim = & $suppressionsOf $ast 'MFAuditUntested' | Select-Object -First 1
    if(!$claim){ return [PSCustomObject]@{ Claimed = $false; Problem = $null } }
    $named = [regex]::Match($claim.Justification, '[\w.-]+\.Tests\.ps1', 'IgnoreCase')
    $testPath = $null
    $problem = if(!$named.Success){ 'Its MFAuditUntested suppression must name the .Tests.ps1 file that tests it, in its Justification' }
               elseif(!$Tests.TryGetValue(($named.Value -ireplace '\.tests\.ps1$'), [ref]$testPath)){ "Its MFAuditUntested suppression names $($named.Value), which isn't in source or tests" }
               elseif([IO.File]::ReadAllText($testPath).IndexOf($File.BaseName, [StringComparison]::OrdinalIgnoreCase) -lt 0){ "Its MFAuditUntested suppression names $($named.Value), which doesn't mention $($File.BaseName)" }
    [PSCustomObject]@{ Claimed = $true; Problem = $problem }
}
#What each kind of token is reduced to for comparing code, by the kind's number: nothing for one left out, and null for
#its own text. An array, as looking a kind up by name takes most of the time there is
$reducedKinds = [object[]]::new(1 + ([int[]][enum]::GetValues([Management.Automation.Language.TokenKind]) | Measure-Object -Maximum).Maximum)
foreach($set in @('', 'Comment NewLine LineContinuation EndOfInput'), @('V', 'Variable SplattedVariable'), @('S', 'StringLiteral StringExpandable HereStringLiteral HereStringExpandable'), @('N', 'Number'))
{
    foreach($kind in $set[1] -split ' '){ $reducedKinds[[int][Management.Automation.Language.TokenKind]$kind] = $set[0] }
}
#Lines holding code: any token but a comment, so blank lines, comments and help don't count
$codeLines = {
    param($Tokens)
    #Tokens come in order, so a line already counted is never past the last one
    $count = $last = 0
    foreach($token in $Tokens)
    {
        if($reducedKinds[[int]$token.Kind] -eq ''){ continue }
        $extent = $token.Extent
        $start = $extent.StartLineNumber
        $end = $extent.EndLineNumber
        if($start -le $last){ $start = $last + 1 }
        if($end -ge $start){ $count += $end - $start + 1; $last = $end }
    }
    $count
}
#Whether a piece of syntax is inside another, such as a call inside a function
$isInside = {
    param($Ast, $Container)
    for($parent = $Ast.Parent; $parent; $parent = $parent.Parent){ if([object]::ReferenceEquals($parent, $Container)){ return $true } }
    $false
}
#Whether a call is inside if(Get-Command <the same name>), so the code runs it only where the command is there
$isGuarded = {
    param($Call, [string]$Name)
    for($child = $Call; $child.Parent; $child = $child.Parent)
    {
        if($child.Parent -isnot [Management.Automation.Language.IfStatementAst]){ continue }
        foreach($clause in $child.Parent.Clauses.Where({ [object]::ReferenceEquals($_.Item2, $child) }))
        {
            foreach($lookup in $clause.Item1.FindAll({ $args[0] -is [Management.Automation.Language.CommandAst] -and $args[0].GetCommandName() -in 'Get-Command', 'gcm' }, $true))
            {
                foreach($element in @($lookup.CommandElements | Select-Object -Skip 1))
                {
                    if($element -is [Management.Automation.Language.StringConstantExpressionAst] -and ($element.Value -replace '^[^\\]+\\(?=[^\\]+$)', '') -eq $Name){ return $true }
                }
            }
        }
    }
    $false
}
#A test this many times its code's lines, and at least this long, is listed as a hint. Measured on 2026-12-21 over
#ModuleForge, Test.Private, DemoTime23 and PSDnsClient: most tests are 1 to 3 times their code, and three are over 5
$testSizeRatio = 5
$testSizeLines = 50

#The shortest run of the same code worth naming. Shorter ones are mostly the shapes any two functions share
$similarTokens = 40
$similarNote = 'For each, in this order. 1. Move the repeated code into one private function, and have each function call it with its own parameters. 2. If the functions do nearly the same job, see whether one of them, with an extra parameter and a small change, would do for all. 3. If neither suits, say why they''re alike on purpose, above the param block of one of them, naming the other: [Diagnostics.CodeAnalysis.SuppressMessageAttribute(''MFAuditSimilar'', ''<the other function>'', Justification = ''<why>'')]'
#Each function's code after its param block as a list of tokens, with names and values reduced to a letter each
$readTokens = {
    foreach($file in & $readBuilt)
    {
        $item = $file.Item
        $tokens = $file.Tokens
        $ast = $file.Ast
        foreach($function in $ast.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -and $args[0].Parent -isnot [Management.Automation.Language.FunctionMemberAst] }, $false))
        {
            $from = if($function.Body.ParamBlock){ $function.Body.ParamBlock.Extent.EndOffset }else{ $function.Body.Extent.StartOffset }
            $to = $function.Body.Extent.EndOffset
            #No list to add to, as on Windows calling a .NET method costs more than all the rest of the loop
            $kept = @(foreach($token in $tokens)
            {
                $extent = $token.Extent
                if($extent.StartOffset -lt $from){ continue }
                if($extent.EndOffset -gt $to){ break }
                if($reducedKinds[[int]$token.Kind] -ne ''){ $token }
            })
            $shape = @(foreach($token in $kept)
            {
                $reduced = $reducedKinds[[int]$token.Kind]
                if($null -ne $reduced){ $reduced }else{ $token.Text.ToLowerInvariant() }
            })
            if($shape.Count -lt $similarTokens){ continue }
            [PSCustomObject]@{ Name = $function.Name; Path = & $relative $item.File.FullName; Shape = $shape; Tokens = $kept; Suppressions = @(& $suppressionsOf $function 'MFAuditSimilar') }
        }
    }
}
#Every run of the same code in two functions: which functions, where it starts in each, and how long it is
$findRuns = {
    param($Functions)
    #Each different token gets a character of its own, and every function's go in one string, so a run of them is a short
    #piece of it, which is quick to compare
    $letters = [hashtable]::new([StringComparer]::Ordinal)
    $begins = [int[]]::new($Functions.Count)
    $length = 0
    for($f = 0; $f -lt $Functions.Count; $f++){ $begins[$f] = $length; $length += $Functions[$f].Shape.Count }
    $code = -join @(foreach($function in $Functions)
    {
        foreach($token in $function.Shape)
        {
            $letter = $letters[$token]
            if($null -eq $letter){ $letter = $letters[$token] = [char]($letters.Count + 1) }
            $letter
        }
    })
    $firstSeen = [hashtable]::new([StringComparer]::Ordinal)
    $windows = [Collections.Generic.Dictionary[string, Collections.Generic.List[int[]]]]::new()
    for($f = 0; $f -lt $Functions.Count; $f++)
    {
        $begin = $begins[$f]
        $last = $begin + $Functions[$f].Shape.Count - $similarTokens
        for($i = $begin; $i -le $last; $i++)
        {
            $key = $code.Substring($i, $similarTokens)
            #Most are only there once, so a list is only made for a second one
            $first = $firstSeen[$key]
            if($null -eq $first){ $firstSeen[$key] = $i; continue }
            if(!$windows.ContainsKey($key))
            {
                $windows[$key] = [Collections.Generic.List[int[]]]::new()
                $from = [Array]::BinarySearch($begins, [int]$first)
                if($from -lt 0){ $from = -$from - 2 }
                $windows[$key].Add(@($from, ($first - $begins[$from])))
            }
            $windows[$key].Add(@($f, ($i - $begin)))
        }
    }
    #Matching windows for each pair of functions, by how far apart they are, so windows that follow on are one run
    $pairs = [Collections.Generic.Dictionary[string, Collections.Generic.List[int]]]::new()
    foreach($window in $windows.GetEnumerator())
    {
        $places = $window.Value
        if($places.Count -lt 2){ continue }
        #A list of values, such as a table of strings, repeats the same few tokens, and isn't code to share
        if([Collections.Generic.HashSet[char]]::new([char[]]$window.Key).Count -lt 10){ continue }
        for($a = 0; $a -lt $places.Count; $a++)
        {
            #In a block many functions share, each is compared with the next few, which still joins them all
            for($b = $a + 1; $b -lt [Math]::Min($places.Count, $a + 13); $b++)
            {
                if($places[$a][0] -eq $places[$b][0]){ continue }
                $key = "$($places[$a][0])|$($places[$b][0])|$($places[$a][1] - $places[$b][1])"
                if(!$pairs.ContainsKey($key)){ $pairs[$key] = [Collections.Generic.List[int]]::new() }
                $pairs[$key].Add($places[$a][1])
            }
        }
    }
    foreach($key in $pairs.Keys)
    {
        $first, $second, $offset = [int[]]($key -split '\|')
        $starts = $pairs[$key]
        $starts.Sort()
        $start = $previous = $starts[0]
        foreach($next in @($starts | Select-Object -Skip 1) + @([int]::MaxValue))
        {
            if($next -ne $previous + 1)
            {
                [PSCustomObject]@{ First = $first; Second = $second; Start = $start; SecondStart = $start - $offset; Length = $previous - $start + $similarTokens }
                $start = $next
            }
            $previous = $next
        }
    }
}
#The runs that are one repeated block: they share a function, and at least half of the shorter one's code there
$joinRuns = {
    param($Runs)
    $group = @{}
    $rootOf = { param([int]$Index) while($group[$Index] -ne $Index){ $Index = $group[$Index] }; $Index }
    $byFunction = @{}
    for($i = 0; $i -lt $Runs.Count; $i++)
    {
        $group[$i] = $i
        $run = $Runs[$i]
        foreach($place in @($run.First, $run.Start), @($run.Second, $run.SecondStart))
        {
            $entry = @($i, $place[1], ($place[1] + $run.Length))
            if(!$byFunction.ContainsKey($place[0])){ $byFunction[$place[0]] = [Collections.Generic.List[object]]::new() }
            foreach($other in $byFunction[$place[0]])
            {
                $shared = [Math]::Min($entry[2], $other[2]) - [Math]::Max($entry[1], $other[1])
                if($shared * 2 -ge [Math]::Min($entry[2] - $entry[1], $other[2] - $other[1])){ $group[(& $rootOf $i)] = & $rootOf $other[0] }
            }
            $byFunction[$place[0]].Add($entry)
        }
    }
    $blocks = [Collections.Generic.Dictionary[int, Collections.Generic.List[object]]]::new()
    for($i = 0; $i -lt $Runs.Count; $i++)
    {
        $root = & $rootOf $i
        if(!$blocks.ContainsKey($root)){ $blocks[$root] = [Collections.Generic.List[object]]::new() }
        $blocks[$root].Add($Runs[$i])
    }
    #Functions that share several blocks are one finding, with every run, rather than one for each block
    $blocks.Values | Group-Object -Property { @($_ | ForEach-Object { $_.First; $_.Second } | Sort-Object -Unique) -join '|' } | ForEach-Object {
        [PSCustomObject]@{ Blocks = $_.Count; Runs = @($_.Group | ForEach-Object { $_ } | Sort-Object -Property Length -Descending) }
    }
}
#The strings and numbers that differ between the two copies of a run, where a fix may have been made to only one
$findDifferences = {
    param($Run, $Functions)
    $short = { param([string]$Text) $Text = ($Text -replace '\s+', ' ').Trim(); if($Text.Length -gt 40){ $Text.Substring(0, 37) + '...' }else{ $Text } }
    for($i = 0; $i -lt $Run.Length; $i++)
    {
        if($Functions[$Run.First].Shape[$Run.Start + $i] -notin 'S', 'N'){ continue }
        $one = $Functions[$Run.First].Tokens[$Run.Start + $i]
        $two = $Functions[$Run.Second].Tokens[$Run.SecondStart + $i]
        if($one.Text.Trim('"''') -cne $two.Text.Trim('"''')){ "$(& $short $one.Text) at line $($one.Extent.StartLineNumber) and $(& $short $two.Text) at line $($two.Extent.StartLineNumber)" }
    }
}
#The files changed since the branch left the default branch, or not committed, so what a branch adds is read first. None
#without git, or on the default branch with nothing uncommitted
$findChanged = {
    $exitCode = $global:LASTEXITCODE
    try{
        $default = "$(git -C $ProjectPath symbolic-ref --short refs/remotes/origin/HEAD 2>$null)".Trim()
        if(!$default){ $default = @('main', 'master').Where({ git -C $ProjectPath rev-parse --verify --quiet "refs/heads/$_" 2>$null }, 'First')[0] }
        $base = if($default){ "$(git -C $ProjectPath merge-base HEAD $default 2>$null)".Trim() }
        if($base){ git -C $ProjectPath diff --name-only --relative $base 2>$null; git -C $ProjectPath ls-files --others --exclude-standard 2>$null }
    }catch{
        Write-Verbose "Unable to tell what the branch changed: $($_.Exception.Message)"
    }finally{
        #git fails outside a repository, and a CI step that ends with its exit code would fail with it
        $global:LASTEXITCODE = $exitCode
    }
}

$checks = foreach($name in $Check)
{
    $justified = [Collections.Generic.List[psobject]]::new()
    $findings = switch($name)
    {
        'LeftOut' { $leftOut.ToArray() }
        'Untested' {
            $tests = & $findTests
            foreach($item in $built)
            {
                if($tests.ContainsKey($item.File.BaseName)){ continue }
                $elsewhere = & $testedElsewhere $item.File $tests
                if($elsewhere.Claimed -and !$elsewhere.Problem)
                {
                    Write-Verbose "$($item.File.BaseName) is tested in another file's test, as its MFAuditUntested suppression says"
                    continue
                }
                & $newFinding (& $relative $item.File.FullName) $item.File.BaseName "No $($item.File.BaseName).Tests.ps1 in source or tests$(if($elsewhere.Problem){ ". $($elsewhere.Problem)" })"
            }
        }
        'TestSize' {
            $tests = & $findTests
            foreach($file in & $readBuilt)
            {
                $item = $file.Item
                $testPath = $null
                if(!$tests.TryGetValue($item.File.BaseName, [ref]$testPath)){ continue }
                #Reading a test's syntax is the slow part, so only for one whose lines, blank ones and all, are enough
                $allLines = [IO.File]::ReadAllLines($testPath).Count
                if($allLines -lt $testSizeLines){ continue }
                $sourceLines = [Math]::Max((& $codeLines $file.Tokens), 1)
                if([Math]::Round($allLines / $sourceLines, 1) -lt $testSizeRatio){ continue }
                $tokens = $errors = $null
                $null = [Management.Automation.Language.Parser]::ParseFile($testPath, [ref]$tokens, [ref]$errors)
                $testLines = & $codeLines $tokens
                if($testLines -lt $testSizeLines){ continue }
                $ratio = [Math]::Round($testLines / $sourceLines, 1)
                if($ratio -lt $testSizeRatio){ continue }
                & $newFinding (& $relative $testPath) $item.File.BaseName "$testLines code lines, $ratio times the $sourceLines in $(& $relative $item.File.FullName). Only a hint, as a long test can be right, such as one with many cases. Check it tests what a caller relies on, rather than re-stating the code, or testing mocks or PowerShell itself"
            }
        }
        'Similar' {
            $functions = @(& $readTokens)
            $changed = @(& $findChanged)
            #Which functions a block joins, to tell a suppression that still holds from one that doesn't
            $alike = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            $listed = foreach($block in & $joinRuns @(& $findRuns $functions))
            {
                $members = @($block.Runs | ForEach-Object { $_.First; $_.Second } | Select-Object -Unique)
                foreach($one in $members){ foreach($two in $members){ $null = $alike.Add("$($functions[$one].Name)|$($functions[$two].Name)") } }
                #Joined by their suppressions, with a reason given. When that reaches every function, the whole block is on purpose
                $names = @($members | ForEach-Object { $functions[$_].Name })
                $reasons = [Collections.Generic.List[string]]::new()
                $side = @{}
                foreach($member in $names){ $side[$member] = $member }
                foreach($member in $members)
                {
                    foreach($claim in $functions[$member].Suppressions.Where({ $_.Justification -and $_.Target -in $names }))
                    {
                        $reasons.Add("$($functions[$member].Name) is like $($claim.Target): $($claim.Justification)")
                        $from, $to = $side[$functions[$member].Name], $side[$claim.Target]
                        foreach($member2 in $names){ if($side[$member2] -eq $from){ $side[$member2] = $to } }
                    }
                }
                $longest = $block.Runs[0]
                $lines = $functions[$longest.First].Tokens[$longest.Start + $longest.Length - 1].Extent.EndLineNumber - $functions[$longest.First].Tokens[$longest.Start].Extent.StartLineNumber + 1
                $size = "$lines line$(if($lines -ne 1){ 's' })$(if($block.Blocks -gt 1){ ", and $($block.Blocks - 1) shorter block$(if($block.Blocks -gt 2){ 's' })," })"
                #Each function once, at its longest copy
                $places = [ordered]@{}
                foreach($run in $block.Runs){ foreach($place in @($run.First, $run.Start), @($run.Second, $run.SecondStart)){ $function = $functions[$place[0]]; if(!$places.Contains($function.Name)){ $places[$function.Name] = "$($function.Path):$($function.Tokens[$place[1]].Extent.StartLineNumber)" } } }
                $path = @($places.Values)[0]
                $where = (@($places.Keys) | ForEach-Object { "$_ ($($places[$_]))" }) -join ', '
                $title = @($places.Keys) -join ', '
                if(@($side.Values | Select-Object -Unique).Count -eq 1)
                {
                    $justified.Add((& $newFinding $path $title "$($reasons -join '. '). $size in $where"))
                    continue
                }
                $differences = @(& $findDifferences $longest $functions)
                $isNew = @($members | Where-Object { $functions[$_].Path -in $changed }).Count -gt 0
                $reason = "$(if($isNew){ 'Changed on this branch. ' })The same code, but for names and values: $size in $where"
                if($differences){ $reason += ". Their values differ: $(($differences | Select-Object -First 3) -join '; ')$(if($differences.Count -gt 3){ "; and $($differences.Count - 3) more" })" }
                if($reasons){ $reason += ". Justified in part: $($reasons -join '. ')" }
                [PSCustomObject]@{ New = $isNew; Length = $longest.Length; Finding = & $newFinding $path $title $reason }
            }
            $listed | Sort-Object -Property @{ Expression = 'New'; Descending = $true }, @{ Expression = 'Length'; Descending = $true } | ForEach-Object { $_.Finding }
            foreach($function in $functions)
            {
                foreach($claim in $function.Suppressions)
                {
                    $problem = if(!$claim.Target){ 'names no function. Give the one it''s like as the second argument' }
                               elseif($claim.Target -notin $functions.Name){ "names $($claim.Target), which isn't in the module, or is now too short to compare. Remove it" }
                               elseif(!$alike.Contains("$($function.Name)|$($claim.Target)")){ "names $($claim.Target), which it no longer shares code with. Remove it" }
                               elseif(!$claim.Justification){ "names $($claim.Target), but gives no Justification" }
                    if($problem){ & $newFinding "$($function.Path):$($claim.Line)" $function.Name "Its MFAuditSimilar suppression $problem" }
                }
            }
        }
        'Uncalled' {
            #A private function counts as called when another file calls it as a command, including from a class method
            #or an argument completer, or its own file does outside the function, such as a call at the end of the file
            #that runs when the module is imported
            $read = & $readBuilt
            foreach($file in $read.Where({ $_.Item.Folder -eq 'private' }))
            {
                #Only the file's own functions, not those nested inside them
                foreach($function in $file.Ast.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] }, $false))
                {
                    if($file.Calls.Where({ $_.GetCommandName() -eq $function.Name -and !(& $isInside $_ $function) }, 'First')){ continue }
                    $others = $read.Where({ $_ -ne $file })
                    if($others.Where({ $_.Commands.Contains($function.Name) }, 'First')){ continue }
                    $named = @($others.Where({ $_.Text.IndexOf($function.Name, [StringComparison]::OrdinalIgnoreCase) -ge 0 }))
                    $reason = if($named)
                    {
                        $where = ($named | Select-Object -First 3 | ForEach-Object { & $relative $_.Item.File.FullName }) -join ', '
                        "Not called as a command, but named in $where, so it may be called by a name built at runtime"
                    }else{
                        'Nothing in the module calls it'
                    }
                    & $newFinding (& $relative $file.Item.File.FullName) $function.Name $reason
                }
            }
        }
        'Clash' {
            #Where each name is defined: functions with their aliases, as they share one set of names, then classes with
            #enums. Only at the top of a file, so one of two in an if, or a helper inside a function, isn't a clash
            $commands = [Collections.Generic.Dictionary[string, Collections.Generic.List[psobject]]]::new([StringComparer]::OrdinalIgnoreCase)
            $types = [Collections.Generic.Dictionary[string, Collections.Generic.List[psobject]]]::new([StringComparer]::OrdinalIgnoreCase)
            $addName = {
                param($To, [string]$Name, [string]$Kind, $Extent, $File, $Function)
                if(!$To.ContainsKey($Name)){ $To[$Name] = [Collections.Generic.List[psobject]]::new() }
                $To[$Name].Add([PSCustomObject]@{ Kind = $Kind; Path = $File; Line = $Extent.StartLineNumber; Function = $Function })
            }
            $suppressions = [Collections.Generic.List[psobject]]::new()
            foreach($file in & $readBuilt)
            {
                $path = & $relative $file.Item.File.FullName
                foreach($statement in @($file.Ast.BeginBlock.Statements; $file.Ast.EndBlock.Statements))
                {
                    if($statement -is [Management.Automation.Language.TypeDefinitionAst])
                    {
                        & $addName $types $statement.Name $(if($statement.IsEnum){ 'Enum' }else{ 'Class' }) $statement.Extent $path
                    }
                    if($statement -isnot [Management.Automation.Language.FunctionDefinitionAst]){ continue }
                    $functionName = $statement.Name -replace '^(global|script|local|private):', ''
                    & $addName $commands $functionName 'Function' $statement.Extent $path $functionName
                    foreach($attribute in @($statement.Body.ParamBlock.Attributes).Where({ $_.TypeName.Name -match '^(System\.Management\.Automation\.)?Alias(Attribute)?$' }))
                    {
                        foreach($value in $attribute.PositionalArguments.FindAll({ $args[0] -is [Management.Automation.Language.StringConstantExpressionAst] }, $true))
                        {
                            & $addName $commands $value.Value 'Alias' $value.Extent $path $functionName
                        }
                    }
                    foreach($claim in & $suppressionsOf $statement 'MFAuditClash'){ $suppressions.Add([PSCustomObject]@{ Claim = $claim; Function = $functionName; Path = $path; Used = $false }) }
                }
            }
            $describe = { param($Place) "$(if($Place.Kind -eq 'Alias'){ "an alias of $($Place.Function)" }else{ "$(if($Place.Kind -eq 'Enum'){ 'an' }else{ 'a' }) $($Place.Kind.ToLower())" }) in $($Place.Path):$($Place.Line)" }
            foreach($set in @{ Names = $commands; Effect = 'Whichever the build adds last silently replaces the rest' }, @{ Names = $types; Effect = 'PowerShell can''t load one module with both' })
            {
                foreach($defined in $set.Names.Keys)
                {
                    $places = $set.Names[$defined]
                    if($places.Count -lt 2){ continue }
                    & $newFinding $places[0].Path $defined "Defined $($places.Count) times: $(@($places | ForEach-Object { & $describe $_ }) -join ', and '). $(if($places.Kind -contains 'Alias' -and $places.Kind -contains 'Function'){ 'An alias comes before a function, so the function is never called by its name' }else{ $set.Effect }). Rename one, or remove it"
                }
            }
            $builtIn = & $findBuiltIn
            foreach($defined in $commands.Keys)
            {
                if(!$builtIn.Contains($defined)){ continue }
                $place = $commands[$defined][0]
                $claim = $suppressions.Where({ $_.Function -eq $place.Function -and $_.Claim.Target -eq $defined }, 'First')[0]
                if($claim)
                {
                    $claim.Used = $true
                    if($claim.Claim.Justification){ $justified.Add((& $newFinding $place.Path $defined "Has the name of one of PowerShell's own commands on purpose: $($claim.Claim.Justification)")); continue }
                }
                & $newFinding $place.Path $defined "$(if($place.Kind -eq 'Alias'){ "An alias of $($place.Function), at line $($place.Line)" }else{ "A function, at line $($place.Line)" }), with the name of one of PowerShell's own commands. It runs instead of PowerShell's, in the module, and for whoever imports it if it's exported. Rename it, or say why it's right, above its param block: [Diagnostics.CodeAnalysis.SuppressMessageAttribute('MFAuditClash', '$defined', Justification = '<why>')]"
            }
            foreach($claim in $suppressions.Where({ !$_.Used }))
            {
                & $newFinding "$($claim.Path):$($claim.Claim.Line)" $claim.Function "Its MFAuditClash suppression names $(if($claim.Claim.Target){ "$($claim.Claim.Target), which isn't a name of this function that PowerShell has too. Remove it" }else{ 'no command. Give the one it replaces as the second argument' })"
            }

            #File names. Everything in source and tests, and what git has there: Windows and macOS can only show one of two
            #names that differ in case, so git is the only place both can be seen
            $onDisk = foreach($folder in 'source', 'tests')
            {
                $full = Join-Path -Path $ProjectPath -ChildPath $folder
                if(Test-Path -LiteralPath $full){ Get-ChildItem -LiteralPath $full -Recurse | ForEach-Object { & $relative $_.FullName } }
            }
            $exitCode = $global:LASTEXITCODE
            #-z, as git writes a name outside ASCII as an escape otherwise
            $inGit = try{ "$(git -C $ProjectPath ls-files -z -- source tests 2>$null)" -split "`0" | Where-Object { $_ } }catch{ Write-Verbose "Unable to list git's files: $($_.Exception.Message)" }
            $global:LASTEXITCODE = $exitCode
            #Each folder in a path too, as a folder's name is as easily one Windows refuses
            $paths = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            foreach($path in @($onDisk; $inGit)){ for($part = $path; $part; $part = [IO.Path]::GetDirectoryName($part).Replace('\', '/')){ if(!$paths.Add($part)){ break } } }
            foreach($group in @($paths | Group-Object -Property { $_.ToLowerInvariant() }).Where({ $_.Count -gt 1 }))
            {
                $same = @($group.Group | Sort-Object)
                #One finding for a folder, not one for each file in it too
                if(@($same | ForEach-Object { [IO.Path]::GetFileName($_) } | Select-Object -Unique).Count -lt 2){ continue }
                & $newFinding $same[0] ([IO.Path]::GetFileName($same[0])) "Differs only in case from $(@($same | Select-Object -Skip 1) -join ', '). They're two on Linux, and one on Windows and macOS, where only one of them is there. Keep one, with git mv"
            }
            foreach($group in @($built | Group-Object -Property { $_.File.Name.ToLowerInvariant() }).Where({ $_.Count -gt 1 }))
            {
                $where = @($group.Group | ForEach-Object { & $relative $_.File.FullName })
                & $newFinding $where[0] $group.Group[0].File.Name "The same file name as $(@($where | Select-Object -Skip 1) -join ', '). Tests and New-MFFunction find a file by its name, so which one they'd get is unclear. Rename one"
            }
            foreach($path in $paths)
            {
                $leaf = [IO.Path]::GetFileName($path)
                $problem = if($leaf -match '[<>:"|?*\\]'){ "has $($Matches[0]) in it" }
                           elseif($leaf -match '[. ]$'){ 'ends in a dot or a space' }
                           elseif($leaf -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)'){ "is $($Matches[1]), which Windows keeps for a device" }
                if($problem){ & $newFinding $path $leaf "Its name $problem, so Windows can't have it, and git can't check the project out there. Rename it" }
            }
        }
        'Undefined' {
            $read = & $readBuilt
            #What the project defines: every function, nested ones included, and every alias, from [Alias()] on a
            #function or Set-Alias and New-Alias with a literal name
            $defined = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach($file in $read)
            {
                foreach($function in @($file.Nodes).Where({ $_ -is [Management.Automation.Language.FunctionDefinitionAst] }))
                {
                    $null = $defined.Add(($function.Name -replace '^(global|script|local|private):', ''))
                }
                foreach($attribute in @($file.Nodes).Where({ $_ -is [Management.Automation.Language.AttributeAst] -and $_.TypeName.Name -match '^(System\.Management\.Automation\.)?Alias(Attribute)?$' -and $_.Parent -is [Management.Automation.Language.ParamBlockAst] }))
                {
                    foreach($value in $attribute.PositionalArguments.FindAll({ $args[0] -is [Management.Automation.Language.StringConstantExpressionAst] }, $true)){ $null = $defined.Add($value.Value) }
                }
                foreach($call in $file.Calls.Where({ $_.GetCommandName() -in 'Set-Alias', 'New-Alias' }))
                {
                    $elements = @($call.CommandElements)
                    $named = for($i = 1; $i -lt $elements.Count - 1; $i++){ if($elements[$i] -is [Management.Automation.Language.CommandParameterAst] -and $elements[$i].ParameterName -eq 'Name'){ $elements[$i + 1] } }
                    $aliasName = if($named){ @($named)[0] }else{ $elements[1..($elements.Count - 1)].Where({ $_ -isnot [Management.Automation.Language.CommandParameterAst] }, 'First')[0] }
                    if($aliasName -is [Management.Automation.Language.StringConstantExpressionAst]){ $null = $defined.Add($aliasName.Value) }
                }
            }

            #The modules the project says it needs, and what each exports, from the newest copy installed here. One that
            #isn't installed, or whose exports can't be read, is named as not checked. It isn't named as where a command
            #may come from, as nothing says it exports it, and naming it sent readers to the wrong module
            $dependencyNames = [Collections.Generic.List[string]]::new()
            $configFile = Join-Path -Path $ProjectPath -ChildPath 'moduleForgeConfig.xml'
            try{
                $config = Import-Clixml -LiteralPath $configFile -ErrorAction Stop
                foreach($required in @($config.RequiredModules)){ if($required -is [string]){ $dependencyNames.Add($required) }elseif($required.ModuleName){ $dependencyNames.Add("$($required.ModuleName)") } }
            }catch{
                Write-Warning "Couldn't read RequiredModules from moduleForgeConfig.xml: $($_.Exception.Message)"
            }
            $dependencyFile = Join-Path -Path $ProjectPath -ChildPath 'BuildDependencies.psd1'
            if(Test-Path -LiteralPath $dependencyFile)
            {
                try{
                    foreach($key in (Import-PowerShellDataFile -LiteralPath $dependencyFile -ErrorAction Stop).Keys){ $dependencyNames.Add("$key") }
                }catch{
                    Write-Warning "Couldn't read BuildDependencies.psd1: $($_.Exception.Message)"
                }
            }
            $exported = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::OrdinalIgnoreCase)
            $unreadable = [Collections.Generic.List[string]]::new()
            foreach($dependency in @($dependencyNames | Where-Object { $_ } | Select-Object -Unique))
            {
                $module = Get-Module -ListAvailable -Name $dependency -ErrorAction SilentlyContinue | Sort-Object -Property Version -Descending | Select-Object -First 1
                if(!$module){ $unreadable.Add("$dependency, which isn't installed here"); continue }
                $commandNames = @($module.ExportedCommands.Keys)
                if(!$commandNames){ $unreadable.Add("$dependency, whose exports can't be read without importing it"); continue }
                foreach($commandName in $commandNames){ $exported[$commandName] = $module.Name }
            }

            #PowerShell's own modules, and those the system ships, such as Windows' own, count as provided
            $systemFolders = @($PSHOME) + @(if($env:windir){ Join-Path -Path $env:windir -ChildPath 'System32/WindowsPowerShell/v1.0/Modules' })
            $resolved = @{}
            $resolve = {
                param([string]$CommandName)
                if($resolved.ContainsKey($CommandName)){ return $resolved[$CommandName] }
                $found = Get-Command -Name $CommandName -ErrorAction SilentlyContinue | Select-Object -First 1
                if($found -is [Management.Automation.AliasInfo] -and $found.ResolvedCommand){ $found = $found.ResolvedCommand }
                $where = if(!$found){ $null }
                    elseif($found -is [Management.Automation.ApplicationInfo]){ 'System' }
                    elseif(!$found.Module -or $found.Source -like 'Microsoft.PowerShell.*'){ 'System' }
                    elseif($systemFolders.Where({ $found.Module.ModuleBase.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) }, 'First')){ 'System' }
                    else{ $found.Module.Name }
                $resolved[$CommandName] = $where
                $where
            }

            $builtIn = & $findBuiltIn
            $dependencyText = if($dependencyNames.Count){ "a module in RequiredModules or BuildDependencies.psd1 ($(@($dependencyNames | Select-Object -Unique) -join ', '))" }else{ 'a module in RequiredModules or BuildDependencies.psd1, which list none' }
            foreach($file in $read)
            {
                $path = & $relative $file.Item.File.FullName
                $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
                foreach($call in $file.Calls)
                {
                    $commandName = $call.GetCommandName()
                    $line = $call.Extent.StartLineNumber
                    if(!$commandName)
                    {
                        #& "Get-$Kind": a name built at runtime. A variable or a script block is left alone, as most are
                        #a script block the code holds rather than a command's name
                        $first = $call.CommandElements[0]
                        if($call.InvocationOperator -ne 'Unknown' -and $first -is [Management.Automation.Language.ExpandableStringExpressionAst] -and $seen.Add($first.Extent.Text))
                        {
                            & $newFinding $path $first.Extent.Text "Called at line $line by a name built at runtime, so it can't be checked. Make sure each name it can build is a command the module has"
                        }
                        continue
                    }
                    #A path to a script or program is the caller's to check, not a command's name
                    if($commandName -match '[/]|^\.|^[A-Za-z]:|^\\\\'){ continue }
                    #Module\Command names its module, which makes no difference to whether the command exists
                    $bare = $commandName -replace '^[^\\]+\\(?=[^\\]+$)', ''
                    if($defined.Contains($bare) -or $exported.ContainsKey($bare) -or $seen.Contains($bare)){ continue }
                    if($builtIn.Contains($bare)){ continue }
                    #Checked before it counts as seen, so a later call to it without the check is still listed
                    if(& $isGuarded $call $bare){ continue }
                    $null = $seen.Add($bare)
                    $where = & $resolve $bare
                    if($where -eq 'System'){ continue }
                    $reason = if($where)
                    {
                        "Called at line $line, and found in $where, which isn't in RequiredModules or BuildDependencies.psd1, so it may be missing where the module runs. Add $where to RequiredModules if the module needs it"
                    }elseif($bare -notmatch '-'){
                        #Not Verb-Noun, so most likely a program, such as one only some platforms have
                        "Called at line $line, but there's no program by that name on this machine's PATH, and the project doesn't define it. If it's a program the module needs, say so in its help, and check which platforms have it"
                    }else{
                        $text = "Called at line $line, but nothing provides it: the project doesn't define it, and it isn't part of PowerShell, a program on the PATH, or exported by $dependencyText"
                        if($unreadable.Count){ $text += ". Not checked against $($unreadable -join '; ')" }
                        "$text. Code brought in from elsewhere often calls a helper that stayed behind"
                    }
                    & $newFinding $path $bare $reason
                }
            }
        }
    }
    $findings = @($findings)
    Write-Verbose "${name}: $($findings.Count) findings"
    [PSCustomObject][ordered]@{
        Name     = $name
        Status   = $(if(!$findings.Count){ 'Clean' }elseif($name -in 'TestSize', 'Similar'){ 'Hints' }else{ 'Findings' })
        Findings = $findings
        Note     = $(if($name -eq 'Similar' -and $findings.Count){ $similarNote })
        Justified = $justified.ToArray()
    }
}

[PSCustomObject][ordered]@{
    ProjectPath = $ProjectPath
    Checks      = @($checks)
}
