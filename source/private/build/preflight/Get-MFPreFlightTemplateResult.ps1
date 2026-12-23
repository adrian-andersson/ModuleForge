function Get-MFPreFlightTemplateResult
{

    <#
        .SYNOPSIS
            Preflight's Templates check: whether the project's workflows and scripts match ModuleForge's templates.

        .DESCRIPTION
            One of Invoke-MFPreFlight's checks, run in its own function so each can be read and tested alone. Returns the
            check's result, made with the context's NewResult. The context is the run's shared state, which
            Invoke-MFPreFlight builds once. This check reads:
                - Root, the project root, or the snapshot being checked
                - ConfigFile, the config file name
                - NewResult, the script block that makes a result

        .EXAMPLE
            Get-MFPreFlightTemplateResult -Context $context

            #### DESCRIPTION
            Run the Templates check with the run's shared state, and return its result.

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
        $step = 'Templates'
        $root = $Context.Root
        $ConfigFile = $Context.ConfigFile
        $newResult = $Context.NewResult
        Write-Verbose "Checking the templates in $root"
        #A failure here, such as a config the Project facts can't be read from, is this check's result, not the run's
        try{
            $templates = @(Get-MFProjectTemplate -ModulePath $root -ConfigFile $ConfigFile -ErrorAction Stop)
        }catch{
            & $newResult $step 'Failed' "Couldn't check the templates: $($_.Exception.Message)"
            return
        }
        $outdated = $templates.Where({ $_.Status -eq 'Outdated' }).Count
        $missing = $templates.Where({ $_.Status -eq 'Missing' }).Count
        $customised = $templates.Where({ $_.Status -eq 'Customised' }).Count
        $current = $templates.Where({ $_.Status -eq 'Current' }).Count
        $leftover = $templates.Where({ $_.Status -eq 'Leftover' }).Count
        #A workflow the project changed, whose Note names a setting it doesn't read
        $unread = $templates.Where({ $_.Status -eq 'Customised' -and $_.Note }).Count
        $attention = @($templates.Where({ $_.Status -in 'Outdated','Missing','Customised','Leftover' }) | ForEach-Object { "$($_.Path): $($_.Status)$(if($_.Version){ " ($($_.Version))" })$(if($_.Note){ ". $($_.Note)" })" })
        #A leftover .example changes nothing CI does, but it's clutter, and can be mistaken for the real workflow
        $leftoverText = if($leftover){ ", $leftover .example left from an earlier ModuleForge" }
        if($outdated -or $missing)
        {
            & $newResult $step 'Warning' "$outdated outdated, $missing missing, $customised changed by you$leftoverText. Update-MFProjectTemplate updates them" $attention
        }elseif($leftover){
            & $newResult $step 'Warning' "$current current, $customised changed by you$leftoverText. The Detail says what to do with each" $attention
        }elseif($unread){
            #Kept by every update, so nothing else brings it up to date, and the setting does nothing in it with no error
            & $newResult $step 'Warning' "$current current, $customised changed by you, $unread of them not reading a setting this project sets. The Detail names each" $attention
        }else{
            & $newResult $step 'Passed' "$current current, $customised changed by you" $attention
        }
    }
}
