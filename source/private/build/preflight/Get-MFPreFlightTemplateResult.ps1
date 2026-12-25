function Get-MFPreFlightTemplateResult
{

    <#
        .SYNOPSIS
            Preflight's Templates check: whether the project's workflows and scripts match ModuleForge's templates, and
            each script a workflow calls is there. Then, in its summary, how many settings are still what they meant before
            ModuleForge had them, and check less than a new project's, as an upgrade changes the templates and not those.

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
            $templates = @(Get-MFProjectTemplate -ModulePath $root -ConfigFile $ConfigFile -ErrorAction Stop -WarningAction SilentlyContinue)
            $resourceFolder = Join-Path -Path $(if($mockPsScriptRoot){ $mockPsScriptRoot }else{ $PSScriptRoot }) -ChildPath 'resource'
            $catalog = @(Get-MFTemplateCatalog -ResourceFolder $resourceFolder -ErrorAction Stop)
            $absent = @(Get-MFWorkflowScript -ModulePath $root -Catalog $catalog -ErrorAction Stop).Where({ !$_.Exists })
            #Only the ones nobody has set, as one that's set may be a choice. Get-MFProject lists both
            $facts = Get-MFProjectFacts -ModulePath $root -Catalog $catalog -ConfigFile $ConfigFile -ErrorAction Stop
            $defaultBranch = "$(Get-MFDefaultBranch -ModulePath $root -ErrorAction Stop)"
            $differences = @(Compare-MFProjectDefault -Facts $facts -ConfigPath (Join-Path -Path $root -ChildPath $ConfigFile) -DefaultBranch $defaultBranch -ErrorAction Stop).Where({ !$_.Chosen })
        }catch{
            & $newResult $step 'Failed' "Couldn't check the templates: $($_.Exception.Message)"
            return
        }
        $outdated = $templates.Where({ $_.Status -eq 'Outdated' }).Count
        $missing = $templates.Where({ $_.Status -eq 'Missing' }).Count
        $customised = $templates.Where({ $_.Status -eq 'Customised' }).Count
        $current = $templates.Where({ $_.Status -eq 'Current' }).Count
        $leftover = $templates.Where({ $_.Status -eq 'Leftover' }).Count
        $merge = $templates.Where({ $_.Status -eq 'Merge' }).Count
        #A script this ModuleForge has in another folder, which an update moves
        $moved = $templates.Where({ $_.Status -eq 'Moved' }).Count
        $movedText = if($moved){ ", $moved to move" }
        #A workflow the project changed, whose Note names a setting it doesn't read
        $unread = $templates.Where({ $_.Status -eq 'Customised' -and $_.Note }).Count
        #A script a workflow calls that isn't there: ModuleForge's own is Missing above too, and an update adds it. Any other
        #is the project's to put back
        $calledBy = @{}
        foreach($script in $absent){ $calledBy[$script.Path] = $script.UsedBy }
        $needed = $templates.Where({ $_.Status -eq 'Missing' -and $calledBy.ContainsKey($_.Path) })
        $lost = $absent.Where({ $_.Path -notin $needed.Path })
        $neededText = if($needed){ " ($($needed.Count) called by a workflow)" }
        $lostText = if($lost){ "$($lost.Count) script$(if($lost.Count -ne 1){ 's' }) a workflow calls $(if($lost.Count -eq 1){ 'isn''t' }else{ 'aren''t' }) there. The Detail names each" }
        $attention = @(
            $lost | ForEach-Object { "$($_.Path): not there, and $($_.UsedBy) calls it" }
            $templates.Where({ $_.Status -in 'Outdated','Missing','Moved','Customised','Leftover','Merge' }) | ForEach-Object {
                $why = if($_.Status -eq 'Missing' -and $calledBy.ContainsKey($_.Path)){ ". $($calledBy[$_.Path]) calls it" }
                "$($_.Path): $($_.Status)$(if($_.Version){ " ($($_.Version))" })$why$(if($_.Note){ ". $($_.Note)" })"
            }
        )
        #A leftover changes nothing CI does, but it's clutter, and a .example can be mistaken for the real workflow
        $leftoverText = if($leftover){ ", $leftover left from an earlier ModuleForge" }
        $mergeText = if($merge){ ", $merge .new to bring across and delete" }
        $settingsText = if($differences){ ". $($differences.Count) setting$(if($differences.Count -ne 1){ 's' }) not set here check$(if($differences.Count -eq 1){ 's' }) less than in a new project: $($differences.Setting -join ', '). (Get-MFProject).DefaultDifferences has what each would change to" }
        $result = if($outdated -or $missing -or $moved)
        {
            & $newResult $step 'Warning' "$outdated outdated, $missing missing$neededText$movedText, $customised changed by you$leftoverText$mergeText. Update-MFProjectTemplate updates them$(if($lost){ ". $lostText" })" $attention -Suggestion 'Update-MFProjectTemplate'
        }elseif($lost){
            & $newResult $step 'Warning' "$current current, $customised changed by you$leftoverText$mergeText. $lostText" $attention
        }elseif($leftover -or $merge){
            & $newResult $step 'Warning' "$current current, $customised changed by you$leftoverText$mergeText. The Detail says what to do with each" $attention
        }elseif($unread){
            #Kept by every update, so nothing else brings it up to date, and the setting does nothing in it with no error
            & $newResult $step 'Warning' "$current current, $customised changed by you, $unread of them not reading a setting this project sets. The Detail names each" $attention -Suggestion 'Update-MFProjectTemplate -WriteNew'
        }else{
            & $newResult $step 'Passed' "$current current, $customised changed by you" $attention
        }
        $result.Summary += $settingsText
        $result
    }
}
