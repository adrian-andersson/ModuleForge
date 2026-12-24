function Get-MFMovedScript
{
    <#
        .SYNOPSIS
            Lists the scripts a project has where an earlier ModuleForge put them, and what an update should do with each

        .DESCRIPTION
            ModuleForge moves a script to another folder under scripts/ now and then, or makes it a command of its own, and
            an update has to leave the project working. Each script still at an old path gets one of these:
              Moved      one of the project's workflows calls it at its new path, and it isn't there yet. The update moves it,
                         with any changes made to it
              Leftover   nothing moves it. Either nothing calls it any more, and the update deletes it if it's unchanged,
                         or a workflow the project changed still calls it here, so it stays until that workflow is updated

            An old path is one a released ModuleForge had a script at, from the template history, that this one hasn't, or
            the top of scripts/ for a script that's now in a subfolder. So a project's own scripts are never listed.

        .EXAMPLE
            Get-MFMovedScript -ModulePath . -Catalog $catalog -History $history -Called $called

            #### DESCRIPTION
            The scripts an update would move or delete.

            #### OUTPUT
            Path                              Status   MovedTo                                        Removable
            ----                              ------   -------                                        ---------
            scripts/Get-MFCommitSummary.ps1   Moved    scripts/pull-request/Get-MFCommitSummary.ps1   True

        .OUTPUTS
            [PSCustomObject] - a row as Get-MFProjectTemplate gives it. Removable says whether it's unchanged and nothing calls
            it, so deleting it loses nothing

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #Root path of the module
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #The templates, from Get-MFTemplateCatalog
        [Parameter(Mandatory)]
        [PSCustomObject[]]$Catalog,
        #The template history, from templateHistory.psd1: each path's released versions, by hash
        [Parameter(Mandatory)]
        [hashtable]$History,
        #The scripts the project's workflows will call once updated, from Get-MFWorkflowScript
        [Parameter()]
        [PSCustomObject[]]$Called = @()
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        $scripts = $Catalog.Where({ $_.Kind -eq 'Script' })
        $templateNamed = @{}
        foreach($template in $scripts){ $templateNamed[($template.ProjectPath -split '/')[-1]] = $template }
        $calledBy = @{}
        foreach($script in $Called){ $calledBy[$script.Path] = $script.UsedBy }

        $oldPaths = @($History.Keys.Where({ $_ -like 'scripts/*.ps1' })) + @($templateNamed.Keys | ForEach-Object { "scripts/$_" })
        foreach($path in $oldPaths | Where-Object { $_ -notin $scripts.ProjectPath } | Sort-Object -Unique)
        {
            $fullPath = Join-Path -Path $ModulePath -ChildPath $path
            if(!(Test-Path -LiteralPath $fullPath -PathType Leaf)){ continue }
            Write-Verbose "Checking a script from an earlier ModuleForge: $path"
            $template = $templateNamed[($path -split '/')[-1]]
            $newPath = $template.ProjectPath
            $hash = Get-MFTemplateHash -Path $fullPath
            $known = $History[$path]
            $version = if($known -and $known.ContainsKey($hash)){ @($known[$hash])[-1] }
            $unchanged = $version -or ($template -and $hash -eq (Get-MFTemplateHash -Path $template.Source))

            $status = 'Leftover'
            $note = if($calledBy.ContainsKey($path))
            {
                "$($calledBy[$path]) still calls it here, so it stays, and gets no more updates. $(if($newPath){ "It's now $newPath. " })Bring that file up to date with Update-MFProjectTemplate -WriteNew, then run Update-MFProjectTemplate again to clear this one"
            }elseif($template -and $calledBy.ContainsKey($newPath) -and !(Test-Path -LiteralPath (Join-Path -Path $ModulePath -ChildPath $newPath) -PathType Leaf)){
                $status = 'Moved'
                "It's now $newPath. Update-MFProjectTemplate moves it$(if(!$unchanged){ ', keeping your changes' })"
            }elseif($unchanged){
                'Nothing calls it any more. Update-MFProjectTemplate deletes it, as it''s unchanged'
            }else{
                "Nothing calls it any more, and it has your changes. $(if($newPath){ "Bring what you need into $newPath, then delete it" }else{ 'Delete it if you don''t need them' })"
            }
            #The same fields as every other row of Get-MFProjectTemplate's
            [PSCustomObject]@{
                PSTypeName = 'ModuleForge.ProjectTemplate'
                Path       = $path
                Status     = $status
                Version    = $version
                Platform   = 'Any'
                Kind       = 'Script'
                Name       = $null
                FullPath   = $fullPath
                Source     = $(if($status -eq 'Moved'){ $template.Source })
                MovedTo    = $(if($status -eq 'Moved'){ $newPath })
                Removable  = [bool]($unchanged -and !$calledBy.ContainsKey($path))
                Block      = $null
                Note       = $note
            }
        }
    }
}
