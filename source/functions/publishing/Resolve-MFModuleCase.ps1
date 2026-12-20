function Resolve-MFModuleCase
{

    <#
        .SYNOPSIS
            Fix module folder casing after a NuGet install so Get-Module and Import-Module can discover the module again

        .DESCRIPTION
            NuGet package IDs are enforced as all-lowercase, but PowerShell convention is PascalCase module names.
            When a module is installed from a NuGet v2+ feed on a case-sensitive (*NIX) filesystem, the folder is
            created in lowercase while the manifest keeps its PascalCase name. That folder/manifest mismatch
            effectively breaks discoverability (Get-Module, Import-Module). This function corrects it by renaming the
            module folder to match the manifest name.

            How it works:
            Try and find a module folder based on a module name
            If module folders are found, for each one, try and find the latest Semver version
            If Semvers are identified, choose the latest
            If the latest version folder (As identified above) has a manifest, get the manifest name
            Case-Compare the manifest name with the folder name.
            If the name does not match, try and rename the folder
            If the rename fails, try it again up to 3 more times, waiting 1, 2 and then 4 seconds, as something else can hold the folder for a moment
            Then proceed to other found locations and repeat if necessary
            
        ------------
        .EXAMPLE
            Resolve-MFModuleCase -ModuleName moduleforgecasetest -Verbose
            
            #### DESCRIPTION
            VERBOSE: ===========Executing Resolve-MFModuleCase===========
            VERBOSE: Found 1 locations. Getting latest manifest
            VERBOSE: Checking folder C:\Users\example\Documents\PowerShell\Modules\moduleforgecasetest
            VERBOSE: Found latest version of: 1.0.1
            VERBOSE: Found Manifest name with: ModuleForgeCaseTest
            WARNING: Case mismatch between module folder moduleforgecasetest and ModuleForgeCaseTest
            VERBOSE: Attempt to rename folder to manifest basename to correct for casing
            VERBOSE: Folder Rename attempted

        .OUTPUTS
            [PSCustomObject] - Returns a result object per module location found, containing FolderFullName, FolderBaseName, ManifestName, RenameAttempt, and ManifestAndFolderMatch

        .NOTES
            Author: Adrian Andersson

    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #Name of the Module to resolve
        [Parameter(Mandatory,ValueFromPipeline,ValueFromPipelineByPropertyName)]
        [string]$ModuleName,
        #ModuleFolder to use. If you want to override the module locations manually, use this
        [Parameter()]
        [string[]]$ModuleFolder

    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        $folderVersionSelect = @(
            'FullName'
            'Name'
            @{
                Name = 'Semver'
                Expression = {
                    try {
                        [semver]"$($_.Name)"
                    }catch {
                        $null
                    }
                }
            }
        )
        
    }
    
    process{
        #Hold any module candidates in a collection
        $moduleCandidates = [System.Collections.Generic.List[string]]::new()
        if($ModuleFolder)
        {
            write-verbose "Checking defined folder: $ModuleFolder"
            $foundItems = Get-ChildItem -Path $ModuleFolder -Recurse -Filter $ModuleName -Directory
            $foundItems.foreach{
                $moduleCandidates.Add($_.FullName)
            }
        }else{
            $locations = $env:PSModulePath -split [IO.Path]::PathSeparator
            $locations.Foreach{
                try{
                    $foundItems = Get-ChildItem -Path $_ -Recurse -Filter $ModuleName -Directory -ErrorAction Ignore
                    $foundItems.foreach{
                        $moduleCandidates.Add($_.FullName)
                    }
                }catch{
                    Write-Warning "Skipping path $_ due to read or permission errors"
                }
                
            }
        }
        $moduleCandidates = $moduleCandidates.ToArray()
        Write-Verbose "Found $($moduleCandidates.count) locations."
        if(!$moduleCandidates -or $moduleCandidates.Count -lt 1)
        {
            Write-Warning "No module folders found for module: $ModuleName"
        }
        $moduleCandidates.forEach{
            $moduleFolderBasename = $(Get-Item $_).BaseName
            #Cleared each time round, so the last module's values can't carry over. They don't exist the first time
            Remove-Variable latestVersion,modManifest,BaseFolderRefresh -ErrorAction Ignore
            #Whilst risky, this seems a good compromise. We need to find the latest version somehow
            Write-Verbose "Checking folder $_ for latest module version"
            $latestVersion = $(Get-ChildItem -path $_|Select-Object $folderVersionSelect).where{$_.Semver}|Sort-Object -Property Semver -Descending|Select-Object -First 1
            if($latestVersion)
            {
                Write-Verbose "Found latest version of: $($latestVersion.Name)"
                $modManifest = $(Get-ChildItem -Path $latestVersion.FullName).where{$_.name -eq  "$ModuleName.psd1"}|Select-Object -first 1
                Write-Verbose "Found Manifest name with: $($modManifest.basename)"
                If($(Get-Item $_).BaseName -cne $modManifest.basename)
                {
                    Write-Warning "Case mismatch between module folder $moduleFolderBasename and $($modManifest.basename)"
                    write-verbose "Attempt to rename folder to manifest basename to correct for casing"
                    #Something else, such as a virus scanner or a sync client, can hold a folder for a moment, so try
                    #again a few times, waiting longer each time, before giving up with a warning
                    $renamed = $false
                    foreach($wait in 0,1,2,4)
                    {
                        if($wait){ Start-Sleep -Seconds $wait }
                        try{
                            Rename-Item -path $_ -NewName $modManifest.BaseName -Force -Erroraction Stop
                            $renamed = $true
                            Write-Verbose 'Folder Rename attempted'
                            break
                        }catch{
                            Write-Verbose "Folder rename failed: $($_.Exception.Message)"
                        }
                    }
                    if(!$renamed)
                    {
                        write-warning 'Error renaming folder'
                    }
                    #We need to do it this way, because we just renamed our folder, and that matters on linux
                    $Parent = Split-Path $_ -Parent
                    $NewFullPath = Join-Path $Parent $modManifest.BaseName
                    #The new name can take a moment to show after a rename, so wait for it the same way
                    $waits = if($renamed){ 0,1,2 }else{ ,0 }
                    $BaseFolderRefresh = $null
                    foreach($wait in $waits)
                    {
                        if($wait){ Start-Sleep -Seconds $wait }
                        #Try and get the new item
                        $BaseFolderRefresh = Get-Item $NewFullPath -ErrorAction Ignore
                        if($BaseFolderRefresh){ break }
                    }
                    if(!$BaseFolderRefresh)
                    {
                        #If that fails, go and get the old item
                        $BaseFolderRefresh = Get-Item $_
                    }
                    
                    [PSCustomObject]@{
                        FolderFullName = $BaseFolderRefresh.FullName
                        FolderBaseName = $BaseFolderRefresh.BaseName
                        ManifestName = $modManifest.BaseName
                        RenameAttempt = $true
                        ManifestAndFolderMatch = if($BaseFolderRefresh.BaseName -ceq $modManifest.BaseName){$true}else{$false}
                    }
                }else{
                    Write-Verbose "Case match between module folder $moduleFolderBasename and $($modManifest.basename) - All Ok"
                    [PSCustomObject]@{
                        FolderFullName = $_
                        FolderBaseName = $moduleFolderBasename
                        ManifestName = $modManifest.BaseName
                        RenameAttempt = $false
                        ManifestAndFolderMatch = if($moduleFolderBasename -ceq $modManifest.BaseName){$true}else{$false}
                    }
                }
                Write-Verbose "Finished checking folder $_"
            }else{
                Write-Warning "No module versions found for $modulename in folder $_"
            }
        }
    }
}