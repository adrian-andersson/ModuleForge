function Get-MFPreFlightBuildTestResult
{

    <#
        .SYNOPSIS
            Preflight's BuildTest check: runs the project's buildTest folder in a new process, against what the Build check built.

        .DESCRIPTION
            One of Invoke-MFPreFlight's checks, run in its own function so each can be read and tested alone. Returns the
            check's result, made with the context's NewResult. The context is the run's shared state, which
            Invoke-MFPreFlight builds once. This check reads:
                - Root, the project root, or the snapshot being checked
                - NewResult, the script block that makes a result
                - Built, the version the Build check built, or null
                - WorkFolder, the run's temporary folder, with the build in its build folder
                - Quote, the script block that quotes text for a script
                - OnOutput, the script block that shows a check's last line
                - FailedTestLines, the script that lists each failed test

        .EXAMPLE
            Get-MFPreFlightBuildTestResult -Context $context

            #### DESCRIPTION
            Run the BuildTest check with the run's shared state, and return its result.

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
        $step = 'BuildTest'
        $root = $Context.Root
        $newResult = $Context.NewResult
        $built = $Context.Built
        $quote = $Context.Quote
        $onOutput = $Context.OnOutput
        $failedTestLines = $Context.FailedTestLines
        Write-Verbose "Testing the build of $root"
        $buildFolder = Join-Path -Path $Context.WorkFolder -ChildPath 'build'
        $buildTestFolder = Join-Path -Path $root -ChildPath 'buildTest'
        if(!(Test-Path -LiteralPath $buildTestFolder))
        {
            & $newResult $step 'Skipped' 'The project has no buildTest folder'
            return
        }
        if(!$built)
        {
            & $newResult $step 'Skipped' 'Needs the Build check, to test what it built'
            return
        }
        #The project's own script, as Build and Release runs it, when the project has it
        $buildTestScript = Join-Path -Path $root -ChildPath 'scripts' -AdditionalChildPath 'Invoke-MFBuildTest.ps1'
        if(Test-Path -LiteralPath $buildTestScript)
        {
            $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onOutput -Script @"
`$r = & $(& $quote $buildTestScript) -ProjectPath $(& $quote $root) -ModuleFolder $(& $quote $buildFolder) -Output None 3>`$null
`$result = @{ Passed = `$r.Passed; Failed = `$r.Failed; Result = "`$(`$r.Result)"; FailedContainers = `$r.FailedContainers; FailedTests = @(`$r.FailedTests); Note = "`$(`$r.Note)" }
"@
            if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; return }
            if($run.Result -eq 'Skipped'){ & $newResult $step 'Skipped' $run.Note; return }
            $status = if($run.Result -eq 'Passed'){ 'Passed' }else{ 'Failed' }
            $summary = if($run.Note){ $run.Note }else{ "$($run.Passed) passed, $($run.Failed) failed, against $built" }
            & $newResult $step $status $summary @($run.FailedTests)
            return
        }
        #The build folder first in PSModulePath, so the tests find the local build as Build Test finds the release
        $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onOutput -Script @"
`$env:PSModulePath = $(& $quote $buildFolder) + [IO.Path]::PathSeparator + `$env:PSModulePath
`$r = Invoke-Pester -Path $(& $quote $buildTestFolder) -PassThru -Output None
$failedTestLines
`$result = @{ Passed = `$r.PassedCount; Failed = `$r.FailedCount; Result = "`$(`$r.Result)"; FailedContainers = `$r.FailedContainersCount; FailedTests = @(& `$failedTestLines `$r) }
"@
        if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; return }
        $status = if($run.Result -eq 'Passed' -and !$run.FailedContainers){ 'Passed' }else{ 'Failed' }
        & $newResult $step $status "$($run.Passed) passed, $($run.Failed) failed, against $built" @($run.FailedTests)
    }
}
