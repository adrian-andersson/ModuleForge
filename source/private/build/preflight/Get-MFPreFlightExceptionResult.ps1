function Get-MFPreFlightExceptionResult
{

    <#
        .SYNOPSIS
            Preflight's Exceptions check: the suppressions, skipped tests and loosened checks added since the work began.

        .DESCRIPTION
            One of Invoke-MFPreFlight's checks, run in its own function so each can be read and tested alone. Returns the
            check's result, made with the context's NewResult. The context is the run's shared state, which
            Invoke-MFPreFlight builds once. This check reads:
                - Root, the project root, or the snapshot being checked
                - NewResult, the script block that makes a result
                - GetSince, the script block that finds where the work began
                - Quote, the script block that quotes text for a script
                - OnOutput, the script block that shows a check's last line

        .EXAMPLE
            Get-MFPreFlightExceptionResult -Context $context

            #### DESCRIPTION
            Run the Exceptions check with the run's shared state, and return its result.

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
        $step = 'Exceptions'
        $root = $Context.Root
        $newResult = $Context.NewResult
        $getSince = $Context.GetSince
        $quote = $Context.Quote
        $onOutput = $Context.OnOutput
        Write-Verbose "Listing the exceptions added in $root"
        $script = Join-Path -Path $root -ChildPath 'scripts' -AdditionalChildPath 'Get-MFRuleException.ps1'
        if(!(Test-Path -LiteralPath $script))
        {
            & $newResult $step 'Skipped' 'scripts/Get-MFRuleException.ps1 is missing. Update-MFProjectTemplate adds it' -Suggestion 'Update-MFProjectTemplate'
            return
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
            return
        }
        $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onOutput -Script @"
`$r = & $(& $quote $script) -ProjectPath $(& $quote $root) -Base $(& $quote $since.Base)
`$result = @{ Exceptions = @(`$r.Exceptions | ForEach-Object { @{ Kind = `$_.Kind; Where = "`$(`$_.Path)`$(if(`$_.Line){ ":`$(`$_.Line)" })"; Name = `$_.Name; Detail = `$_.Detail } }) }
"@
        if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; return }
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
}
