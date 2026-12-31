function Invoke-MFPreFlight
{
    <#
        .SYNOPSIS
            Runs the checks a pull request and a release will, locally, before you open the pull request.

        .DESCRIPTION
            Runs each check the project's pipelines run, from anywhere inside the project, and reports them together:
              Git            only in a project with no git history to read, as a new one often is: a Warning that says
                             whether git, the repository or a first commit is missing, and what to do. Without a
                             repository, Commits, Exceptions, NextRelease and ReleaseNotes are Skipped, and the other
                             checks still run
              ModuleForge    the ModuleForge doing the build, against the version BuildDependencies.psd1 pins for CI.
                             A Warning when CI would build with a different one, such as a prerelease the pin doesn't
                             allow, as PSResourceGet reads it: a range needs prerelease = 'true' to install prereleases.
                             Also against the newest on the PowerShell Gallery: a Warning when it's behind, with the
                             Update-PSResource command to catch up. Ahead, as a build from source is, is fine. An
                             unreachable gallery is noted in the Summary, and gives up after 10 seconds
              Templates      whether the workflows, scripts and Project Rules files are current, as Get-MFProjectTemplate
                             reports. A Warning when any are outdated or missing, or when a workflow, changed ones
                             included, calls a script that isn't there. The Detail names the script and what calls it
              Commits        the branch's commits, since it left the default branch, or since the last release on the
                             default branch. A Warning for a subject with no prefix, or one the project doesn't know, as
                             it's left out of the release notes. A subject over 120 characters is noted in the Detail, as
                             it reads poorly as a line in the notes, without changing the status
              Tests          the project's own scripts/Invoke-MFPester.ps1, with code coverage, as the Pester pipeline runs it.
                             The Detail gives each failed test's file and line, its name, and its error, with the Expected
                             and But was lines under it, then each test file that failed outside a test.
                             Skipped in a project with no tests yet. A file at 0% that's still as New-MFFunction made
                             it is named as not written yet, as that's why nothing in it ran.
                             The Summary gives coverage against the coverageTarget setting, the average for each file,
                             how many are below fileCoverageTarget, and the three least covered. The Detail lists the
                             files below it, and those with nothing to measure. Failing tests, and coverage below a
                             target, are Failed where the project's settings say they fail the Pester check, and a
                             Warning where they don't, so the step predicts the pull request's result.
                             -TestScope Changed runs only the tests for the files changed since the branch left the
                             default branch, without coverage: a quicker check while you work, but the full run is the one
                             that counts, as a test that only uses a changed function through another isn't found.
                             -TestScope Affected finds those too: the tests for every source file that uses a changed one,
                             directly or through others, from Get-MFDependencyTree's reading of the source. It runs every
                             test, with coverage, and checks every file against the Project Rules, when a file any test
                             could depend on has changed: scripts/, PSScriptAnalyzer/, the settings, or what the tests
                             share under tests/. The Tests summary then says which
                             -SkipCodeCoverage runs every test without measuring coverage, which is quicker, most of all
                             with the project's pesterParallel setting on, which shares the test files between several
                             processes when there's no coverage to measure
              Lint           PSScriptAnalyzer, with the settings of the lint pipeline. The Detail gives the commonest
                             rules, then each finding's file and line, up to 50, and when there are more, the file that
                             holds them all. Findings are advisory, as there, unless the project's lintMustPass setting
                             is on, when they're Failed
              ProjectRules   the project's own scripts/Invoke-MFProjectRules.ps1. The Detail gives each rule set, with
                             the file and line of its first 20 findings, and when a set has more, the file that holds
                             every finding, so they can be read without running the rules again. Findings are
                             advisory, as there, except in the sets the project's projectRulesMustPass setting names,
                             such as SecretsScan: one of those that isn't clean, or didn't run, is Failed, as the
                             pipeline's check is.
                             -TestScope Changed or Affected checks only the files changed, source or tests, as each rule looks at
                             one file at a time. The Project Rules pipeline still checks every file
              Exceptions     the project's own scripts/Get-MFRuleException.ps1: the exceptions the work makes to the
                             checks since the branch left the default branch, or on it, since the last release, uncommitted
                             work included. New or changed suppressions with their Justification, tests newly skipped, and
                             checks loosened, such as a coverage target lowered or a rule set removed. Also a feed in
                             BuildRepositories.psd1 given a token or a new address, and edits to ModuleForge's own workflows
                             and scripts, but not what an update changed in them. The Detail lists each. Findings, never
                             Failed, as each is a decision for a person to check, not a fault
              Audit          the project's own scripts/Invoke-MFModuleAudit.ps1: files under source the build leaves out,
                             files with no test, private functions nothing calls, commands the code calls that nothing
                             provides, and names that clash, such as a function defined twice. The Detail gives each check, with its first 20 findings, and when a check has
                             more, the file that holds them all. Findings, never Failed, as each is for a person to
                             decide on. Tests at least 5 times as long as the code they test, and code repeated across
                             functions, are hints in the summary, which never change the status. For repeated code,
                             the Detail's Note says what to do, and Justified lists what the code says is on purpose
              Build          a local build with Invoke-MFBuildPreRelease, as 0.0.0-zprevNNN, never a version a release has.
                             It's made in a temporary folder and removed at the end, so build/ is left as it was. Run
                             Invoke-MFBuildPreRelease for one to keep
                             Skipped in a project with nothing under source to build yet
              BuildTest      the tests in buildTest/ against that build, as Build Test runs them against a release
              NextRelease    the Release choice to make in Build and Release, from the changes since the last stable
                             release: New Prerelease Series: major for a breaking change, minor for a new feature, or
                             Next Prerelease, when the series is already at that level, or the changes need neither.
                             A Warning when the remote has a newer version tag than this copy of the repository, as the
                             choice is worked out from the tags here. git fetch --tags brings them. An unreachable
                             remote isn't mentioned, and gives up after 10 seconds
              ReleaseNotes   the next release's notes, with the title Build and Release gives them

            Each check except ReleaseNotes runs in a new PowerShell process, so tests, classes and earlier imports can't
            change the result, and your session is left as it was. -Skip leaves checks out. While a check runs, the
            progress bar shows what it's on and how long it's taken, such as the test files Pester has finished.

            A run in which no check failed is remembered, in the repository's .git folder. The next run doesn't repeat the Tests,
            Lint, ProjectRules, Audit, Build and BuildTest checks when no file has changed since, committed or not: it gives
            their results again, and says when they're from. The other checks read the history, the remote or the gallery, so
            they always run. -Force runs everything, such as after updating a module the tests use. A run with -SkipCodeCoverage
            isn't used for one that measures coverage, which runs the tests again.
            -TestScope Affected -Since LastPass tests only what has changed since that run, and what uses it. -Since also takes a
            commit, branch or tag.

            Without -Snapshot, the checks read the project as they go, so it mustn't be edited, stashed or switched to
            another branch until they end. -Snapshot checks a copy instead: a git worktree at the project's commit, with
            the work not yet committed copied in, under <temp>/ModuleForge/snapshots/. The project can then be changed while
            the checks run. It isn't quicker, it only removes the wait. A Snapshot result comes first, saying what was
            checked: the commit, the branch, and the files copied and removed. Paths in the results are the project's, not
            the copy's. The copy is removed when the checks end, the build with it. When git can't make one, the Snapshot
            result Fails and nothing is checked: -Snapshot never checks the project itself instead.
            A run that's killed can't remove its copy. The next run with -Snapshot removes it, and -RemoveSnapshots does so
            without running any checks.

            Returns one result for each check, as it finishes: its Status (Passed, Failed, Findings, Warning or Skipped), its
            Duration, a Summary, and the Detail, such as the tests that failed, the commits to look at, or the release notes.
            Suggestion is what to run or change next, such as Update-MFProjectTemplate for outdated templates, and is empty
            where that's a judgement, as for most findings.
            -FailOnError then stops with an error when any check Failed, for a git hook or a script to act on.
            -AsJson returns every result together as one JSON array, with the Detail in full, for a script or an AI
            assistant, before -FailOnError stops.

        .EXAMPLE
            Invoke-MFPreFlight

            #### DESCRIPTION
            Every check, for the project in the current folder.

            #### OUTPUT
            Step         Status   Duration Summary
            ----         ------   -------- -------
            ModuleForge  Passed   00:00:00 1.5.0, in BuildDependencies.psd1's [1.5.0, 2.0.0) pin for CI. PSGallery has nothing newer
            Templates    Passed   00:00:01 14 current, 1 changed by you
            Commits      Warning  00:00:00 1 of 3 commits since it left main would be left out of the release notes, with no prefix this project knows
            Tests        Passed   00:00:41 37 passed, 0 failed, coverage 97% against 75%. Files average 96%, 0 below 75%, least covered source/private/Get-Thing.ps1 88%, source/public/Set-Thing.ps1 92%, source/public/Get-Other.ps1 95%
            Lint         Findings 00:00:06 0 errors, 3 warnings, 1 information, in 12 files
            ProjectRules Passed   00:00:07 ArrayAddition Clean, HelpExamples Clean
            Exceptions   Passed   00:00:01 No new suppressions, skipped tests or loosened checks since it left main
            Audit        Findings 00:00:01 1 file with no test
            Build        Passed   00:00:04 0.0.0-zprev004
            BuildTest    Passed   00:00:03 27 passed, 0 failed, against 0.0.0-zprev004
            NextRelease  Passed   00:00:01 Next Prerelease, carrying on v1.2.0-prev003, then Promote to Stable once it's tested and nothing else is coming for the series. 2 new features since v1.1.0
            ReleaseNotes Passed   00:00:00 Prerelease Change Log since v1.2.0-prev003: 4 entries

        .EXAMPLE
            Invoke-MFPreFlight -TestScope Changed -Skip Build,BuildTest

            #### DESCRIPTION
            A quicker check while you work: only the tests for what the branch has changed, and no build.

            #### OUTPUT
            Step         Status   Duration Summary
            ----         ------   -------- -------
            ...
            Tests        Passed   00:00:05 12 passed, 0 failed, from 2 test files for the 3 files changed since it left main. Only these, so no coverage
            ...

        .EXAMPLE
            Invoke-MFPreFlight -TestScope Affected -Skip Build,BuildTest

            #### DESCRIPTION
            As quick, but also the tests for everything that uses what's changed, such as Get-Report's when Get-Thing, which
            it calls, has changed. Most of the full run's confidence, in a fraction of its time.

            #### OUTPUT
            Step         Status   Duration Summary
            ----         ------   -------- -------
            ...
            Tests        Passed   00:00:09 31 passed, 0 failed, from 5 test files for the 3 files changed since it left main, and 4 files that use them. Only these, so no coverage
            ...

        .EXAMPLE
            Invoke-MFPreFlight -TestScope Affected -Skip Build,BuildTest -AsJson

            #### DESCRIPTION
            The quick check, as JSON, for an AI assistant: each check's Status, Summary and full Detail, such as the
            names of the tests that failed, without a table cutting anything off.

            #### OUTPUT
            [
              {
                "Step": "Tests",
                "Status": "Failed",
                "Duration": "00:00:09",
                "Summary": "30 passed, 1 failed, from 5 test files for the 3 files changed since it left main...",
                "Detail": [ "source/public/Get-Report.Tests.ps1:12 Get-Report.Should total each line: Expected 3, but got 2." ]
              },
              ...
            ]

        .EXAMPLE
            Invoke-MFPreFlight -TestScope Affected -Since LastPass

            #### DESCRIPTION
            After a small fix to work that has already passed: the tests for what has changed since that run, and what uses it.

            #### OUTPUT
            Step         Status   Duration Summary
            ----         ------   -------- -------
            ...
            Tests        Passed   00:00:04 6 passed, 0 failed, from 1 test files for the 1 files changed since the last pass, at 2026-12-25 14:02. Only these, so no coverage
            ...

        .EXAMPLE
            Invoke-MFPreFlight -SkipCodeCoverage

            #### DESCRIPTION
            Every check and every test, without measuring coverage, for a quicker answer while working. Leave
            -SkipCodeCoverage out before a pull request.

            #### OUTPUT
            Step         Status   Duration Summary
            ----         ------   -------- -------
            ...
            Tests        Passed   00:01:49 3962 passed, 0 failed. Coverage wasn't measured, so run it without -SkipCodeCoverage before a pull request
            ...

        .EXAMPLE
            Invoke-MFPreFlight -Snapshot -AsJson

            #### DESCRIPTION
            Every check, against a copy of the project as it stands now, so it can be edited while the checks run, such as
            by an AI assistant that started them in the background.

            #### OUTPUT
            [
              {
                "Step": "Snapshot",
                "Status": "Passed",
                "Duration": "00:00:01",
                "Summary": "Checking a snapshot of 8f4a4c4 on feat/thing, with 2 uncommitted files copied and 0 removed. The project can be changed while the checks run",
                "Detail": [ "Copied: source/functions/Get-Thing.ps1", "Copied: source/functions/Get-Thing.Tests.ps1" ]
              },
              ...
            ]

        .EXAMPLE
            Invoke-MFPreFlight -RemoveSnapshots

            #### DESCRIPTION
            Removes the snapshots of runs that ended without removing them, such as one that was killed, and runs no checks.

            #### OUTPUT
            Step     Status Duration Summary
            ----     ------ -------- -------
            Snapshot Passed 00:00:01 Removed 1 snapshot left by a run that ended, and left 0 whose run is still going

        .EXAMPLE
            (Invoke-MFPreFlight -Skip Tests,Lint -ReleaseNotes Stable | Where-Object Step -eq 'ReleaseNotes').Detail

            #### DESCRIPTION
            The notes a Promote to Stable would give now, after checking the build.

            #### OUTPUT
            # Complete Series Change Log
            _Everything since v1.1.0, the last stable release._

            ## New Features
            ...

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Skip', Justification='Used inside .Where({ }), which the rule doesn''t look in')]
    [OutputType([PSCustomObject])]
    PARAM(
        #Root path of the module. Searches upward from the current working directory if not supplied
        [Parameter()]
        [alias('Path')]
        [string]$ModulePath,
        #Checks to leave out
        [Parameter()]
        [ValidateSet('ModuleForge','Templates','Commits','Tests','Lint','ProjectRules','Exceptions','Audit','Build','BuildTest','NextRelease','ReleaseNotes')]
        [string[]]$Skip,
        #The release notes to preview: a prerelease's, since the last release, or a stable release's, since the last stable one
        [Parameter()]
        [ValidateSet('Prerelease','Stable')]
        [string]$ReleaseNotes = 'Prerelease',
        #The tests to run: All, as the Pester pipeline runs them, or Changed, only those for the files changed since the
        #branch left the default branch, or on it, since the last release, for a quicker check while you work. Affected adds
        #the tests for every file that uses a changed one. Both also limit Project Rules to the files changed
        [Parameter()]
        [ValidateSet('All','Changed','Affected')]
        [string]$TestScope = 'All',
        #What -TestScope Changed and Affected compare with, instead of where the branch began: LastPass, the last run in which
        #no check failed, or a commit, branch or tag
        [Parameter()]
        [string]$Since,
        #Run every test without measuring coverage, which is quicker, for a check while you work. -TestScope Changed and Affected
        #never measure it
        [Parameter()]
        [switch]$SkipCodeCoverage,
        #Run every check, though the last pass was of the same files
        [Parameter()]
        [switch]$Force,
        #Stop with an error, after reporting every check, when any check Failed, for a git hook or a script to act on
        [switch]$FailOnError,
        #Return every result together as one JSON array, with the Detail in full, for a script or an AI assistant to read
        [switch]$AsJson,
        #Check a copy of the project, a git worktree with the uncommitted work copied in, so the project can be changed
        #while the checks run
        [switch]$Snapshot,
        #Remove the snapshots of runs that ended without removing them, and run no checks
        [switch]$RemoveSnapshots,
        #Name of the ModuleForge config file
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="

        #This ModuleForge, so the build in a new process uses the same one
        $moduleForge = $MyInvocation.MyCommand.Module
        $moduleForgeImport = if($moduleForge){ Join-Path -Path $moduleForge.ModuleBase -ChildPath 'ModuleForge.psd1' }else{ 'ModuleForge' }
        $moduleForgeVersion = if($moduleForge)
        {
            $prerelease = $moduleForge.PrivateData.PSData.Prerelease
            "$($moduleForge.Version)$(if($prerelease){ "-$prerelease" })"
        }

        #Run in the Tests and BuildTest checks' new processes: a line for each failed test, as Lint gives each finding, with
        #where it is, its name, and why: the error's first line, and the Expected and But was lines Pester puts under it.
        #A test with no error of its own gets the error of the setup that failed. Then each test file that failed outside a test,
        #from Pester's FailedContainers, as the CI comment lists them: a file whose only failures are its tests is listed by them
        $failedTestLines = @'
$failedTestLines = {
    param($Run)
    $relative = { param($Path) if("$Path"){ [IO.Path]::GetRelativePath($PWD.ProviderPath, "$Path").Replace('\', '/') } }
    $errorText = { param($ErrorRecord) if($ErrorRecord){ $messageLines = @("$(@($ErrorRecord)[0].Exception.Message)" -split '\r?\n' | Where-Object { $_.Trim() }); @(@($messageLines | Select-Object -First 1) + @($messageLines | Select-Object -Skip 1 | Where-Object { $_ -match '^\s*(Expected|But was|Actual):' } | Select-Object -First 3) | ForEach-Object { $_.Trim() }) -join ' | ' } }
    foreach($test in $Run.Failed)
    {
        $message = & $errorText $test.ErrorRecord
        $block = $test.Block
        while(!$message -and $block){ $message = & $errorText $block.ErrorRecord; $block = $block.Parent }
        $at = & $relative $test.ScriptBlock.File
        if($test.ScriptBlock.StartPosition.StartLine){ $at += ":$($test.ScriptBlock.StartPosition.StartLine)" }
        '{0} {1}: {2}' -f $at, $test.ExpandedPath, $(if($message){ $message }else{ 'Didn''t run, as its setup failed' })
    }
    foreach($container in @($Run.FailedContainers))
    {
        $file = if($container.Item.FullName){ $container.Item.FullName }else{ $container.Item }
        'Test file that didn''t run: {0}: {1}' -f (& $relative $file), (& $errorText $container.ErrorRecord)
    }
}
'@

        $newResult = {
            param([string]$Step, [string]$Status, [string]$Summary, $Detail, $Suggestion)
            $item = [PSCustomObject]@{ Step = $Step; Status = $Status; Duration = $null; Summary = $Summary; Detail = $Detail; Suggestion = $Suggestion }
            Add-MFDefaultProperty -InputObject $item -Property 'Step', 'Status', 'Duration', 'Summary'
        }
        $quote = { param([string]$Text) "'$($Text -replace "'", "''")'" }

        #Progress: the check, what it's on, and how long it's taken, so a long check, such as the tests, is seen to be working
        $progress = @{ Step = ''; Index = 0; Count = 1; Detail = ''; Fraction = 0; Shown = [datetime]::MinValue }
        $formatElapsed = {
            param([TimeSpan]$Elapsed)
            if($Elapsed.TotalMinutes -ge 1){ '{0}m {1:00}s' -f [int][math]::Floor($Elapsed.TotalMinutes), $Elapsed.Seconds }else{ '{0}s' -f $Elapsed.Seconds }
        }
        $showProgress = {
            param($Elapsed, [switch]$Force)
            #At most four times a second, as a test run can write thousands of lines
            if(!$Force -and ([datetime]::UtcNow - $progress.Shown).TotalMilliseconds -lt 250){ return }
            $progress.Shown = [datetime]::UtcNow
            $status = $progress.Step
            if($progress.Detail){ $status += ": $($progress.Detail)" }
            if($null -ne $Elapsed){ $status += ", $(& $formatElapsed $Elapsed)" }
            $percent = [math]::Min(100, [int](100 * ($progress.Index + $progress.Fraction) / $progress.Count))
            Write-Progress -Activity 'Invoke-MFPreFlight' -Status $status -PercentComplete $percent
        }
        #For most checks, the last line the check wrote
        $onOutput = {
            param([string]$Line, $Elapsed)
            if($Line.Trim())
            {
                $text = $Line.Trim()
                $progress.Detail = if($text.Length -gt 80){ $text.Substring(0, 77) + '...' }else{ $text }
            }
            & $showProgress $Elapsed
        }
        #For the tests, the test files Pester has finished, out of all of them, and the tests that failed. A file that passes
        #gets a line of its own. One with a failure doesn't, but its failures name it, so files are counted by the names seen
        $onTestOutput = {
            param([string]$Line, $Elapsed)
            if($Line)
            {
                if($Line -match '^Running tests from (\d+) files?'){ $progress.Total = [int]$Matches[1] }
                foreach($match in [regex]::Matches($Line, '[^\s,''"]+\.Tests\.ps1', 'IgnoreCase')){ $null = $progress.Files.Add($match.Value) }
                if($Line -match '^\[-\] ' -and $Line -notmatch '^\[-\] Discovery in '){ $progress.Failed++ }
                if($progress.Total)
                {
                    $done = [math]::Min($progress.Files.Count, $progress.Total)
                    $progress.Fraction = $done / $progress.Total
                    $progress.Detail = "$done of $($progress.Total) test files$(if($progress.Failed){ ", $($progress.Failed) failed so far" })"
                }
            }
            & $showProgress $Elapsed
        }
    }
    process{
        $getRootSplat = @{ConfigFile = $ConfigFile}
        if($ModulePath){$getRootSplat.ModulePath = $ModulePath}
        $root = Get-MFProjectRoot @getRootSplat
        #The project's own root, kept when the checks run in a snapshot, to name the files that hold every finding
        $projectRoot = $root
        if($Since -and $TestScope -eq 'All'){ throw '-Since needs -TestScope Affected or Changed, as every test runs without one' }
        #The build, the coverage report and anything else the checks write, so nothing is left in the project
        $workFolder = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath 'ModuleForge' -AdditionalChildPath "run-$PID-$([IO.Path]::GetRandomFileName().Replace('.', ''))"
        #With -AsJson, the results are returned together at the end
        $jsonResults = [Collections.Generic.List[psobject]]::new()
        write-verbose "Project root: $root"
        $steps = @('ModuleForge','Templates','Commits','Tests','Lint','ProjectRules','Exceptions','Audit','Build','BuildTest','NextRelease','ReleaseNotes').Where({ $_ -notin $Skip })
        $failed = [Collections.Generic.List[string]]::new()

        #Each result as its check finishes, with how long it took, and the failures kept for -FailOnError. Paths in a
        #snapshot's results are given as the project's, so they can be opened
        $snapshotInfo = $null
        $toProjectPath = {
            param([string]$Text)
            foreach($style in '\','/')
            {
                $Text = $Text.Replace($snapshotInfo.WorktreePath.Replace('\', $style), $snapshotInfo.RepositoryRoot.Replace('\', $style), [StringComparison]::OrdinalIgnoreCase)
            }
            $Text
        }
        $emit = {
            param($Result, [TimeSpan]$Elapsed)
            $Result.Duration = [TimeSpan]::FromSeconds([math]::Round($Elapsed.TotalSeconds))
            if($snapshotInfo)
            {
                $Result.Summary = & $toProjectPath $Result.Summary
                if($Result.Detail -is [string]){ $Result.Detail = & $toProjectPath $Result.Detail }
                elseif($Result.Detail -is [array]){ $Result.Detail = @($Result.Detail | ForEach-Object { if($_ -is [string]){ & $toProjectPath $_ }else{ $_ } }) }
            }
            if($AsJson){ $jsonResults.Add($Result) }else{ $Result }
            if($Result.Status -eq 'Failed'){ $failed.Add($Result.Step) }
        }

        #-RemoveSnapshots runs no checks. -Snapshot checks the copy it makes, or nothing when it can't make one
        if($RemoveSnapshots -or $Snapshot)
        {
            $stopwatch = [Diagnostics.Stopwatch]::StartNew()
            if(!$RemoveSnapshots){ $progress.Step = 'Snapshot'; & $showProgress -Force }
            $prepared = Get-MFPreFlightSnapshotResult -Root $root -NewResult $newResult -RemoveSnapshots:$RemoveSnapshots
            & $emit $prepared.Result $stopwatch.Elapsed
            if(!$prepared.Snapshot){ $steps = @() }
            else{
                $snapshotInfo = $prepared.Snapshot
                $root = $snapshotInfo.Path
                write-verbose "Checking the snapshot at $root"
            }
        }

        #The project's own prefixes, from its changeLogTypes, for the Commits check
        $projectTypes = (Read-MFProjectConfig -Path (Join-Path -Path $root -ChildPath $ConfigFile)).changeLogTypes
        $changeSplat = if($projectTypes -is [hashtable]){ @{ Change = $projectTypes } }else{ @{} }
        $knownPrefixes = @(Get-MFChangeLogPrefix @changeSplat -WarningAction SilentlyContinue | ForEach-Object { $_.Prefix })

        #Where the work being checked starts, for the Commits check and -TestScope Changed: where the branch left the default
        #branch, or on the default branch, the last release. Run from the project's root
        $getSince = {
            #A snapshot is detached, so it has no branch of its own: the project's, from when the snapshot was made
            $current = if($snapshotInfo){ "$($snapshotInfo.Branch)" }else{ "$(git branch --show-current 2>$null)".Trim() }
            #The remote's default branch where git knows it, or main or master here, in one call
            $refs = @{}
            foreach($line in @(git for-each-ref '--format=%(refname) %(symref:short)' refs/remotes/origin/HEAD refs/heads/main refs/heads/master 2>$null)){ $name, $target = "$line" -split ' ', 2; $refs[$name] = $target }
            $default = "$($refs['refs/remotes/origin/HEAD'])".Trim()
            if(!$default){ $default = @('main','master').Where({ $refs.ContainsKey("refs/heads/$_") }, 'First')[0] }
            $defaultName = $default -replace '^origin/', ''
            if($default -and $current -and $current -ne $defaultName)
            {
                $base = "$(git merge-base HEAD $default 2>$null)".Trim()
                if($base){ return @{ Base = $base; From = "since it left $defaultName" } }
            }
            $lastTag = @(Get-MFGitVersionTag -ErrorAction Stop)[0].Tag
            if($lastTag){ @{ Base = $lastTag; From = "since $lastTag" } }else{ @{ Base = $null; From = 'since the first commit' } }
        }

        #The last run that passed, and the files as they are now. The record is the project's, whether this checks it or a copy.
        #What the tests are compared with is worked out once, as the checks that use it run in turn
        $tree = if($steps.Count){ Get-MFWorkingTree -ModulePath $root }
        $record = if($tree){ Get-MFPreFlightRecord -ModulePath $projectRoot -ModuleForgeVersion "$moduleForgeVersion" }
        $testSince = if($Since -and $steps.Count){ Get-MFPreFlightSince -Since $Since -Record $record -Tree $tree -ModulePath $root }
        $getTestSince = if($testSince){ { $testSince } }else{ $getSince }

        #The run's shared state, for the checks in their own functions. The script blocks run there read $progress and
        #$snapshotInfo from this function, as they're called from it
        $context = @{
            Root = $root; ProjectRoot = $projectRoot; ConfigFile = $ConfigFile; TestScope = $TestScope; ReleaseNotes = $ReleaseNotes; SkipCodeCoverage = [bool]$SkipCodeCoverage
            ModuleForgeVersion = $moduleForgeVersion; ModuleForgeImport = $moduleForgeImport; KnownPrefixes = $knownPrefixes; Built = $null
            NewResult = $newResult; Quote = $quote; GetSince = $getSince; GetTestSince = $getTestSince; Progress = $progress; WorkFolder = $workFolder
            OnOutput = $onOutput; OnTestOutput = $onTestOutput; FailedTestLines = $failedTestLines
        }

        #-TestScope Affected runs everything when a file any test could depend on changed
        if($steps -contains 'Tests' -or $steps -contains 'ProjectRules'){ Expand-MFPreFlightScope -Context $context }

        #A new project may have no git repository yet, or no commits. Said once, with what to do, rather than by each check
        #that reads git history, which are skipped when there's no repository to read
        $gitSteps = @('Commits','Exceptions','NextRelease','ReleaseNotes')
        $needsRepository = $false
        if($steps.Count)
        {
            $stopwatch = [Diagnostics.Stopwatch]::StartNew()
            $git = Get-MFGitReadiness -ModulePath $root
            $needsRepository = $git.State -notin 'Ready','NoCommits'
            if($git.State -ne 'Ready'){ & $emit (Get-MFPreFlightGitResult -Git $git -Skipped @($steps.Where({ $_ -in $gitSteps })) -NewResult $newResult) $stopwatch.Elapsed }
        }

        #What the last pass checked and hasn't changed since, which needn't run again
        $testBase = if($context.TestScope -ne 'All'){ try{ Push-Location -LiteralPath $root; "$((& $getTestSince).Base)" }catch{ write-verbose "Nothing to compare the files with: $($_.Exception.Message)" }finally{ Pop-Location } }
        $reuse = if($Force){ @{} }else{ Get-MFPreFlightReuse -Record $record -Tree $tree -Step @($steps) -TestScope $context.TestScope -Base "$testBase" -SkipCodeCoverage:$SkipCodeCoverage }
        $ran = [Collections.Generic.List[psobject]]::new()

        foreach($step in $steps)
        {
            Write-Verbose "Preflight step: $step"
            $progress.Step = $step
            $progress.Index = $steps.IndexOf($step)
            $progress.Count = $steps.Count
            $progress.Detail = ''
            $progress.Fraction = 0
            & $showProgress -Force
            $stopwatch = [Diagnostics.Stopwatch]::StartNew()
            if($needsRepository -and $step -in $gitSteps)
            {
                & $emit (& $newResult $step 'Skipped' 'Needs a git repository. See the Git check') $stopwatch.Elapsed
                continue
            }
            if($reuse[$step])
            {
                $last = $reuse[$step]
                & $emit (& $newResult $step $last.Status $last.Summary $last.Detail $last.Suggestion) $stopwatch.Elapsed
                continue
            }
            $stepResult = switch($step)
            {
                'Templates' { Get-MFPreFlightTemplateResult -Context $context }
                'Commits' { Get-MFPreFlightCommitResult -Context $context }
                'NextRelease' { Get-MFPreFlightNextReleaseResult -Context $context }
                'ModuleForge' { Get-MFPreFlightModuleForgeResult -Context $context }
                'Tests' { Get-MFPreFlightTestResult -Context $context }
                'Lint' { Get-MFPreFlightLintResult -Context $context }
                'ProjectRules' { Get-MFPreFlightProjectRuleResult -Context $context }
                'Exceptions' { Get-MFPreFlightExceptionResult -Context $context }
                'Audit' { Get-MFPreFlightAuditResult -Context $context }
                'Build' { Get-MFPreFlightBuildResult -Context $context }
                'BuildTest' { Get-MFPreFlightBuildTestResult -Context $context }
                'ReleaseNotes' { Get-MFPreFlightReleaseNoteResult -Context $context }
            }
            & $emit $stepResult $stopwatch.Elapsed
            $ran.Add($stepResult)
        }
        #Only a run in which nothing failed, and in which the files stayed as they were
        if($tree -and !$failed.Count -and $ran.Count -and ($snapshotInfo -or (Get-MFWorkingTree -ModulePath $root).Tree -eq $tree.Tree))
        {
            Save-MFPreFlightRecord -ModulePath $projectRoot -Tree $tree -Result $ran.ToArray() -TestScope $context.TestScope -Base "$testBase" -SinceLastPass:([bool]$testSince.To) -SkipCodeCoverage:$SkipCodeCoverage -ModuleForgeVersion "$moduleForgeVersion" -Last $record
        }
        Write-Progress -Activity 'Invoke-MFPreFlight' -Completed
        if($AsJson){ ConvertTo-MFJson -InputObject $jsonResults.ToArray() }
        if($FailOnError -and $failed.Count)
        {
            throw "Invoke-MFPreFlight: $($failed.Count) check$(if($failed.Count -ne 1){ 's' }) failed: $($failed -join ', ')"
        }
    }
    clean{
        #Runs however the checks end, Ctrl+C and -FailOnError included, so a snapshot is only left behind by a killed process
        if($snapshotInfo){ Remove-MFPreFlightSnapshot -Snapshot $snapshotInfo -Confirm:$false }
        #In the temp folder, so what can't be removed yet, such as a file still open, does no harm there
        if($workFolder){ Remove-Item -LiteralPath $workFolder -Recurse -Force -ErrorAction Ignore }
    }
}
