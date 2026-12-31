#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '6.3.0' }
<#
    .SYNOPSIS
        Run Pester tests for a ModuleForge project with code coverage.

    .DESCRIPTION
        Locates the ModuleForge project root by walking up from the script's own directory,
        discovers test files, and runs Pester with code coverage enabled across all non-test
        function scripts.

        Test discovery:
          - source\functions, source\public and source\private are always discovered (the
            test-alongside-function convention - put a function's tests next to it), and so are
            source\classes, source\enums and source\validationClasses, where New-MFFunction puts a
            type's tests beside it.
          - If a root-level 'tests' folder exists (matched case-insensitively), it is ALSO
            discovered. This is an optional home for integration tests, or for anyone who prefers
            a separate tests folder.
          - Pass -TestPath to override discovery entirely with one or more explicit locations
            (useful for differentiating local vs CI test runs).

        Code coverage:
          - Measured against source\functions and source\private (the project's PowerShell logic).
            Deliberately excluded: classes, enums, validationClasses (Pester class coverage is
            unreliable, so their tests run but aren't measured) and bin, lib, resource (binaries
            and templates, not logic). The 'tests' folder is never added to coverage.
          - .Tests.ps1 and .Skip.ps1 files are always excluded from coverage measurement.
          - Additional filenames can be excluded via the ExcludeFromCoverage parameter.
          - Pass -SkipCodeCoverage to disable coverage entirely. Required on Constrained
            Language Mode systems, where Pester's coverage instrumentation cannot run.
          - The target is the project's coverageTarget setting, or 75 when it isn't set.
          - Coverage for each file is added to the result, as FileCoverage: each file's percent,
            the average, how many are below the fileCoverageTarget setting (75 when not set),
            the three least covered, and those at 0%. A file with no commands, such as one
            holding only a class or data, has nothing to measure. It's listed in
            NothingToMeasure, and left out of every figure, as it's tested through the code
            that uses it.

        Several processes at once:
          - With the project's pesterParallel setting on, or -Parallel, a run without coverage shares its test
            files between several PowerShell processes, one for each processor, up to 12. Each takes the next file that's
            free until there are none left. A run that measures coverage stays in one process.
          - Processes, not Pester's own Run.Parallel, whose threads share environment variables and PSScriptAnalyzer,
            so tests that use either break each other. Each process has its own, and its own temporary folder.
          - They share the project's folder. A test file that can't run beside others, such as one that writes to a
            fixed path, says so with Pester's own comment, #pester:no-parallel, and runs alone after the rest.
          - Files that only clash with each other, such as those that register a PSResourceGet repository, as every
            process shares the one list, can say #pester:no-parallel group=PSResourceGet, with any name. One process
            runs a group's files in turn, beside the rest, so nothing waits for them.
          - The result has what a normal run's has for the counts, and the failed and skipped tests. A file with no
            result, as its process ended early, is a failed test file, so nothing goes missing.

        Sets the working directory to the project root before invoking Pester so that
        test files using the existing get-location convention resolve paths correctly.

        Does not import or depend on ModuleForge. Safe to run in a clean CI environment.

    .EXAMPLE
        .\scripts\Invoke-MFPester.ps1

        Run all Pester tests with code coverage from a clean environment. Auto-detects a
        root 'tests' folder if present.

    .EXAMPLE
        .\scripts\Invoke-MFPester.ps1 -ExcludeFromCoverage 'Get-Something.ps1'

        Run all tests, excluding the named file from code coverage metrics.

    .EXAMPLE
        .\scripts\Invoke-MFPester.ps1 -SkipCodeCoverage

        Run all tests without code coverage. Use this on Constrained Language Mode systems.

    .EXAMPLE
        .\scripts\Invoke-MFPester.ps1 -TestPath '.\tests\Integration'

        Run only the tests under .\tests\Integration, overriding auto-detection.

    .EXAMPLE
        .\scripts\Invoke-MFPester.ps1 -AsJson

        Run all tests, and return a JSON summary: the counts, coverage in total and for each file, and each failed test
        with its file and the first line of its error. For a script or an AI assistant, which then needn't read Pester's output.

    .EXAMPLE
        .\scripts\Invoke-MFPester.ps1 -SkipCodeCoverage -Parallel

        Run all tests without coverage, shared between one process for each processor, up to 12.

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
PARAM(
    #Filenames (not full paths) to exclude from code coverage measurement
    [Parameter()]
    [string[]]$ExcludeFromCoverage = @(),
    #Pester output verbosity level
    [Parameter()]
    [ValidateSet('None','Normal','Detailed','Diagnostic')]
    [string]$Verbosity = 'Detailed',
    #Explicit test discovery location(s). Overrides the default source\functions + tests auto-detection
    [Parameter()]
    [string[]]$TestPath,
    #Skip code coverage entirely. Required on Constrained Language Mode systems where coverage instrumentation cannot run
    [Parameter()]
    [switch]$SkipCodeCoverage,
    #Where Pester writes its coverage report. coverage.xml in the current folder by default. Invoke-MFPreFlight gives a
    #temporary file, so a check leaves nothing in the project
    [Parameter()]
    [string]$CoveragePath,
    #The format of that report. JaCoCo by default, which most tools read. Cobertura is much quicker to write in a large
    #project, with the same figures, so Invoke-MFPreFlight asks for it, as nothing reads its report
    [Parameter()]
    [ValidateSet('JaCoCo','Cobertura')]
    [string]$CoverageFormat = 'JaCoCo',
    #Return a JSON summary, rather than Pester's result: the counts, coverage, and each failed or skipped test with its
    #file and error. Pester's own output is off, unless -Verbosity is given, so the JSON is all there is to read
    [Parameter()]
    [switch]$AsJson,
    #Share the test files between several PowerShell processes, one for each processor, or don't, with -Parallel:$false.
    #The project's pesterParallel setting by default, which is off. Only for a run without coverage
    [Parameter()]
    [switch]$Parallel,
    #The most processes to use at once. One for each processor by default, up to 12, as more were no quicker on a 12 core,
    #24 thread machine. Never more than there are files, or groups of files, to share
    [Parameter()]
    [ValidateRange(1,64)]
    [int]$ThrottleLimit = [Math]::Min([Environment]::ProcessorCount, 12),
    #Used by the script itself: the folder of a parallel run this process is one of the workers for
    [Parameter(DontShow)]
    [string]$WorkerFolder
)
#One of a parallel run's processes: takes the next test file nobody else has, runs it and saves its result, until none are left
if($WorkerFolder)
{
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    $work = Get-Content -LiteralPath (Join-Path $WorkerFolder 'work.json') -Raw | ConvertFrom-Json
    #Exactly the modules the run that started this one has
    foreach($module in @($work.Modules)){ Import-Module -Name $module -ErrorAction Stop }
    Set-Location -LiteralPath $work.Root
    #An error as text, as the real one can't leave this process
    $errorData = { param($ErrorRecord) foreach($record in @($ErrorRecord | Where-Object { $_ })){ [ordered]@{ Message = "$($record.Exception.Message)"; Stack = "$($record.ScriptStackTrace)" } } }
    $testData = {
        param($Test)
        $blocks = [System.Collections.Generic.List[object]]::new()
        for($block = $Test.Block; $block; $block = $block.Parent){ $blocks.Add([ordered]@{ Name = "$($block.ExpandedName)"; IsRoot = [bool]$block.IsRoot; Errors = @(& $errorData $block.ErrorRecord) }) }
        [ordered]@{ Name = "$($Test.ExpandedName)"; Path = "$($Test.ExpandedPath)"; File = "$($Test.ScriptBlock.File)"; Line = [int]$Test.ScriptBlock.StartPosition.StartLine; Errors = @(& $errorData $Test.ErrorRecord); Blocks = @($blocks) }
    }
    foreach($unit in @($work.Order))
    {
        #One file, or a group of files to run in turn, as they can't run beside each other
        $indexes = $unit -split ' '
        #Making a file that mustn't exist yet works for one process only, on every platform, so no two take the same tests
        try{ [IO.File]::Open((Join-Path $WorkerFolder "$($indexes[0]).taken"), [IO.FileMode]::CreateNew).Dispose() }catch [IO.IOException]{ continue }
        foreach($index in [int[]]$indexes)
        {
            $pesterConfig = New-PesterConfiguration -Hashtable @{
                Run = @{ PassThru = $true; Path = $work.Files[$index] }
                Output = @{ Verbosity = $work.Verbosity; RenderMode = $work.RenderMode }
            }
            #What the tests print is kept, to show in one piece once the file is finished, so files don't mix in the log
            $run = $null
            $lines = [System.Collections.Generic.List[string]]::new()
            $line = [Text.StringBuilder]::new()
            try{
                Invoke-Pester -Configuration $pesterConfig *>&1 | ForEach-Object {
                    if($_ -is [Pester.Run]){ $run = $_; return }
                    $data = if($_ -is [Management.Automation.InformationRecord]){ $_.MessageData }
                    $null = $line.Append($(if($data -is [Management.Automation.HostInformationMessage]){ $data.Message }elseif($_ -is [Management.Automation.WarningRecord]){ "WARNING: $_" }else{ "$_" }))
                    if(!$data.NoNewLine){ $lines.Add($line.ToString()); $null = $line.Clear() }
                }
                $crash = $null
            }catch{
                $crash = $_
            }
            if($line.Length){ $lines.Add($line.ToString()) }
            #Pester's own start and end lines, which would be there once for every file
            $output = @(($lines -join "`n") -split '\r?\n' | Where-Object { ($_ -replace '\x1b\[[0-9;]*m', '') -notmatch '^\s*(Pester v\d|Starting discovery in |Discovery found |Running tests( from \d+ files?)?\.|Tests completed in |Tests Passed: |$)' })
            $containers = @($run.Containers | Where-Object Result -eq 'Failed' | Where-Object { $_.ErrorRecord })
            $data = [ordered]@{
                Result = $(if($run){ "$($run.Result)" }else{ 'Failed' })
                Version = "$($run.Version)"
                Passed = [int]$run.PassedCount; Failed = [int]$run.FailedCount; Skipped = [int]$run.SkippedCount; Inconclusive = [int]$run.InconclusiveCount
                NotRun = [int]$run.NotRunCount; Total = [int]$run.TotalCount; FailedBlocks = [int]$run.FailedBlocksCount
                Ticks = $run.Duration.Ticks
                FailedTests = @($run.Failed | ForEach-Object { & $testData $_ })
                SkippedTests = @($run.Skipped | ForEach-Object { & $testData $_ })
                ContainerErrors = @(if($crash){ & $errorData $crash }elseif(!$run){ [ordered]@{ Message = 'Pester returned no result'; Stack = '' } }else{ $containers | ForEach-Object { & $errorData $_.ErrorRecord } })
                Output = $output
            }
            #Written under another name first, so it's never read half written
            $resultFile = Join-Path $WorkerFolder "$index.json"
            ConvertTo-Json -InputObject $data -Depth 8 -Compress | Set-Content -LiteralPath "$resultFile.part" -Encoding utf8
            Move-Item -LiteralPath "$resultFile.part" -Destination $resultFile
        }
    }
    return
}
if($AsJson -and !$PSBoundParameters.ContainsKey('Verbosity')){ $Verbosity = 'None' }

# Walk up from this script's directory to find moduleForgeConfig.xml
$searchPath = $PSScriptRoot
$root = $null
while($searchPath)
{
    if(Get-ChildItem -LiteralPath $searchPath -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq 'moduleForgeConfig.xml' })
    {
        $root = $searchPath
        break
    }
    $parent = Split-Path $searchPath -Parent
    if($parent -eq $searchPath){ break }
    $searchPath = $parent
}

if(-not $root)
{
    throw "Unable to locate 'moduleForgeConfig.xml' in '$PSScriptRoot' or any parent directory. Is this a ModuleForge project?"
}

Write-Verbose "Project root: $root"
#The coverage targets, from the project's settings, as the Pester workflows read them. 75 when they aren't set, as that's
#Pester's own default, which every project had before they were settings
$configFile = Get-ChildItem -LiteralPath $root -File | Where-Object { $_.Name -ieq 'moduleForgeConfig.xml' } | Select-Object -First 1
$config = try{ Import-Clixml -LiteralPath $configFile.FullName -ErrorAction Stop }catch{ Write-Verbose "Unable to read $($configFile.Name), so using the default coverage targets: $_"; $null }
$coverageTarget = if($null -ne $config.coverageTarget){ [int]$config.coverageTarget }else{ 75 }
$fileCoverageTarget = if($null -ne $config.fileCoverageTarget){ [int]$config.fileCoverageTarget }else{ 75 }
$rootFull = ([IO.Path]::GetFullPath("$root")).TrimEnd('\','/')
$relative = { param($Path) if("$Path"){ $full = [IO.Path]::GetFullPath("$Path"); if($full.StartsWith("$rootFull", [StringComparison]::OrdinalIgnoreCase)){ $full = $full.Substring($rootFull.Length).TrimStart('\','/') }; $full -replace '\\','/' } }
#Exported functions can be in source/functions, source/public or both
$functionsPaths = @('functions','public' | ForEach-Object { Join-Path $root 'source' $_ } | Where-Object { Test-Path $_ })

if($functionsPaths.Count -eq 0)
{
    throw "No source/functions or source/public folder found under: $root"
}

$privatePath = Join-Path $root 'source' 'private'

# Resolve test discovery path(s)
if($TestPath)
{
    Write-Verbose "Explicit TestPath supplied, overriding auto-detection"
    $runPaths = $TestPath
}
else
{
    $runPaths = @($functionsPaths)
    # source\private is always discovered too, so private tests can live alongside their function
    if(Test-Path $privatePath)
    {
        $runPaths += $privatePath
    }
    # The types' folders, where New-MFFunction puts a class, enum or validation attribute's tests beside it.
    # Matched case-insensitively, so a folder named differently on Linux is still found
    $typeFolders = @(Get-ChildItem -LiteralPath (Join-Path $root 'source') -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -in 'classes','enums','validationClasses' })
    foreach($typeFolder in $typeFolders)
    {
        Write-Verbose "Types folder found at: $($typeFolder.FullName) - adding to discovery"
        $runPaths += $typeFolder.FullName
    }
    # Case-insensitive probe for a root-level 'tests' folder (cross-platform safe)
    $testsFolder = Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq 'tests' } | Select-Object -First 1
    if($testsFolder)
    {
        Write-Verbose "Root 'tests' folder detected at: $($testsFolder.FullName) - adding to discovery"
        $runPaths += $testsFolder.FullName
    }
}
Write-Verbose "Test discovery paths: $($runPaths -join ', ')"

$pesterHashtable = @{
    Run    = @{Passthru = $true; Path = $runPaths}
    Output = @{Verbosity = $Verbosity}
}

if($SkipCodeCoverage)
{
    Write-Verbose 'SkipCodeCoverage set - code coverage disabled'
    $pesterHashtable.CodeCoverage = @{Enabled = $false}
}
else
{
    # Coverage spans source\functions and source\private (the project's PowerShell logic). Classes,
    # enums, validationClasses, bin, lib and resource are deliberately excluded - see header notes.
    $coverageFolders = @($functionsPaths)
    if(Test-Path $privatePath){ $coverageFolders += $privatePath }
    $coveragePaths = (Get-ChildItem $coverageFolders -Filter '*.ps1' -Recurse).Where{
        $_.Name -notmatch '\.Tests\.ps1$' -and
        $_.Name -notmatch '\.Skip\.ps1$' -and
        $_.Name -notin $ExcludeFromCoverage
    }.FullName
    Write-Verbose "Coverage files: $($coveragePaths.Count)"
    $pesterHashtable.CodeCoverage = @{Enabled = $true; Path = $coveragePaths; CoveragePercentTarget = $coverageTarget; OutputFormat = $CoverageFormat}
    if($CoveragePath){ $pesterHashtable.CodeCoverage.OutputPath = $CoveragePath }
}

$pesterConfig = New-PesterConfiguration -hashtable $pesterHashtable

#Runs each test file in one of several processes, and puts their results together as one run
$invokeParallel = {
    param([string[]]$Files, [int]$Limit)
    $started = [Diagnostics.Stopwatch]::StartNew()
    $runFolder = Join-Path ([IO.Path]::GetTempPath()) "mfPester-$PID-$([IO.Path]::GetRandomFileName().Replace('.', ''))"
    $null = New-Item -ItemType Directory -Path $runFolder
    $workers = [System.Collections.Generic.List[object]]::new()
    $results = @{}
    #Pester as this session has it, and in a workflow the exact versions its install step chose
    if(!(Get-Module -Name Pester)){ Import-Module -Name Pester -MinimumVersion 6.3.0 -ErrorAction Stop }
    $pester = Get-Module -Name Pester | Select-Object -First 1
    $modules = @(@(Join-Path $pester.ModuleBase 'Pester.psd1') + @("$env:MF_TEST_MODULES" -split ';' | Where-Object { $_ } | ForEach-Object {
        $moduleName = ($_ -split '=', 2)[0]
        $loaded = Get-Module -Name $moduleName | Select-Object -First 1
        if($moduleName -ne 'Pester' -and $loaded){ $manifest = Join-Path $loaded.ModuleBase "$moduleName.psd1"; if(Test-Path -LiteralPath $manifest){ $manifest } }
    }))
    #What each process takes at a time: one file, or every file of a group, as the numbers of the files
    $units = foreach($set in 0..($Files.Count - 1) | ForEach-Object {
            $comment = Select-String -LiteralPath $Files[$_] -Pattern '^\s*#\s*pester:no-parallel\b(?:\s+group=(\S+))?' | Select-Object -First 1
            $group = if($comment){ $comment.Matches[0].Groups[1].Value }
            [PSCustomObject]@{ Index = $_; Length = (Get-Item -LiteralPath $Files[$_]).Length; Alone = [bool]$comment -and !$group; Unit = $(if($group){ "group $group" }else{ $_ }) }
        } | Group-Object -Property Unit)
    {
        [PSCustomObject]@{ Indexes = $set.Group.Index -join ' '; Length = ($set.Group | Measure-Object -Property Length -Sum).Sum; Alone = $set.Group[0].Alone }
    }
    #The largest first, as they tend to take the longest, and one started last would be waited for alone
    $units = @($units | Sort-Object -Property Length -Descending -Stable)
    $alone = @($units | Where-Object Alone | ForEach-Object Indexes)
    $together = @($units | Where-Object { !$_.Alone } | ForEach-Object Indexes)
    $show = { param([string[]]$Lines) if($Verbosity -ne 'None'){ foreach($text in $Lines){ Write-Host $text } } }
    $totals = @{ Passed = 0; Failed = 0; Skipped = 0; Inconclusive = 0; NotRun = 0; Total = 0; FailedBlocks = 0 }
    #A file's output, as soon as its result is there
    $collect = {
        foreach($found in Get-ChildItem -LiteralPath $runFolder -Filter '*.json' -File | Where-Object { $_.BaseName -match '^\d+$' -and !$results.ContainsKey([int]$_.BaseName) } | Sort-Object LastWriteTimeUtc)
        {
            $data = Get-Content -LiteralPath $found.FullName -Raw | ConvertFrom-Json
            $results[[int]$found.BaseName] = $data
            & $show @($data.Output)
        }
    }
    $folderNumber = 0
    try{
        $first = [Math]::Min($Limit, [Math]::Max($together.Count, 1))
        & $show @("Running tests from $($Files.Count) files, in $first processes$(if($alone){ ", then $($alone.Count) on their own" })", '')
        foreach($phase in @{ Order = $together; Count = $first }, @{ Order = $alone; Count = 1 })
        {
            if(!$phase.Order.Count){ continue }
            [ordered]@{
                Root = "$root"; Files = $Files; Order = @($phase.Order); Modules = $modules; Verbosity = $Verbosity
                #Colour as this session would have it, as a process with no console of its own can't tell
                RenderMode = $(if($env:NO_COLOR -or $PSStyle.OutputRendering -eq 'PlainText' -or !($Host.UI.SupportsVirtualTerminal -or $env:GITHUB_ACTIONS -or $env:TF_BUILD)){ 'Plaintext' }else{ 'Ansi' })
            } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $runFolder 'work.json') -Encoding utf8
            $current = foreach($number in 1..$phase.Count)
            {
                $folderNumber++
                $temporary = (New-Item -ItemType Directory -Path (Join-Path $runFolder "t$folderNumber")).FullName
                $startInfo = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME $(if($IsWindows){ 'pwsh.exe' }else{ 'pwsh' })))
                foreach($argument in '-NoProfile', '-File', $PSCommandPath, '-WorkerFolder', $runFolder){ $startInfo.ArgumentList.Add($argument) }
                $startInfo.UseShellExecute = $false
                $startInfo.CreateNoWindow = $true
                $startInfo.WorkingDirectory = "$root"
                $startInfo.RedirectStandardInput = $true
                $startInfo.RedirectStandardOutput = $true
                $startInfo.RedirectStandardError = $true
                #Its own temporary folder, as some tests count what's in it
                foreach($name in 'TEMP', 'TMP', 'TMPDIR'){ $startInfo.Environment[$name] = $temporary }
                $process = [Diagnostics.Process]::Start($startInfo)
                $worker = [PSCustomObject]@{ Process = $process; Output = $process.StandardOutput.ReadToEndAsync(); Errors = $process.StandardError.ReadToEndAsync() }
                $workers.Add($worker)
                #Closed, so a test that asks a question fails rather than waiting for an answer
                $process.StandardInput.Close()
                $worker
            }
            while(@($current | Where-Object { !$_.Process.HasExited }).Count){ & $collect; Start-Sleep -Milliseconds 200 }
            & $collect
        }
        #What a process that ended early last said, for the files it left without a result
        $ended = @($workers | Where-Object { $_.Process.ExitCode -ne 0 } | ForEach-Object {
            $last = @("$($_.Errors.Result)`n$($_.Output.Result)" -split '\r?\n' | ForEach-Object { ($_ -replace '\x1b\[[0-9;]*m', '').Trim() } | Where-Object { $_ } | Select-Object -Last 3) -join ' '
            "exit code $($_.Process.ExitCode)$(if($last){ ", $last" })"
        })
    }finally{
        #Stopped with Ctrl+C, the processes are ended too, rather than left running tests
        foreach($worker in $workers){ if(!$worker.Process.HasExited){ $worker.Process.Kill($true); $worker.Process.WaitForExit() }; $worker.Process.Dispose() }
        #What the tests left in their temporary folders goes too. A file still held open isn't worth failing for
        Remove-Item -LiteralPath $runFolder -Recurse -Force -ErrorAction SilentlyContinue
    }

    #The same names a Pester run has, for what reads one: this script, Invoke-MFPreFlight and the workflows
    $errorObject = { param($Errors) foreach($item in @($Errors | Where-Object { $_ })){ [PSCustomObject]@{ Exception = [PSCustomObject]@{ Message = $item.Message }; ScriptStackTrace = $item.Stack } } }
    $testObject = {
        param($Data)
        $block = $null
        $blocks = @($Data.Blocks | Where-Object { $_ })
        [array]::Reverse($blocks)
        foreach($item in $blocks){ $block = [PSCustomObject]@{ ExpandedName = $item.Name; IsRoot = $item.IsRoot; ErrorRecord = @(& $errorObject $item.Errors); Parent = $block } }
        [PSCustomObject]@{ ExpandedName = $Data.Name; ExpandedPath = $Data.Path; ErrorRecord = @(& $errorObject $Data.Errors); Block = $block; ScriptBlock = [PSCustomObject]@{ File = $Data.File; StartPosition = [PSCustomObject]@{ StartLine = $Data.Line } } }
    }
    $containers = [System.Collections.Generic.List[object]]::new()
    $failedTests = [System.Collections.Generic.List[object]]::new()
    $skippedTests = [System.Collections.Generic.List[object]]::new()
    foreach($index in 0..($Files.Count - 1))
    {
        $data = $results[$index]
        if(!$data)
        {
            $message = "No result, as the process running it ended early$(if($ended){ ": $($ended -join '. ')" })"
            & $show @("[-] $($Files[$index])", "  $message")
            $data = [PSCustomObject]@{ Result = 'Failed'; Ticks = 0; ContainerErrors = @([PSCustomObject]@{ Message = $message; Stack = '' }) }
        }
        foreach($name in @($totals.Keys)){ $totals[$name] += [int]$data.$name }
        foreach($test in @($data.FailedTests | Where-Object { $_ })){ $failedTests.Add((& $testObject $test)) }
        foreach($test in @($data.SkippedTests | Where-Object { $_ })){ $skippedTests.Add((& $testObject $test)) }
        $containers.Add([PSCustomObject]@{ Item = Get-Item -LiteralPath $Files[$index]; Type = 'File'; Result = $data.Result; ErrorRecord = @(& $errorObject $data.ContainerErrors); Duration = [TimeSpan]::FromTicks([long]$data.Ticks); PassedCount = [int]$data.Passed; FailedCount = [int]$data.Failed; SkippedCount = [int]$data.Skipped; TotalCount = [int]$data.Total })
    }
    $failedContainers = @($containers | Where-Object { $_.ErrorRecord.Count })
    & $show @('', "Tests completed in $([math]::Round($started.Elapsed.TotalSeconds, 1))s", "Tests Passed: $($totals.Passed), Failed: $($totals.Failed), Skipped: $($totals.Skipped), Inconclusive: $($totals.Inconclusive), NotRun: $($totals.NotRun)$(if($failedContainers){ ", test files that failed: $($failedContainers.Count)" })")
    [PSCustomObject]@{
        PSTypeName = 'ModuleForge.PesterRun'
        Result = $(if(@($containers | Where-Object Result -eq 'Failed').Count){ 'Failed' }else{ 'Passed' })
        PassedCount = $totals.Passed; FailedCount = $totals.Failed; SkippedCount = $totals.Skipped; InconclusiveCount = $totals.Inconclusive; NotRunCount = $totals.NotRun; TotalCount = $totals.Total
        FailedBlocksCount = $totals.FailedBlocks; FailedContainersCount = $failedContainers.Count
        Failed = @($failedTests); Skipped = @($skippedTests); Containers = @($containers); FailedContainers = $failedContainers
        CodeCoverage = $null
        Duration = $started.Elapsed
        Version = "$($pester.Version)"
        Processes = $first
    }
}

$previousLocation = Get-Location
try
{
    Set-Location $root
    #One process for a run with coverage, one test file or one processor, as sharing would only add to it
    $useParallel = if($PSBoundParameters.ContainsKey('Parallel')){ [bool]$Parallel }else{ $config.pesterParallel -eq $true }
    $testFiles = @(if($useParallel -and $SkipCodeCoverage){ Get-ChildItem -Path $runPaths -Filter '*.Tests.ps1' -Recurse -File | ForEach-Object FullName | Select-Object -Unique })
    if($Parallel -and !$SkipCodeCoverage){ Write-Warning 'Measuring coverage, so running in one process. -Parallel needs -SkipCodeCoverage' }
    $run = if($testFiles.Count -gt 1 -and $ThrottleLimit -gt 1)
    {
        & $invokeParallel $testFiles $ThrottleLimit
    }else{
        Invoke-Pester -Configuration $pesterConfig
    }

    #Never rounded up to 100, as that would say everything was run
    $roundPercent = { param([double]$Percent) if($Percent -lt 100){ [math]::Min(99.9, [math]::Round($Percent, 1)) }else{ 100 } }
    #Coverage for each file, from the commands Pester ran and missed, so there's no second run. A file with no commands,
    #such as one holding only a class or data, has nothing to measure: it's listed apart, and left out of every figure,
    #as it's tested through the code that uses it. A file with commands and none run is at 0%, and counts
    if($run.CodeCoverage -and $coveragePaths)
    {
        $counts = @{}
        foreach($command in @($run.CodeCoverage.CommandsExecuted)){ if(!$counts[$command.File]){ $counts[$command.File] = @{ Hit = 0; Missed = 0 } }; $counts[$command.File].Hit++ }
        foreach($command in @($run.CodeCoverage.CommandsMissed)){ if(!$counts[$command.File]){ $counts[$command.File] = @{ Hit = 0; Missed = 0 } }; $counts[$command.File].Missed++ }
        $measured = [Collections.Generic.List[object]]::new()
        $nothingToMeasure = [Collections.Generic.List[string]]::new()
        foreach($path in @($coveragePaths))
        {
            $count = $counts[$path]
            if(!$count){ $nothingToMeasure.Add((& $relative $path)); continue }
            $commands = $count.Hit + $count.Missed
            $measured.Add([PSCustomObject][ordered]@{ File = & $relative $path; Commands = $commands; Executed = $count.Hit; Percent = & $roundPercent (100 * $count.Hit / $commands) })
        }
        $byPercent = @($measured | Sort-Object -Property Percent, File)
        $fileCoverage = [PSCustomObject][ordered]@{
            Target           = $fileCoverageTarget
            Average          = $(if($byPercent){ & $roundPercent ($byPercent | Measure-Object -Property Percent -Average).Average })
            BelowTarget      = @($byPercent | Where-Object Percent -lt $fileCoverageTarget).Count
            ZeroCoverage     = @($byPercent | Where-Object Percent -eq 0 | ForEach-Object File)
            LeastCovered     = @($byPercent | Select-Object -First 3)
            Files            = $byPercent
            NothingToMeasure = @($nothingToMeasure | Sort-Object)
        }
        $run | Add-Member -NotePropertyName 'FileCoverage' -NotePropertyValue $fileCoverage -Force
    }
    if(!$AsJson){ return $run }

    #A summary to read without Pester's objects: each failed test with its file and the first line of its error, as the
    #pull request comment shows them. Paths are from the project root
    $firstLine = { param($ErrorRecord) if($ErrorRecord){ @("$(@($ErrorRecord)[0].Exception.Message)" -split '\r?\n' | Where-Object { $_.Trim() })[0] } }
    #A test's name with the blocks it's in, and its error, or its setup's, as a test whose BeforeAll failed has none of its own
    $testName = { param($Test) $names = [System.Collections.Generic.List[string]]::new(); $block = $Test.Block; while($block -and !$block.IsRoot){ $names.Insert(0, "$($block.ExpandedName)"); $block = $block.Parent }; $names.Add("$($Test.ExpandedName)"); $names -join " $([char]0x203A) " }
    $testError = { param($Test) $message = & $firstLine $Test.ErrorRecord; $block = $Test.Block; while(!$message -and $block){ $message = & $firstLine $block.ErrorRecord; $block = $block.Parent }; if($message){ $message }else{ 'Didn''t run, as its setup failed' } }
    $summary = [ordered]@{
        Result           = "$($run.Result)"
        Passed           = [int]$run.PassedCount
        Failed           = [int]$run.FailedCount
        Skipped          = [int]$run.SkippedCount
        NotRun           = [int]$run.NotRunCount
        FailedContainers = [int]$run.FailedContainersCount
        Duration         = "$($run.Duration)"
        Coverage         = $(if($run.CodeCoverage){ & $roundPercent $run.CodeCoverage.CoveragePercent })
        CoverageTarget   = $(if($run.CodeCoverage){ $coverageTarget })
        FileCoverage     = $run.FileCoverage
        FailedTests      = @($run.Failed | ForEach-Object { [ordered]@{ Name = & $testName $_; File = & $relative $_.ScriptBlock.File; Error = & $testError $_ } })
        FailedFiles      = @($run.Containers | Where-Object Result -eq 'Failed' | ForEach-Object { [ordered]@{ File = & $relative $(if($_.Item.FullName){ $_.Item.FullName }else{ $_.Item }); Error = & $firstLine $_.ErrorRecord } })
        SkippedTests     = @($run.Skipped | ForEach-Object { [ordered]@{ Name = & $testName $_; File = & $relative $_.ScriptBlock.File } })
    }
    #Characters outside ASCII, such as the arrow between a test's blocks, are escaped, so the JSON reads the same whatever
    #the console's code page
    [regex]::Replace(($summary | ConvertTo-Json -Depth 5), '[^\x00-\x7F]', { param($match) '\u{0:x4}' -f [int][char]$match.Value })
}
finally
{
    Set-Location $previousLocation
}
