function Invoke-MFPreFlight
{
    <#
        .SYNOPSIS
            Runs the checks a pull request and a release will, locally, before you open the pull request.

        .DESCRIPTION
            Runs each check the project's pipelines run, from anywhere inside the project, and reports them together:
              ModuleForge    the ModuleForge doing the build, against the version BuildDependencies.psd1 pins for CI.
                             A Warning when CI would build with a different one, such as a prerelease the pin doesn't
                             allow, as PSResourceGet reads it: a range needs prerelease = 'true' to install prereleases.
                             Also against the newest on the PowerShell Gallery: a Warning when it's behind, with the
                             Update-PSResource command to catch up. Ahead, as a build from source is, is fine. An
                             unreachable gallery is noted in the Summary, and gives up after 10 seconds
              Templates      whether the workflows, scripts and Project Rules files are current, as Get-MFProjectTemplate
                             reports. A Warning when any are outdated or missing
              Commits        the branch's commits, since it left the default branch, or since the last release on the
                             default branch. A Warning for a subject with no prefix, or one the project doesn't know, as
                             it's left out of the release notes. A subject over 120 characters is noted in the Detail, as
                             it reads poorly as a line in the notes, without changing the status
              Tests          the project's own scripts/Invoke-MFPester.ps1, with code coverage, as the Pester pipeline runs it.
                             The Detail gives each failed test's file and line, its name, and its error, with the Expected
                             and But was lines under it, then each test file that failed outside a test.
                             The Summary gives coverage against the coverageTarget setting, the average for each file,
                             how many are below fileCoverageTarget, and the three least covered. The Detail lists the
                             files below it, and those with nothing to measure. Failing tests, and coverage below a
                             target, are Failed where the project's settings say they fail the Pester check, and a
                             Warning where they don't, so the step predicts the pull request's result.
                             -TestScope Changed runs only the tests for the files changed since the branch left the
                             default branch, without coverage: a quicker check while you work, but the full run is the one
                             that counts, as a test that only uses a changed function through another isn't found.
                             -TestScope Affected finds those too: the tests for every source file that uses a changed one,
                             directly or through others, from Get-MFDependencyTree's reading of the source
              Lint           PSScriptAnalyzer, with the settings of the lint pipeline. The Detail gives the commonest
                             rules, then each finding's file and line, up to 50. Findings are advisory, as there,
                             unless the project's lintMustPass setting is on, when they're Failed
              ProjectRules   the project's own scripts/Invoke-MFProjectRules.ps1. The Detail gives each rule set, with
                             the file and line of its first 20 findings. Findings are advisory, as there, except in
                             the sets the project's projectRulesMustPass setting names, such as SecretsScan: one of
                             those that isn't clean, or didn't run, is Failed, as the pipeline's check is.
                             -TestScope Changed or Affected checks only the files changed, source or tests, as each rule looks at
                             one file at a time. The Project Rules pipeline still checks every file
              Exceptions     the project's own scripts/Get-MFRuleException.ps1: the exceptions the work makes to the
                             checks since the branch left the default branch, or on it, since the last release, uncommitted
                             work included. New or changed suppressions with their Justification, tests newly skipped, and
                             checks loosened, such as a coverage target lowered or a rule set removed. The Detail lists
                             each. Findings, never Failed, as each is a decision for a person to check, not a fault
              Audit          the project's own scripts/Invoke-MFModuleAudit.ps1: files under source the build leaves out,
                             files with no test, private functions nothing calls, and commands the code calls that nothing
                             provides. The Detail gives each check, with its first 20 findings. Findings, never Failed,
                             as each is for a person to decide on
              Build          a local build with Invoke-MFBuildPreRelease, as 0.0.0-zprevNNN, never a version a release has
              BuildTest      the tests in buildTest/ against that build, as Build Test runs them against a release
              NextRelease    the Release choice to make in Build and Release, from the changes since the last stable
                             release: New Prerelease Series: major for a breaking change, minor for a new feature, or
                             Next Prerelease, when the series is already at that level, or the changes need neither
              ReleaseNotes   the next release's notes, with the title Build and Release gives them

            Each check except ReleaseNotes runs in a new PowerShell process, so tests, classes and earlier imports can't
            change the result, and your session is left as it was. -Skip leaves checks out. While a check runs, the
            progress bar shows what it's on and how long it's taken, such as the test files Pester has finished.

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
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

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
    $errorText = { param($ErrorRecord) if($ErrorRecord){ $messageLines = @("$(@($ErrorRecord)[0].Exception.Message)" -split '\r?\n' | Where-Object { $_.Trim() }); @(@($messageLines | Select-Object -First 1) + @($messageLines | Select-Object -Skip 1 | Where-Object { $_ -match '^\s*(Expected|But was|Actual)\b' } | Select-Object -First 3) | ForEach-Object { $_.Trim() }) -join ' | ' } }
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
            param([string]$Step, [string]$Status, [string]$Summary, $Detail)
            $item = [PSCustomObject]@{ Step = $Step; Status = $Status; Duration = $null; Summary = $Summary; Detail = $Detail }
            $item.PSObject.Members.Add([Management.Automation.PSMemberSet]::new('PSStandardMembers', [Management.Automation.PSMemberInfo[]]@(
                [Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]@('Step','Status','Duration','Summary'))
            )))
            $item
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
        #With -AsJson, the results are returned together at the end
        $jsonResults = [Collections.Generic.List[psobject]]::new()
        write-verbose "Project root: $root"
        $steps = @('ModuleForge','Templates','Commits','Tests','Lint','ProjectRules','Exceptions','Audit','Build','BuildTest','NextRelease','ReleaseNotes').Where({ $_ -notin $Skip })
        $built = $null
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

        if($RemoveSnapshots)
        {
            $stopwatch = [Diagnostics.Stopwatch]::StartNew()
            $found = @(Remove-MFPreFlightSnapshot -ProjectRoot $root -Stale -Confirm:$false)
            $removed = $found.Where({ $_.Status -eq 'Removed' }).Count
            $running = $found.Where({ $_.Status -eq 'Running' }).Count
            $notRemoved = $found.Where({ $_.Status -eq 'Failed' }).Count
            $summary = "Removed $removed snapshot$(if($removed -ne 1){ 's' }) left by a run that ended, and left $running whose run is still going$(if($notRemoved){ ". $notRemoved couldn't be removed" })"
            & $emit (& $newResult 'Snapshot' $(if($notRemoved){ 'Warning' }else{ 'Passed' }) $summary @($found | ForEach-Object { "$($_.Status): $($_.Path)" })) $stopwatch.Elapsed
            $steps = @()
        }elseif($Snapshot){
            $stopwatch = [Diagnostics.Stopwatch]::StartNew()
            $progress.Step = 'Snapshot'
            & $showProgress -Force
            $made = $null
            try{
                $made = New-MFPreFlightSnapshot -ProjectRoot $root -Confirm:$false -ErrorAction Stop
            }catch{
                $why = $_.Exception.Message
            }
            if(!$made)
            {
                & $emit (& $newResult 'Snapshot' 'Failed' "Snapshots aren't available for this project: $why. Nothing was checked, as -Snapshot never checks the project itself instead") $stopwatch.Elapsed
                $steps = @()
            }else{
                #What was checked, so a result can be matched to the work it came from
                $detail = @(
                    $made.Copied | ForEach-Object { "Copied: $_" }
                    $made.Removed | ForEach-Object { "Removed: $_" }
                    $made.Links | ForEach-Object { "Linked: $_" }
                    $made.Refused | ForEach-Object { "Not linked: $_" }
                )
                $onBranch = if($made.Branch){ " on $($made.Branch)" }
                $summary = "Checking a snapshot of $($made.ShortCommit)$onBranch, with $(@($made.Copied).Count) uncommitted files copied and $(@($made.Removed).Count) removed. The project can be changed while the checks run"
                $status = 'Passed'
                if($made.Refused)
                {
                    $status = 'Warning'
                    $summary += ". $(@($made.Refused).Count) links point outside the repository, so they aren't in the snapshot, and checks that need them may skip"
                }
                & $emit (& $newResult 'Snapshot' $status $summary $detail) $stopwatch.Elapsed
                $snapshotInfo = $made
                $root = $made.Path
                write-verbose "Checking the snapshot at $root"
            }
        }

        #The project's own prefixes, from its changeLogTypes, for the Commits check
        $projectTypes = (Import-Clixml -LiteralPath (Join-Path -Path $root -ChildPath $ConfigFile)).changeLogTypes
        $changeSplat = if($projectTypes -is [hashtable]){ @{ Change = $projectTypes } }else{ @{} }
        $knownPrefixes = @(Get-MFChangeLogPrefix @changeSplat -WarningAction SilentlyContinue | ForEach-Object { $_.Prefix })

        #Where the work being checked starts, for the Commits check and -TestScope Changed: where the branch left the default
        #branch, or on the default branch, the last release. Run from the project's root
        $getSince = {
            #A snapshot is detached, so it has no branch of its own: the project's, from when the snapshot was made
            $current = if($snapshotInfo){ "$($snapshotInfo.Branch)" }else{ "$(git branch --show-current 2>$null)".Trim() }
            $default = "$(git symbolic-ref --short refs/remotes/origin/HEAD 2>$null)".Trim()
            if(!$default){ $default = @('main','master').Where({ git rev-parse --verify --quiet "refs/heads/$_" 2>$null }, 'First')[0] }
            $defaultName = $default -replace '^origin/', ''
            if($default -and $current -and $current -ne $defaultName)
            {
                $base = "$(git merge-base HEAD $default 2>$null)".Trim()
                if($base){ return @{ Base = $base; From = "since it left $defaultName" } }
            }
            $lastTag = @(Get-MFGitVersionTag -ErrorAction Stop)[0].Tag
            if($lastTag){ @{ Base = $lastTag; From = "since $lastTag" } }else{ @{ Base = $null; From = 'since the first commit' } }
        }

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
            $stepResult = switch($step)
            {
                'Templates' {
                    #A failure here, such as a config the Project facts can't be read from, is this check's result, not the run's
                    try{
                        $templates = @(Get-MFProjectTemplate -ModulePath $root -ConfigFile $ConfigFile -ErrorAction Stop)
                    }catch{
                        & $newResult $step 'Failed' "Couldn't check the templates: $($_.Exception.Message)"
                        continue
                    }
                    $outdated = $templates.Where({ $_.Status -eq 'Outdated' }).Count
                    $missing = $templates.Where({ $_.Status -eq 'Missing' }).Count
                    $customised = $templates.Where({ $_.Status -eq 'Customised' }).Count
                    $current = $templates.Where({ $_.Status -eq 'Current' }).Count
                    $leftover = $templates.Where({ $_.Status -eq 'Leftover' }).Count
                    $attention = @($templates.Where({ $_.Status -in 'Outdated','Missing','Customised','Leftover' }) | ForEach-Object { "$($_.Path): $($_.Status)$(if($_.Version){ " ($($_.Version))" })$(if($_.Note){ ". $($_.Note)" })" })
                    #A leftover .example changes nothing CI does, but it's clutter, and can be mistaken for the real workflow
                    $leftoverText = if($leftover){ ", $leftover .example left from an earlier ModuleForge" }
                    if($outdated -or $missing)
                    {
                        & $newResult $step 'Warning' "$outdated outdated, $missing missing, $customised changed by you$leftoverText. Update-MFProjectTemplate updates them" $attention
                    }elseif($leftover){
                        & $newResult $step 'Warning' "$current current, $customised changed by you$leftoverText. The Detail says what to do with each" $attention
                    }else{
                        & $newResult $step 'Passed' "$current current, $customised changed by you" $attention
                    }
                }
                'Commits' {
                    try{
                        Push-Location -LiteralPath $root
                        $since = & $getSince
                        $range = if($since.Base){ "$($since.Base)..HEAD" }
                        $from = $since.From
                        $commits = @(Get-MFGitCommit -Range $range -ErrorAction Stop)
                        #Problems lose a commit from the release notes, so they're a Warning. Notes are only advice: a long
                        #subject reads poorly as a line in the notes, but nothing is lost, so it doesn't change the status
                        $problems = [Collections.Generic.List[string]]::new()
                        $notes = [Collections.Generic.List[string]]::new()
                        foreach($commit in $commits)
                        {
                            $subject = "$($commit.Subject)"
                            Write-Verbose "Checking commit $($commit.ShortHash): $subject"
                            $body = "$($commit.Body)"
                            $read = ConvertFrom-MFCommitMessage -Subject $subject -Body $body -ErrorAction Stop
                            #Left out on purpose, as the changelog does, so not a problem
                            if($read.Skipped){ continue }
                            if(!$read.HasPrefix){ $problems.Add("$($commit.ShortHash) '$subject': no prefix, so it's left out of the release notes"); continue }
                            #A breaking change is listed under Breaking Changes whatever its prefix, as the changelog does
                            if(!$read.Breaking -and $read.Prefix -notin $knownPrefixes){ $problems.Add("$($commit.ShortHash) '$subject': $($read.Prefix): isn't a prefix this project knows, so it's left out of the release notes. Get-MFGitPrefixHelp lists them"); continue }
                            if($subject.Length -gt 120){ $notes.Add("$($commit.ShortHash) '$subject': $($subject.Length) characters. 120 or fewer reads better as a line in the release notes, with the detail in the commit's body") }
                        }
                        $noteSummary = if($notes.Count){ ", and $($notes.Count) with a long subject" }
                        if(!$commits)
                        {
                            & $newResult $step 'Passed' "No commits $from"
                        }elseif($problems.Count){
                            & $newResult $step 'Warning' "$($problems.Count) of $($commits.Count) commits $from would be left out of the release notes, with no prefix this project knows$noteSummary" @($problems + $notes)
                        }else{
                            #Not 'each in the release notes', as known prefixes such as chore: are left out on purpose
                            & $newResult $step 'Passed' "$($commits.Count) commits $from, each with a prefix this project knows$noteSummary" @($notes)
                        }
                    }catch{
                        & $newResult $step 'Skipped' "Couldn't read the commits, as git couldn't read the history: $($_.Exception.Message)"
                    }finally{
                        Pop-Location
                    }
                }
                'NextRelease' {
                    try{
                        $next = Get-MFNextRelease -ModulePath $root -ErrorAction Stop
                        & $newResult $step 'Passed' $next.Summary $next
                    }catch{
                        & $newResult $step 'Skipped' "Couldn't work it out, as git couldn't read the history: $($_.Exception.Message)"
                    }
                }
                'ModuleForge' {
                    $pinFile = Join-Path -Path $root -ChildPath 'BuildDependencies.psd1'
                    $pin = if(Test-Path -LiteralPath $pinFile){ (Import-PowerShellDataFile -LiteralPath $pinFile).ModuleForge }
                    if(!$moduleForgeVersion)
                    {
                        & $newResult $step 'Skipped' 'Not run from the ModuleForge module, so its version is unknown'
                    }else{
                        $pinStatus = Get-MFDependencyPinStatus -Version $moduleForgeVersion -Pin $pin
                        #And against the newest on the gallery. Offline, or a slow gallery, is a note, never a failure
                        $galleryStatus = try{
                            $gallery = Find-MFGalleryModuleVersion -Name 'ModuleForge' -ErrorAction Stop
                            Get-MFGalleryVersionStatus -Version $moduleForgeVersion -Stable $gallery.Stable -Latest $gallery.Latest -ErrorAction Stop
                        }catch{
                            [PSCustomObject]@{ Status = 'Passed'; Summary = "PSGallery not checked: $($_.Exception.Message)" }
                        }
                        $status = if('Warning' -in $pinStatus.Status, $galleryStatus.Status){ 'Warning' }else{ $pinStatus.Status }
                        & $newResult $step $status "$($pinStatus.Summary). $($galleryStatus.Summary)"
                    }
                }
                'Tests' {
                    $script = Join-Path -Path $root -ChildPath 'scripts' -AdditionalChildPath 'Invoke-MFPester.ps1'
                    if(!(Test-Path -LiteralPath $script))
                    {
                        & $newResult $step 'Skipped' 'scripts/Invoke-MFPester.ps1 is missing. Update-MFProjectTemplate adds it'
                        continue
                    }
                    #-TestScope Changed: only the tests for what's changed, without coverage, as it would only measure some
                    $scopeArguments = ''
                    $scopeNote = ''
                    $untested = @()
                    if($TestScope -in 'Changed','Affected')
                    {
                        try{
                            Push-Location -LiteralPath $root
                            $since = & $getSince
                        }catch{
                            $since = @{ Base = $null }
                        }finally{
                            Pop-Location
                        }
                        if(!$since.Base)
                        {
                            $scopeNote = ', every test, as there was nothing to compare the changes with'
                        }else{
                            $changes = Get-MFChangedTest -ModulePath $root -Since $since.Base -Affected:($TestScope -eq 'Affected')
                            $affectedCount = @($changes.AffectedFiles | Where-Object { $_ }).Count
                            $usedBy = if($affectedCount){ ", and $affectedCount files that use them" }
                            $untested = @($changes.Untested | ForEach-Object { "No test names it: $_" })
                            if(!$changes.TestFiles.Count)
                            {
                                & $newResult $step 'Skipped' "No tests for the $(@($changes.ChangedFiles).Count) files changed $($since.From)$usedBy" $untested
                                continue
                            }
                            $scopeArguments = " -SkipCodeCoverage -TestPath $(($changes.TestFiles | ForEach-Object { & $quote (Join-Path -Path $root -ChildPath $_) }) -join ',')"
                            $scopeNote = ", from $($changes.TestFiles.Count) test files for the $(@($changes.ChangedFiles).Count) files changed $($since.From)$usedBy. Only these, so no coverage"
                        }
                    }
                    $progress.Total = 0
                    $progress.Failed = 0
                    $progress.Files = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
                    $progress.Detail = 'finding the tests'
                    $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onTestOutput -Script @"
`$r = & $(& $quote $script) -Verbosity Normal$scopeArguments
$failedTestLines
`$result = @{
    Passed = `$r.PassedCount; Failed = `$r.FailedCount; Result = "`$(`$r.Result)"; FailedContainers = `$r.FailedContainersCount
    Coverage = `$(if(`$r.CodeCoverage){ [math]::Round(`$r.CodeCoverage.CoveragePercent) })
    FailedTests = @(& `$failedTestLines `$r)
    FileCoverage = `$(if(`$r.FileCoverage){
        `$f = `$r.FileCoverage
        @{
            Average = `$f.Average; BelowTarget = `$f.BelowTarget; ZeroCoverage = @(`$f.ZeroCoverage); NothingToMeasure = @(`$f.NothingToMeasure)
            LeastCovered = @(`$f.LeastCovered | ForEach-Object { '{0} {1}%' -f `$_.File, `$_.Percent })
            Below = @(`$f.Files | Where-Object { `$_.Percent -lt `$f.Target } | ForEach-Object { '{0} {1}%' -f `$_.File, `$_.Percent })
        }
    })
}
"@
                    if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; continue }
                    #Failing tests, and coverage below its targets, fail the step only where the project's settings say they
                    #fail the Pester check, so it predicts the pull request's result. Otherwise they're a warning
                    $testSettings = Get-MFCheckSetting -ModulePath $root -ConfigFile $ConfigFile
                    $coverageFailures = [Collections.Generic.List[string]]::new()
                    $coverageWarnings = [Collections.Generic.List[string]]::new()
                    $coverageDetail = [Collections.Generic.List[string]]::new()
                    $summary = "$($run.Passed) passed, $($run.Failed) failed"
                    if($run.FailedContainers){ $summary += ", $($run.FailedContainers) test files failed outside a test" }
                    if($run.Result -ne 'Passed' -or $run.FailedContainers)
                    {
                        if($testSettings.PesterCoverageTestsMustPass){ $coverageFailures.Add('tests') }else{ $coverageWarnings.Add('failing tests, which pesterCoverageTestsMustPass lets pass') }
                    }
                    if($null -ne $run.Coverage)
                    {
                        $summary += ", coverage $($run.Coverage)% against $($testSettings.CoverageTarget)%"
                        if($run.Coverage -lt $testSettings.CoverageTarget)
                        {
                            if($testSettings.CoverageMustPass){ $coverageFailures.Add('coverage') }else{ $coverageWarnings.Add('coverage below its target') }
                        }
                    }
                    $fileCoverage = $run.FileCoverage
                    if($fileCoverage)
                    {
                        if($null -ne $fileCoverage.Average){ $summary += ". Files average $($fileCoverage.Average)%, $($fileCoverage.BelowTarget) below $($testSettings.FileCoverageTarget)%" }
                        if(@($fileCoverage.LeastCovered).Count){ $summary += ", least covered $(@($fileCoverage.LeastCovered) -join ', ')" }
                        if($fileCoverage.BelowTarget)
                        {
                            if($testSettings.FileCoverageMustPass){ $coverageFailures.Add('file coverage') }else{ $coverageWarnings.Add("$($fileCoverage.BelowTarget) files below $($testSettings.FileCoverageTarget)%") }
                        }
                        $zeroFiles = @($fileCoverage.ZeroCoverage | Where-Object { $_ })
                        if($zeroFiles.Count -and $testSettings.NoFilesWithZeroCoverage){ $coverageFailures.Add("$($zeroFiles.Count) files at 0%") }
                        foreach($line in @($fileCoverage.Below)){ $coverageDetail.Add("Below $($testSettings.FileCoverageTarget)%: $line") }
                        foreach($file in @($fileCoverage.NothingToMeasure | Where-Object { $_ })){ $coverageDetail.Add("Nothing to measure, so tested through the code that uses it: $file") }
                    }
                    $summary += $scopeNote
                    $status = 'Passed'
                    if($coverageWarnings.Count){ $status = 'Warning'; $summary += ". Not failing the check: $($coverageWarnings -join ', ')" }
                    if($coverageFailures.Count){ $status = 'Failed'; $summary += ". Fails the check: $($coverageFailures -join ', ')" }
                    & $newResult $step $status $summary @(@($run.FailedTests) + $untested + $coverageDetail)
                }
                'Lint' {
                    $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onOutput -Script @'
if(!(Get-Module -ListAvailable -Name PSScriptAnalyzer)){ $result = @{ NotAvailable = $true }; return }
$paths = @('functions','public','private' | ForEach-Object { Join-Path -Path 'source' -ChildPath $_ } | Where-Object { Test-Path $_ })
$files = @(if($paths){ Get-ChildItem -Recurse -Include '*.ps1' -Exclude '*.Tests.ps1' -Path $paths })
#The lint pipeline's settings, given explicitly, so a settings file in the project can't change them
$settings = @{ Severity = @('Error','Warning','Information'); ExcludeRules = @('PSAvoidTrailingWhitespace') }
$findings = @(foreach($file in $files){ Write-Host "$([array]::IndexOf($files, $file) + 1) of $($files.Count) files: $($file.Name)"; Invoke-ScriptAnalyzer -Path $file.FullName -Settings $settings })
$result = @{
    Files = $files.Count
    Errors = @($findings | Where-Object Severity -eq 'Error').Count
    Warnings = @($findings | Where-Object Severity -eq 'Warning').Count
    Informations = @($findings | Where-Object Severity -eq 'Information').Count
    Top = @($findings | Group-Object -Property RuleName | Sort-Object -Property Count -Descending | Select-Object -First 5 | ForEach-Object { "$($_.Name): $($_.Count)" })
    #Where each finding is, from the project root, so it can be found without running the analyzer again
    Where = @($findings | Sort-Object -Property ScriptPath, Line | Select-Object -First 50 | ForEach-Object {
        $at = if($_.ScriptPath){ [IO.Path]::GetRelativePath($PWD.ProviderPath, $_.ScriptPath).Replace('\', '/') }else{ "$($_.ScriptName)" }
        if($_.Line){ $at += ":$($_.Line)" }
        '{0} {1} ({2}): {3}' -f $at, $_.RuleName, $_.Severity, ("$($_.Message)" -split '\r?\n')[0]
    })
    More = [math]::Max(0, $findings.Count - 50)
}
'@
                    if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; continue }
                    if($run.NotAvailable){ & $newResult $step 'Skipped' 'PSScriptAnalyzer isn''t installed. Install-PSResource PSScriptAnalyzer adds it'; continue }
                    $total = $run.Errors + $run.Warnings + $run.Informations
                    #Advisory, unless the project's lintMustPass setting makes findings fail the lint check
                    $lintMustPass = (Get-MFCheckSetting -ModulePath $root -ConfigFile $ConfigFile).LintMustPass
                    $status = if(!$total){ 'Passed' }elseif($lintMustPass){ 'Failed' }else{ 'Findings' }
                    $detail = @(@($run.Top) + @($run.Where) + @(if($run.More){ "and $($run.More) more" }))
                    & $newResult $step $status "$($run.Errors) errors, $($run.Warnings) warnings, $($run.Informations) information, in $($run.Files) files$(if($total -and $lintMustPass){ '. Fails the check, as lintMustPass is on' })" $detail
                }
                'ProjectRules' {
                    $script = Join-Path -Path $root -ChildPath 'scripts' -AdditionalChildPath 'Invoke-MFProjectRules.ps1'
                    if(!(Test-Path -LiteralPath $script))
                    {
                        & $newResult $step 'Skipped' 'scripts/Invoke-MFProjectRules.ps1 is missing. Update-MFProjectTemplate adds it'
                        continue
                    }
                    #-TestScope Changed or Affected: only the files changed, as each rule looks at one file at a time
                    $pathList = '$null'
                    $since = @{ Base = $null }
                    if($TestScope -in 'Changed','Affected')
                    {
                        try{
                            Push-Location -LiteralPath $root
                            $since = & $getSince
                        }catch{
                            $since = @{ Base = $null }
                        }finally{
                            Pop-Location
                        }
                        if($since.Base)
                        {
                            $changed = @((Get-MFChangedTest -ModulePath $root -Since $since.Base).ChangedFiles)
                            $pathList = "@($(($changed | ForEach-Object { & $quote $_ }) -join ','))"
                        }
                    }
                    $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onOutput -Script @"
if(!(Get-Module -ListAvailable -Name PSScriptAnalyzer)){ `$result = @{ NotAvailable = `$true }; return }
`$arguments = @{ ProjectPath = $(& $quote $root) }
`$pathList = $pathList
#A copy of the script from before -Path checks every file
`$scoped = `$null -ne `$pathList -and (Get-Command -Name $(& $quote $script)).Parameters.ContainsKey('Path')
if(`$scoped){ `$arguments.Path = [string[]]`$pathList }
`$r = & $(& $quote $script) @arguments
#Where each finding is, from the project root: the first 20 of each rule set
`$where = {
    param(`$Findings)
    @(`$Findings | Select-Object -First 20 | ForEach-Object {
        `$at = if(`$_.ScriptPath){ [IO.Path]::GetRelativePath(`$PWD.ProviderPath, `$_.ScriptPath).Replace('\', '/') }else{ "`$(`$_.ScriptName)" }
        if(`$_.Line){ `$at += ":`$(`$_.Line)" }
        '{0} {1}: {2}' -f `$at, `$_.RuleName, ("`$(`$_.Message)" -split '\r?\n')[0]
    }) + @(if(@(`$Findings).Count -gt 20){ "and `$(@(`$Findings).Count - 20) more" })
}
`$result = @{ HasRuleSets = [bool]`$r.HasRuleSets; Scoped = `$scoped; Files = `$r.Files; RuleSets = @(`$r.RuleSets | ForEach-Object { @{ Name = `$_.Name; Status = "`$(`$_.Status)"; Findings = @(`$_.Findings).Count; Where = @(& `$where `$_.Findings) } }) }
"@
                    if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; continue }
                    if($run.NotAvailable){ & $newResult $step 'Skipped' 'PSScriptAnalyzer isn''t installed. Install-PSResource PSScriptAnalyzer adds it'; continue }
                    if(!$run.HasRuleSets){ & $newResult $step 'Skipped' 'The project has no Project Rules. Add-MFProjectRules adds them'; continue }
                    $scopeNote = if($TestScope -notin 'Changed','Affected'){ '' }
                        elseif(!$since.Base){ '. Every file, as there was nothing to compare the changes with' }
                        elseif(!$run.Scoped){ '. Every file, as scripts/Invoke-MFProjectRules.ps1 is from before -Path. Update-MFProjectTemplate brings it up to date' }
                        else{ ". Only the $($run.Files) $(if($run.Files -eq 1){ 'file' }else{ 'files' }) changed $($since.From)" }
                    if($run.Scoped -and !$run.Files)
                    {
                        & $newResult $step 'Skipped' "No files the rules check changed $($since.From)"
                        continue
                    }
                    $sets = @($run.RuleSets)
                    #Findings are advisory, but for the sets the project's projectRulesMustPass setting names, which fail the check
                    #unless they come back clean, as the Project Rules workflow's check does. A named set that didn't run fails too
                    $mustPass = @((Get-MFCheckSetting -ModulePath $root -ConfigFile $ConfigFile).ProjectRulesMustPass)
                    $blocking = @($sets.Where({ $_.Status -ne 'Clean' -and $_.Name -in $mustPass }).Name)
                    $missing = @($mustPass.Where({ $_ -notin $sets.Name }))
                    $status = if($sets.Status -contains 'Failed' -or $blocking -or $missing){ 'Failed' }elseif($sets.Where({ $_.Status -ne 'Clean' })){ 'Findings' }else{ 'Passed' }
                    $summary = ($sets | ForEach-Object { if($_.Status -eq 'Findings'){ "$($_.Name) $($_.Findings)" }else{ "$($_.Name) $($_.Status)" } }) -join ', '
                    if($blocking){ $summary += ". Fails the check, as projectRulesMustPass names $($blocking -join ', ')" }
                    if($missing){ $summary += ". Fails the check, as projectRulesMustPass names $($missing -join ', '), which didn't run" }
                    & $newResult $step $status "$summary$scopeNote" $sets
                }
                'Exceptions' {
                    $script = Join-Path -Path $root -ChildPath 'scripts' -AdditionalChildPath 'Get-MFRuleException.ps1'
                    if(!(Test-Path -LiteralPath $script))
                    {
                        & $newResult $step 'Skipped' 'scripts/Get-MFRuleException.ps1 is missing. Update-MFProjectTemplate adds it'
                        continue
                    }
                    try{
                        Push-Location -LiteralPath $root
                        $since = & $getSince
                    }catch{
                        $since = @{ Base = $null }
                    }finally{
                        Pop-Location
                    }
                    if(!$since.Base)
                    {
                        & $newResult $step 'Skipped' 'Nothing to compare with, as git has no default branch this left and no release yet'
                        continue
                    }
                    $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onOutput -Script @"
`$r = & $(& $quote $script) -ProjectPath $(& $quote $root) -Base $(& $quote $since.Base)
`$result = @{ Exceptions = @(`$r.Exceptions | ForEach-Object { @{ Kind = `$_.Kind; Where = "`$(`$_.Path)`$(if(`$_.Line){ ":`$(`$_.Line)" })"; Name = `$_.Name; Detail = `$_.Detail } }) }
"@
                    if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; continue }
                    $found = @($run.Exceptions | Where-Object { $_ })
                    $plural = { param([int]$Number, [string]$One, [string]$Many) if($Number -eq 1){ "1 $One" }else{ "$Number $Many" } }
                    $suppressions = @($found.Where({ $_.Kind -eq 'Suppression' })).Count
                    $skips = @($found.Where({ $_.Kind -eq 'Skip' })).Count
                    $loosened = @($found.Where({ $_.Kind -notin 'Suppression', 'Skip' })).Count
                    $summary = @(
                        if($suppressions){ & $plural $suppressions 'suppression' 'suppressions' }
                        if($skips){ & $plural $skips 'skipped test' 'skipped tests' }
                        if($loosened){ & $plural $loosened 'check loosened or changed' 'checks loosened or changed' }
                    ) -join ', '
                    #Each is a decision for a person to check, not a fault, so Findings, never Failed
                    if($summary)
                    {
                        & $newResult $step 'Findings' "$summary $($since.From), each a decision to check" @($found | ForEach-Object { '{0} {1}: {2}: {3}' -f $_.Where, $_.Kind, $_.Name, $_.Detail })
                    }else{
                        & $newResult $step 'Passed' "No new suppressions, skipped tests or loosened checks $($since.From)"
                    }
                }
                'Audit' {
                    $script = Join-Path -Path $root -ChildPath 'scripts' -AdditionalChildPath 'Invoke-MFModuleAudit.ps1'
                    if(!(Test-Path -LiteralPath $script))
                    {
                        & $newResult $step 'Skipped' 'scripts/Invoke-MFModuleAudit.ps1 is missing. Update-MFProjectTemplate adds it'
                        continue
                    }
                    $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onOutput -Script @"
`$r = & $(& $quote $script) -ProjectPath $(& $quote $root)
#Each check's first 20 findings, by their path from the project root
`$result = @{ Checks = @(`$r.Checks | ForEach-Object {
    `$all = @(`$_.Findings)
    `$where = @(`$all | Select-Object -First 20 | ForEach-Object { '{0}: {1}' -f `$_.Path, `$_.Reason }) + @(if(`$all.Count -gt 20){ "and `$(`$all.Count - 20) more" })
    @{ Name = `$_.Name; Status = "`$(`$_.Status)"; Findings = `$all.Count; Where = `$where }
}) }
"@
                    if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; continue }
                    $checks = @($run.Checks)
                    $count = @{}
                    foreach($auditCheck in $checks){ $count[$auditCheck.Name] = [int]$auditCheck.Findings }
                    $plural = { param([int]$Number, [string]$One, [string]$Many) if($Number -eq 1){ "1 $One" }else{ "$Number $Many" } }
                    $summary = @(
                        if($count['LeftOut']){ "$(& $plural $count['LeftOut'] 'file' 'files') the build leaves out" }
                        if($count['Untested']){ & $plural $count['Untested'] 'file with no test' 'files with no test' }
                        if($count['Uncalled']){ "$(& $plural $count['Uncalled'] 'private function' 'private functions') nothing calls" }
                        if($count['Undefined']){ "$(& $plural $count['Undefined'] 'command' 'commands') called that nothing provides" }
                    ) -join ', '
                    if(!$summary){ $summary = 'Nothing left out of the build, every file has a test, every private function is called, and every command called is provided' }
                    $status = if($checks.Where({ $_.Status -ne 'Clean' })){ 'Findings' }else{ 'Passed' }
                    & $newResult $step $status $summary $checks
                }
                'Build' {
                    $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onOutput -Script @"
Import-Module $(& $quote $moduleForgeImport) -Force
`$result = @{ Version = "`$(Invoke-MFBuildPreRelease -ModulePath $(& $quote $root) -ConfigFile $(& $quote $ConfigFile))" }
"@
                    if($run.Error){ & $newResult $step 'Failed' "$($run.Error)"; continue }
                    $built = $run.Version
                    & $newResult $step 'Passed' $built
                }
                'BuildTest' {
                    $buildTestFolder = Join-Path -Path $root -ChildPath 'buildTest'
                    if(!(Test-Path -LiteralPath $buildTestFolder))
                    {
                        & $newResult $step 'Skipped' 'The project has no buildTest folder'
                        continue
                    }
                    if(!$built)
                    {
                        & $newResult $step 'Skipped' 'Needs the Build check, to test what it built'
                        continue
                    }
                    #The project's own script, as Build and Release runs it, when the project has it
                    $buildTestScript = Join-Path -Path $root -ChildPath 'scripts' -AdditionalChildPath 'Invoke-MFBuildTest.ps1'
                    if(Test-Path -LiteralPath $buildTestScript)
                    {
                        $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onOutput -Script @"
`$r = & $(& $quote $buildTestScript) -ProjectPath $(& $quote $root) -ModuleFolder $(& $quote (Join-Path -Path $root -ChildPath 'build')) -Output None 3>`$null
`$result = @{ Passed = `$r.Passed; Failed = `$r.Failed; Result = "`$(`$r.Result)"; FailedContainers = `$r.FailedContainers; FailedTests = @(`$r.FailedTests); Note = "`$(`$r.Note)" }
"@
                        if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; continue }
                        if($run.Result -eq 'Skipped'){ & $newResult $step 'Skipped' $run.Note; continue }
                        $status = if($run.Result -eq 'Passed'){ 'Passed' }else{ 'Failed' }
                        $summary = if($run.Note){ $run.Note }else{ "$($run.Passed) passed, $($run.Failed) failed, against $built" }
                        & $newResult $step $status $summary @($run.FailedTests)
                        continue
                    }
                    #The build folder first in PSModulePath, so the tests find the local build as Build Test finds the release
                    $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onOutput -Script @"
`$env:PSModulePath = $(& $quote (Join-Path -Path $root -ChildPath 'build')) + [IO.Path]::PathSeparator + `$env:PSModulePath
`$r = Invoke-Pester -Path $(& $quote $buildTestFolder) -PassThru -Output None
$failedTestLines
`$result = @{ Passed = `$r.PassedCount; Failed = `$r.FailedCount; Result = "`$(`$r.Result)"; FailedContainers = `$r.FailedContainersCount; FailedTests = @(& `$failedTestLines `$r) }
"@
                    if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; continue }
                    $status = if($run.Result -eq 'Passed' -and !$run.FailedContainers){ 'Passed' }else{ 'Failed' }
                    & $newResult $step $status "$($run.Passed) passed, $($run.Failed) failed, against $built" @($run.FailedTests)
                }
                'ReleaseNotes' {
                    try{
                        Push-Location -LiteralPath $root
                        $tags = @(Get-MFGitVersionTag -ErrorAction Stop)
                        if($ReleaseNotes -eq 'Stable')
                        {
                            $since = $tags.Where({ !$_.Version.PreReleaseLabel }, 'First')[0].Tag
                            $title = '# Complete Series Change Log'
                            $range = if($since){ "_Everything since $since, the last stable release._" }else{ '_Everything so far, as there has been no stable release._' }
                            $changeLog = Get-MFGitChangeLog -FromLastStable -ErrorAction Stop
                        }else{
                            $since = $tags[0].Tag
                            $title = '# Prerelease Change Log'
                            $range = if($since){ "_Changes since $since._" }else{ '_Everything so far, as there has been no release._' }
                            $changeLog = Get-MFGitChangeLog -FromLastTag -ErrorAction Stop
                        }
                        $body = (($changeLog -join "`n") -replace '^# Change Log\s*', '' -replace '^# No relevant commit messages to convert to changelog', '_No conventional commits in this range._')
                        $entries = @($body -split "`n" | Where-Object { $_ -match '^\s*- ' -and $_ -notmatch '^- \S+$' }).Count
                        $notes = "$title`n$range`n`n$body"
                        & $newResult $step 'Passed' "$($title.TrimStart('# ')) since $(if($since){ $since }else{ 'the first commit' }): $entries entries" $notes
                    }catch{
                        & $newResult $step 'Skipped' "No release notes, as git couldn't read the history: $($_.Exception.Message)"
                    }finally{
                        Pop-Location
                    }
                }
            }
            & $emit $stepResult $stopwatch.Elapsed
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
    }
}
