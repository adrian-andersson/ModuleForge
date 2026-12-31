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
                - ProjectRoot, the project's own root, even when Root is a snapshot. Root when it's missing
            The Detail gives each check's first 20 findings. When a check has more, every finding is saved with
            Save-MFPreFlightDetail, and the Detail names the file. A check with a Note, on what to do about its findings,
            or with findings justified in the code, has those in its Detail too.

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
        #The project's own root, not a snapshot's, names the file every finding is saved to
        $detailRoot = if($Context.ProjectRoot){ $Context.ProjectRoot }else{ $root }
        Write-Verbose "Auditing the module in $root"
        $script = Join-Path -Path $root -ChildPath 'scripts' -AdditionalChildPath 'Invoke-MFModuleAudit.ps1'
        if(!(Test-Path -LiteralPath $script))
        {
            & $newResult $step 'Skipped' 'scripts/Invoke-MFModuleAudit.ps1 is missing. Update-MFProjectTemplate adds it' -Suggestion 'Update-MFProjectTemplate'
            return
        }
        $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onOutput -Script @"
`$r = & $(& $quote $script) -ProjectPath $(& $quote $root)
#Every check's findings, by their path from the project root
`$result = @{ Checks = @(`$r.Checks | ForEach-Object {
    `$all = @(`$_.Findings)
    @{ Name = `$_.Name; Status = "`$(`$_.Status)"; Findings = `$all.Count; Note = "`$(`$_.Note)"; Justified = @(`$_.Justified | Where-Object { `$_ } | ForEach-Object { "`$(`$_.Path): `$(`$_.Reason)" }); All = @(`$all | ForEach-Object { @{ Path = `$_.Path; Name = `$_.Name; Reason = `$_.Reason } }) }
}) }
"@
        if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; return }
        #Each check's first 20 findings. When a check has more, every finding is saved to a file the Detail names
        $shown = 20
        $all = @(foreach($auditCheck in @($run.Checks)){ foreach($finding in @($auditCheck.All)){ [PSCustomObject][ordered]@{ Check = $auditCheck.Name; Path = $finding.Path; Name = $finding.Name; Reason = $finding.Reason } } })
        $cut = @($run.Checks).Where({ @($_.All).Count -gt $shown })
        $savedTo = Save-MFPreFlightDetail -ProjectRoot $detailRoot -Step $step -Finding $(if($cut){ $all })
        $checks = @(foreach($auditCheck in @($run.Checks))
        {
            $findings = @($auditCheck.All)
            $where = @($findings | Select-Object -First $shown | ForEach-Object { '{0}: {1}' -f $_.Path, $_.Reason }) + @(if($findings.Count -gt $shown){ "and $($findings.Count - $shown) more, with every finding in $savedTo" })
            $detail = [ordered]@{ Name = $auditCheck.Name; Status = $auditCheck.Status; Findings = $auditCheck.Findings; Where = $where }
            if($auditCheck.Note){ $detail.Note = $auditCheck.Note }
            if($auditCheck.Justified){ $detail.Justified = @($auditCheck.Justified) }
            [PSCustomObject]$detail
        })
        $count = @{}
        foreach($auditCheck in $checks){ $count[$auditCheck.Name] = [int]$auditCheck.Findings }
        $plural = { param([int]$Number, [string]$One, [string]$Many) if($Number -eq 1){ "1 $One" }else{ "$Number $Many" } }
        $summary = @(
            if($count['LeftOut']){ "$(& $plural $count['LeftOut'] 'file' 'files') the build leaves out" }
            if($count['Untested']){ & $plural $count['Untested'] 'file with no test' 'files with no test' }
            if($count['Uncalled']){ "$(& $plural $count['Uncalled'] 'private function' 'private functions') nothing calls" }
            if($count['Undefined']){ "$(& $plural $count['Undefined'] 'command' 'commands') called that nothing provides" }
            if($count['Clash']){ & $plural $count['Clash'] 'name that clashes' 'names that clash' }
        ) -join ', '
        if(!$summary){ $summary = "Nothing left out of the build, every file has a test, every private function is called, $(if($count.ContainsKey('Clash')){ 'every command called is provided, and no names clash' }else{ 'and every command called is provided' })" }
        #TestSize and Similar give hints, never findings, so they're added to the summary without changing the status
        $hints = @(
            if($count['TestSize']){ "$(& $plural $count['TestSize'] 'test is' 'tests are') at least 5 times as long as the code tested" }
            if($count['Similar']){ & $plural $count['Similar'] 'place where functions repeat the same code' 'places where functions repeat the same code' }
        )
        if($hints){ $summary += ". $(if($hints.Count -eq 1){ 'A hint' }else{ 'Hints' }): $($hints -join ', ')" }
        $justified = @{}
        foreach($auditCheck in $checks){ $justified[$auditCheck.Name] = @($auditCheck.Justified | Where-Object { $_ }).Count }
        if($justified['Similar']){ $summary += ". $(& $plural $justified['Similar'] 'repeat is' 'repeats are') justified in the code" }
        if($justified['Clash']){ $summary += ". $(& $plural $justified['Clash'] 'function replaces one' 'functions replace some') of PowerShell's commands on purpose" }
        $status = if($checks.Where({ $_.Status -eq 'Findings' })){ 'Findings' }else{ 'Passed' }
        & $newResult $step $status $summary $checks
    }
}
