function Get-MFPreFlightReuse
{
    <#
        .SYNOPSIS
            The results of preflight's last pass that still hold, by check, so those checks needn't run again

        .DESCRIPTION
            A result is used again when the project's files are the same as when it was made, committed or not, and it covered at
            least the tests asked for now. The summary says so, with when it ran.

            Only checks that depend on nothing but the files are here. What reads the history, the remote or the PowerShell
            Gallery always runs, and is quick. Build runs again when BuildTest has to, as its build isn't kept.

        .EXAMPLE
            $reuse = Get-MFPreFlightReuse -Record $record -Tree $tree -Step $steps -TestScope All

            #### DESCRIPTION
            What the last pass already checked, such as $reuse['Tests'].

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([hashtable])]
    PARAM(
        #The last pass, from Get-MFPreFlightRecord
        [Parameter()]
        [AllowNull()]
        [PSCustomObject]$Record,
        #The project's files now, from Get-MFWorkingTree
        [Parameter()]
        [AllowNull()]
        [PSCustomObject]$Tree,
        #The checks being run
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]$Step,
        #The tests being run: All, Affected or Changed
        [Parameter(Mandatory)]
        [string]$TestScope,
        #What Affected and Changed are compared with
        [Parameter()]
        [AllowEmptyString()]
        [string]$Base,
        #Whether this run leaves coverage out. One that measures it can't use the tests of a run that didn't
        [Parameter()]
        [switch]$SkipCodeCoverage
    )
    process{
        $reuse = @{}
        if(!$Record -or !$Tree -or !$Tree.Project -or $Record.Project -ne $Tree.Project){ return $reuse }

        #A full run covers any. A narrower one covers the same or less, compared with the same commit, or when everything had
        #passed before it
        $rank = @{ Changed = 1; Affected = 2; All = 3 }
        foreach($result in @($Record.Results))
        {
            Write-Verbose "The last pass has a result for $($result.Step)"
            $covers = $result.TestScope -eq 'All' -or ($rank["$($result.TestScope)"] -ge $rank[$TestScope] -and (!$result.Base -or $result.Base -eq $Base))
            if($result.Step -eq 'Tests' -and $TestScope -eq 'All' -and $result.NoCoverage -and !$SkipCodeCoverage){ continue }
            if($result.Step -notin $Step -or ($result.Step -in 'Tests','ProjectRules' -and !$covers)){ continue }
            $again = $result | Select-Object -Property Step, Status, Summary, Detail, Suggestion
            $again.Summary = "$($result.Summary) (from the run at $($Record.When), as nothing has changed since. -Force runs it again)"
            $reuse[$result.Step] = $again
        }
        if($Step -contains 'BuildTest' -and !$reuse.ContainsKey('BuildTest')){ $reuse.Remove('Build') }
        $reuse
    }
}
