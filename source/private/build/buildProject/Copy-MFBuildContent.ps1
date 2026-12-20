function Copy-MFBuildContent
{
    <#
        .SYNOPSIS
            Copies the source's resource and bin folders, and its about topics, into the built module

        .DESCRIPTION
            Copies source/resource and source/bin, when they hold anything, into folders of the same name in the
            module.

            Copies each culture folder in source/about, such as en-US, beside the manifest, where Get-Help looks.
            PowerShell falls back to en-US for a culture with no folder of its own, so en-US alone serves everyone. A
            folder that isn't named for a culture, or whose case doesn't match it, is left out with a warning, as Linux
            and macOS only find help in a folder named exactly for its culture.

        .EXAMPLE
            Copy-MFBuildContent -SourceFolder 'C:\repos\MyModule\source' -ModuleOutputFolder 'C:\repos\MyModule\build\MyModule'

            #### DESCRIPTION
            Copies MyModule's resource and bin folders, and its about topics, into the built module

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #The project's source folder
        [Parameter(Mandatory)]
        [string]$SourceFolder,
        #The folder the module is built in
        [Parameter(Mandatory)]
        [string]$ModuleOutputFolder
    )
    process{
        foreach($folder in @('resource','bin'))
        {

            write-verbose "Processing folder for content copy: $folder"

            $fullFolderPath = join-path -path $SourceFolder -ChildPath $folder
            $folderItems = @(get-mfFolderItems -path $fullFolderPath)
            if($folderItems.count -ge 1) #Now we are on PS7 we don't need to worry about measure-object
            {
                write-verbose "$($folderItems.Count) Files found, need to copy"
                $destinationFolder = join-path -path $ModuleOutputFolder -childPath $folder
                write-verbose "Destination Path will be: $destinationFolder"
                if(!(test-path -LiteralPath $destinationFolder))
                {
                    try{
                        $null = new-item -ItemType Directory -Path $destinationFolder -ErrorAction Stop
                        write-verbose 'Created Destination Folder'
                    }catch{
                        throw "Unable to make directory for: $destinationFolder"
                    }
                }
                #Make null = to suppress the object output
                $null = get-mfFolderItems -path $fullFolderPath -destination $destinationFolder -copy

                Write-Information "Copied $folder, containing $($folderItems.Count) items, to the module" -tags 'FoldersCopied'
            }
        }

        #About topics: each culture folder in source/about, such as en-US, goes beside the manifest, where Get-Help looks.
        #PowerShell falls back to en-US for a culture with no folder of its own, so en-US alone serves everyone
        $aboutFolder = join-path -path $SourceFolder -ChildPath 'about'
        foreach($cultureFolder in @(Get-ChildItem -LiteralPath $aboutFolder -Directory -ErrorAction Ignore))
        {
            write-verbose "Checking source/about/$($cultureFolder.Name) for about topics"
            $culture = try{ [cultureinfo]::GetCultureInfo($cultureFolder.Name, $true) }catch{ $null }
            #With invariant globalization, as slim Linux containers often run, .NET knows no cultures at all, so check the
            #name's shape instead: en-US, de-DE, zh-Hans-CN, in the case Linux needs
            if(!$culture -and $cultureFolder.Name -cmatch '^[a-z]{2,3}(-[A-Z][a-z]{3})?(-([A-Z]{2}|\d{3}))?$')
            {
                $culture = [PSCustomObject]@{ Name = $cultureFolder.Name }
            }
            if(!$culture -or !$culture.Name)
            {
                Write-Warning "source/about/$($cultureFolder.Name) isn't named for a culture, such as en-US, so its help isn't added to the module"
                continue
            }
            #Linux and macOS match the folder name's case, so en-us would never be found there
            if($culture.Name -cne $cultureFolder.Name)
            {
                Write-Warning "source/about/$($cultureFolder.Name) should be named $($culture.Name), as Linux and macOS only find help in a folder named exactly that, so its help isn't added to the module"
                continue
            }
            $aboutItems = @(get-mfFolderItems -path $cultureFolder.FullName)
            if($aboutItems.Count -lt 1){ continue }
            $destinationFolder = join-path -path $ModuleOutputFolder -childPath $cultureFolder.Name
            if(!(test-path -LiteralPath $destinationFolder))
            {
                $null = new-item -ItemType Directory -Path $destinationFolder -ErrorAction Stop
            }
            $null = get-mfFolderItems -path $cultureFolder.FullName -destination $destinationFolder -copy
            Write-Information "Copied $($aboutItems.Count) about topic files for $($cultureFolder.Name) to the module" -tags 'FoldersCopied'
        }
    }
}
