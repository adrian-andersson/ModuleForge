function Get-MFPreFlightTestResult
{

    <#
        .SYNOPSIS
            Preflight's Tests check: runs the project's tests in a new process, all or those -TestScope picks, with coverage.

        .DESCRIPTION
            One of Invoke-MFPreFlight's checks, run in its own function so each can be read and tested alone. Returns the
            check's result, made with the context's NewResult. The context is the run's shared state, which
            Invoke-MFPreFlight builds once. This check reads:
                - Root, the project root, or the snapshot being checked
                - ConfigFile, the config file name
                - NewResult, the script block that makes a result
                - TestScope, All, Changed or Affected
                - SkipCodeCoverage, whether to run every test without measuring coverage
                - WidenedBy, the shared files whose changes made an Affected run All
                - GetTestSince, the script block that finds what to compare the files with
                - Quote, the script block that quotes text for a script
                - Progress, the progress table
                - OnTestOutput, the script block that shows the tests' progress
                - FailedTestLines, the script that lists each failed test
                - WorkFolder, the run's temporary folder, for the coverage report

        .EXAMPLE
            Get-MFPreFlightTestResult -Context $context

            #### DESCRIPTION
            Run the Tests check with the run's shared state, and return its result.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The run's shared state, from Invoke-MFPreFlight
        [Parameter(Mandatory)]
        [hashtable]$Context
    )
    process{
        $step = 'Tests'
        $root = $Context.Root
        $ConfigFile = $Context.ConfigFile
        $newResult = $Context.NewResult
        $TestScope = $Context.TestScope
        $getSince = $Context.GetTestSince
        $quote = $Context.Quote
        $progress = $Context.Progress
        $onTestOutput = $Context.OnTestOutput
        $failedTestLines = $Context.FailedTestLines
        Write-Verbose "Running the tests in $root, scope $TestScope"
        $script = Join-Path -Path $root -ChildPath 'scripts' -AdditionalChildPath 'Invoke-MFPester.ps1'
        if(!(Test-Path -LiteralPath $script))
        {
            & $newResult $step 'Skipped' 'scripts/Invoke-MFPester.ps1 is missing. Update-MFProjectTemplate adds it' -Suggestion 'Update-MFProjectTemplate'
            return
        }
        #A project with no tests yet, such as one New-MFProject has just made, has nothing to run, which isn't a failure
        $sourceFolder = Join-Path -Path $root -ChildPath 'source'
        $testFolders = @($sourceFolder, (Join-Path -Path $root -ChildPath 'tests')).Where({ Test-Path -LiteralPath $_ })
        if((Test-Path -LiteralPath $sourceFolder) -and !@(Get-ChildItem -LiteralPath $testFolders -Recurse -File -Filter '*.Tests.ps1' | Select-Object -First 1).Count)
        {
            & $newResult $step 'Skipped' 'No tests yet. New-MFFunction -Name Get-Thing adds a first function, with its test'
            return
        }
        #A copy of the script from before 1.5.0 doesn't look where the tests for classes, enums and validators are, so a full
        #run, here and in CI, passes without them, or fails with nothing to show when they're the only tests
        $notRun = @()
        if(!(Select-String -LiteralPath $script -Pattern '-in\s[^#]*validationClasses' -Quiet))
        {
            $typeFolders = @('classes','enums','validationClasses' | ForEach-Object { Join-Path -Path $sourceFolder -ChildPath $_ }).Where({ Test-Path -LiteralPath $_ })
            if($typeFolders){ $notRun = @(Get-ChildItem -LiteralPath $typeFolders -Recurse -File -Filter '*.Tests.ps1') }
        }
        $notRunText = "scripts/Invoke-MFPester.ps1 is from an older ModuleForge, and doesn't run the tests for classes, enums and validators, so $($notRun.Count) test file$(if($notRun.Count -ne 1){ 's' }) didn't run. Update-MFProjectTemplate updates it"
        $notRunDetail = @($notRun | ForEach-Object { "Not run: $([IO.Path]::GetRelativePath($root, $_.FullName).Replace('\', '/'))" })
        if($notRun -and $TestScope -eq 'All')
        {
            $others = @(Get-ChildItem -LiteralPath $testFolders -Recurse -File -Filter '*.Tests.ps1').Where({ $_.FullName -notin $notRun.FullName }, 'First')
            if(!$others)
            {
                & $newResult $step 'Warning' $notRunText $notRunDetail -Suggestion 'Update-MFProjectTemplate'
                return
            }
        }
        #-TestScope Changed: only the tests for what's changed, without coverage, as it would only measure some
        $scopeArguments = ''
        $scopeNote = ''
        $untested = @()
        if($Context.WidenedBy)
        {
            $widenedBy = @($Context.WidenedBy)
            $scopeNote = ". Every test, not only the affected ones, as any of them could depend on a shared file, and $($widenedBy[0])$(if($widenedBy.Count -gt 1){ " and $($widenedBy.Count - 1) more" }) changed"
            $untested = @($widenedBy | ForEach-Object { "Shared, so every test ran: $_" })
        }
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
                $changes = Get-MFChangedTest -ModulePath $root -Since $since.Base -To $since.To -Affected:($TestScope -eq 'Affected')
                $affectedCount = @($changes.AffectedFiles | Where-Object { $_ }).Count
                $usedBy = if($affectedCount){ ", and $affectedCount files that use them" }
                $untested = @($changes.Untested | ForEach-Object { "No test names it: $_" })
                if(!$changes.TestFiles.Count)
                {
                    & $newResult $step 'Skipped' "No tests for the $(@($changes.ChangedFiles).Count) files changed $($since.From)$usedBy" $untested
                    return
                }
                $scopeArguments = " -SkipCodeCoverage -TestPath $(($changes.TestFiles | ForEach-Object { & $quote (Join-Path -Path $root -ChildPath $_) }) -join ',')"
                $scopeNote = ", from $($changes.TestFiles.Count) test files for the $(@($changes.ChangedFiles).Count) files changed $($since.From)$usedBy. Only these, so no coverage"
            }
        }
        #The coverage report goes in the run's own folder. An older script can only write it in the project, so there it's
        #removed again, unless one was already there
        $coverageFile = Join-Path -Path $root -ChildPath 'coverage.xml'
        $removeCoverage = $false
        $coverageArgument = ''
        if($scopeArguments)
        {
            write-verbose 'Only some of the tests, so no coverage'
        }elseif($Context.SkipCodeCoverage){
            $coverageArgument = ' -SkipCodeCoverage'
            $scopeNote += '. Coverage wasn''t measured, so run it without -SkipCodeCoverage before a pull request'
        }else{
            $scriptParameters = (Get-Command -Name $script -CommandType ExternalScript).Parameters
            if($scriptParameters.ContainsKey('CoveragePath'))
            {
                $coverageArgument = " -CoveragePath $(& $quote (Join-Path -Path $Context.WorkFolder -ChildPath 'coverage.xml'))"
                #Nothing reads this report, so it's in the format that's quickest to write
                if($scriptParameters.ContainsKey('CoverageFormat')){ $coverageArgument += ' -CoverageFormat Cobertura' }
            }else{
                $removeCoverage = !(Test-Path -LiteralPath $coverageFile)
            }
        }
        $progress.Total = 0
        $progress.Failed = 0
        $progress.Files = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $progress.Detail = 'finding the tests'
        $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onTestOutput -Script @"
`$r = & $(& $quote $script) -Verbosity Normal$scopeArguments$coverageArgument
$failedTestLines
`$result = @{
    Passed = `$r.PassedCount; Failed = `$r.FailedCount; Result = "`$(`$r.Result)"; FailedContainers = `$r.FailedContainersCount
    Coverage = `$(if(`$r.CodeCoverage){ if(`$r.CodeCoverage.CoveragePercent -lt 100){ [math]::Min(99, [math]::Round(`$r.CodeCoverage.CoveragePercent)) }else{ 100 } })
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
        if($removeCoverage -and (Test-Path -LiteralPath $coverageFile)){ Remove-Item -LiteralPath $coverageFile -Force }
        if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; return }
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
        #A file at 0% that still holds New-MFFunction's help is a function not written yet, whose test only loads it.
        #Said in so many words, as it's what a new project's first run finds
        $asMade = @($fileCoverage.ZeroCoverage | Where-Object { $_ } | Where-Object {
            $file = Join-Path -Path $root -ChildPath $_
            (Test-Path -LiteralPath $file) -and (Get-Content -LiteralPath $file -Raw) -match '(?m)^\s*One line on what \S+ does\.\s*$'
        })
        if($asMade.Count)
        {
            $summary += ". Still as New-MFFunction made: $($asMade -join ', '). The test for each loads the function and doesn't call it, so nothing in it runs. Write the function, then tests for what it returns"
            foreach($file in $asMade){ $coverageDetail.Add("Still as New-MFFunction made it, and not called by its test: $file") }
        }
        #Named to the script, as -TestScope Changed and Affected do, they run
        $suggestion = $null
        if($notRun -and !$scopeArguments)
        {
            if($status -eq 'Passed'){ $status = 'Warning' }
            $summary += ". $notRunText"
            $coverageDetail.AddRange([string[]]$notRunDetail)
            $suggestion = 'Update-MFProjectTemplate'
        }
        & $newResult $step $status $summary @(@($run.FailedTests) + $untested + $coverageDetail) -Suggestion $suggestion
    }
}
