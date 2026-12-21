function Get-MFPreFlightAuditResult
{

    <#
        .SYNOPSIS
            Preflight's Audit check: runs the project's module audit in a new process and counts what each check found.

        .DESCRIPTION
            One of Invoke-MFPreFlight's checks, run in its own function so each can be read and tested alone. Returns the
            check's result, made with the context's NewResult. The context is the run's shared state, which
            Invoke-MFPreFlight builds once. This check reads:
                - Root, the project root, or the snapshot being checked
                - NewResult, the script block that makes a result
                - Quote, the script block that quotes text for a script
                - OnOutput, the script block that shows a check's last line

        .EXAMPLE
            Get-MFPreFlightAuditResult -Context $context

            #### DESCRIPTION
            Run the Audit check with the run's shared state, and return its result.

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
        $step = 'Audit'
        $root = $Context.Root
        $newResult = $Context.NewResult
        $quote = $Context.Quote
        $onOutput = $Context.OnOutput
        Write-Verbose "Auditing the module in $root"
        $script = Join-Path -Path $root -ChildPath 'scripts' -AdditionalChildPath 'Invoke-MFModuleAudit.ps1'
        if(!(Test-Path -LiteralPath $script))
        {
            & $newResult $step 'Skipped' 'scripts/Invoke-MFModuleAudit.ps1 is missing. Update-MFProjectTemplate adds it'
            return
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
        if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; return }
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
        #TestSize gives hints, never findings, so it's added to the summary without changing the status
        if($count['TestSize']){ $summary += ". A hint: $(& $plural $count['TestSize'] 'test is' 'tests are') at least 5 times as long as the code tested" }
        $status = if($checks.Where({ $_.Status -eq 'Findings' })){ 'Findings' }else{ 'Passed' }
        & $newResult $step $status $summary $checks
    }
}
