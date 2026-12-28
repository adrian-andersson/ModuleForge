function Save-MFPreFlightRecord
{
    <#
        .SYNOPSIS
            Saves a preflight run in which no check failed, for Get-MFPreFlightRecord to read

        .DESCRIPTION
            Keeps the results of the checks that depend only on the project's files, with the git tree of those files, when it
            ran, and what each covered. When the last record is of the same files, its results for checks this run left out
            are kept too, so a quick check doesn't lose a full one.

            A run with -Since LastPass adds to the last one: what passed then, and what has changed since. So together they
            cover what the last one did, without a full run's coverage.

            Only a run with the tests is kept, or one of the same files as the last, as the record is also what -Since LastPass
            compares with.

        .EXAMPLE
            Save-MFPreFlightRecord -ModulePath C:\Projects\MyModule -Tree $tree -Result $results -TestScope All

            #### DESCRIPTION
            Remembers a full run of MyModule.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #The project's root folder, not a snapshot's
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #The files checked, from Get-MFWorkingTree
        [Parameter(Mandatory)]
        [PSCustomObject]$Tree,
        #The results of the checks that ran, not of those used again
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Result,
        #The tests the run covered: All, Affected or Changed
        [Parameter(Mandatory)]
        [string]$TestScope,
        #What Affected and Changed were compared with
        [Parameter()]
        [AllowEmptyString()]
        [string]$Base,
        #Whether that was the last pass, from -Since LastPass
        [Parameter()]
        [switch]$SinceLastPass,
        #Whether every test ran without measuring coverage, so a run that measures it doesn't use this one's result
        [Parameter()]
        [switch]$SkipCodeCoverage,
        #The ModuleForge running this
        [Parameter()]
        [AllowEmptyString()]
        [string]$ModuleForgeVersion,
        #The last record, from Get-MFPreFlightRecord
        [Parameter()]
        [AllowNull()]
        [PSCustomObject]$Last
    )
    process{
        #The rest read the history, the remote or the gallery, which can change while the files don't
        $kept = @($Result.Where({ $_.Step -in 'Tests','Lint','ProjectRules','Audit','Build','BuildTest' -and $_.Status -ne 'Skipped' }) | Select-Object -Property Step, Status, Summary, Detail, Suggestion, TestScope, Base, NoCoverage)
        foreach($item in $kept)
        {
            Write-Verbose "Keeping the result of $($item.Step)"
            $item.TestScope = $TestScope
            $item.NoCoverage = $item.Step -eq 'Tests' -and $SkipCodeCoverage
            $item.Base = if($TestScope -ne 'All'){ $Base }
            #Everything a full run covers had passed before the changes, so there's nothing it's only compared with
            $before = if($SinceLastPass -and $Last){ $Last.Results.Where({ $_.Step -eq $item.Step }, 'First')[0] }
            if($before -and $TestScope -ne 'All')
            {
                if($before.TestScope -eq 'Changed'){ $item.TestScope = 'Changed' }
                $item.Base = $before.Base
            }
        }
        if(!$kept){ write-verbose 'Nothing new to remember'; return }
        if($Last -and $Last.Project -eq $Tree.Project)
        {
            $kept = @($kept; $Last.Results.Where({ $_.Step -notin $kept.Step }))
        }elseif($kept.Step -notcontains 'Tests'){
            write-verbose 'This run had no tests, so the last pass stays as it was'
            return
        }
        $path = Get-MFPreFlightRecord -ModulePath $ModulePath -PathOnly
        if(!$path){ return }
        $record = [ordered]@{
            Format = 1
            When = [datetime]::Now.ToString('yyyy-MM-dd HH:mm')
            ModuleForge = $ModuleForgeVersion
            PowerShell = "$($PSVersionTable.PSVersion)"
            Tree = $Tree.Tree
            Project = $Tree.Project
            Results = $kept
        }
        try{
            $null = New-Item -ItemType Directory -Path (Split-Path -Path $path -Parent) -Force -ErrorAction Stop
            [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $record -Depth 8))
            write-verbose "Remembered this pass in $path"
        }catch{
            #The checks have passed either way. The next run only takes longer
            write-verbose "Unable to remember this pass: $($_.Exception.Message)"
        }
    }
}
