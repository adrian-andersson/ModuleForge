function Get-MFPreFlightModuleForgeResult
{

    <#
        .SYNOPSIS
            Preflight's ModuleForge check: the ModuleForge running, against the project's pin and the newest on PSGallery.

        .DESCRIPTION
            One of Invoke-MFPreFlight's checks, run in its own function so each can be read and tested alone. Returns the
            check's result, made with the context's NewResult. The context is the run's shared state, which
            Invoke-MFPreFlight builds once. This check reads:
                - Root, the project root, or the snapshot being checked
                - NewResult, the script block that makes a result
                - ModuleForgeVersion, the running ModuleForge's version, or null

        .EXAMPLE
            Get-MFPreFlightModuleForgeResult -Context $context

            #### DESCRIPTION
            Run the ModuleForge check with the run's shared state, and return its result.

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
        $step = 'ModuleForge'
        $root = $Context.Root
        $newResult = $Context.NewResult
        $moduleForgeVersion = $Context.ModuleForgeVersion
        Write-Verbose "Checking ModuleForge $moduleForgeVersion against the project's pin"
        $pinFile = Join-Path -Path $root -ChildPath 'BuildDependencies.psd1'
        $pin = if(Test-Path -LiteralPath $pinFile){ (Import-PowerShellDataFile -LiteralPath $pinFile).ModuleForge }
        if(!$moduleForgeVersion)
        {
            & $newResult $step 'Skipped' 'Not run from the ModuleForge module, so its version is unknown'
        }else{
            $pinStatus = Get-MFDependencyPinStatus -Version $moduleForgeVersion -Pin $pin
            #And against the newest on the gallery. Offline, or a slow gallery, is a note, never a failure
            $galleryStatus = try{
                $gallery = Find-MFGalleryModuleVersion -Name 'ModuleForge' -ErrorAction Stop
                Get-MFGalleryVersionStatus -Version $moduleForgeVersion -Stable $gallery.Stable -Latest $gallery.Latest -ErrorAction Stop
            }catch{
                [PSCustomObject]@{ Status = 'Passed'; Summary = "PSGallery not checked: $($_.Exception.Message)" }
            }
            $status = if('Warning' -in $pinStatus.Status, $galleryStatus.Status){ 'Warning' }else{ $pinStatus.Status }
            #Which of the two differs says what to change. The pin comes first, as it decides what CI builds with
            $suggestion = if($pinStatus.Status -eq 'Warning'){ 'Check the ModuleForge entry in BuildDependencies.psd1' }
                elseif($galleryStatus.Status -eq 'Warning'){ 'Update-PSResource ModuleForge' }
            & $newResult $step $status "$($pinStatus.Summary). $($galleryStatus.Summary)" -Suggestion $suggestion
        }
    }
}
