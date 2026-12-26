function Get-MFPreFlightRecord
{
    <#
        .SYNOPSIS
            Preflight's last pass, from the repository's .git folder, or nothing when there isn't one

        .DESCRIPTION
            Invoke-MFPreFlight saves each run in which no check failed, with Save-MFPreFlightRecord: the files it checked, as a
            git tree, when, the tests it covered, and its results. A later run doesn't repeat a check whose files haven't
            changed, and -Since LastPass tests only what has. It's in .git, so nothing is left in the project, and a worktree
            has its own.

            A record from another version of ModuleForge or PowerShell isn't used, as either can change a result.

        .EXAMPLE
            Get-MFPreFlightRecord -ModulePath C:\Projects\MyModule -ModuleForgeVersion 1.7.0

            #### DESCRIPTION
            The last run of MyModule that passed, if ModuleForge 1.7.0 made it.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's root folder, not a snapshot's
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #The ModuleForge running this
        [Parameter()]
        [AllowEmptyString()]
        [string]$ModuleForgeVersion,
        #Return where the record is kept, whether or not there is one
        [Parameter()]
        [switch]$PathOnly
    )
    process{
        Push-Location -LiteralPath $ModulePath
        try{
            #Both in one call, as starting git takes longer than its answer. The first is an empty line at the repository's root
            $prefix, $folder = try{ @(git rev-parse --show-prefix --git-path moduleforge 2>$null) | ForEach-Object { "$_".Trim() } }catch{ write-verbose "git isn't installed: $($_.Exception.Message)"; return }
            if($LASTEXITCODE){ return }
            if(!$folder){ return }
            #One for each project in the repository
            $prefix = "$prefix".TrimEnd('/')
            $name = if($prefix){ "preflight-$($prefix.Replace('/', '-')).json" }else{ 'preflight.json' }
            $path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath("$folder/$name")
        }finally{
            Pop-Location
        }
        if($PathOnly){ return $path }
        if(!(Test-Path -LiteralPath $path)){ return }
        $record = try{ Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }catch{ write-verbose "Unable to read ${path}: $($_.Exception.Message)" }
        if(!$record -or $record.Format -ne 1){ return }
        if("$($record.ModuleForge)" -ne $ModuleForgeVersion -or "$($record.PowerShell)" -ne "$($PSVersionTable.PSVersion)")
        {
            write-verbose "The last pass was with ModuleForge $($record.ModuleForge) on PowerShell $($record.PowerShell), so it isn't used"
            return
        }
        $record
    }
}
