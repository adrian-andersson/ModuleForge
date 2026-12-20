function Initialize-MFBuildFolder
{
    <#
        .SYNOPSIS
            Makes an empty folder for the module inside the project's build folder, and returns its path

        .DESCRIPTION
            Creates the build folder if it isn't there, then deletes and recreates the module's folder inside it, so a
            build never carries a file over from the one before.

            Before anything is deleted, it checks the module folder sits directly inside the build folder. The module
            name comes from a config that can be edited by hand, so a name holding . or .. could otherwise point the
            delete somewhere else.

        .EXAMPLE
            $moduleOutputFolder = Initialize-MFBuildFolder -ModulePath 'C:\repos\MyModule' -ModuleName 'MyModule'

            #### DESCRIPTION
            Empties C:\repos\MyModule\build\MyModule, creating it and the build folder as needed, and returns its path

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The project's root folder
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #The module's name, which names its folder inside the build folder
        [Parameter(Mandatory)]
        [string]$ModuleName
    )
    process{
        write-verbose 'Checking for a build and module folder'
        $buildFolder = join-path -path $ModulePath -childPath 'build'
        if(!(test-path -LiteralPath $buildFolder))
        {
            write-verbose "Build folder not found at: $($buildFolder), creating"
            try{
                #Save to var to lose the output
                $null = new-item -ItemType Directory -Path $buildFolder -ErrorAction Stop
            }catch{
                throw 'Unable to create build folder'
            }
        }

        $moduleOutputFolder = join-path -path $buildFolder -ChildPath $ModuleName

        #A last guard before anything is deleted: the module folder must sit directly inside the build folder.
        #GetFullPath resolves any . or .. the name check missed, without needing either folder to exist
        $fullBuildFolder = [IO.Path]::GetFullPath($buildFolder).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
        $fullModuleFolder = [IO.Path]::GetFullPath($moduleOutputFolder).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
        if([IO.Path]::GetDirectoryName($fullModuleFolder) -ne $fullBuildFolder)
        {
            throw "The module folder, $fullModuleFolder, isn't directly inside the build folder, $fullBuildFolder, so the build won't create or delete it"
        }

        if(!(test-path -LiteralPath $moduleOutputFolder))
        {
            write-verbose "Module folder not found at: $($moduleOutputFolder), creating"
            try{
                $null = new-item -ItemType Directory -Path $moduleOutputFolder -ErrorAction Stop
            }catch{
                throw 'Unable to create Module folder'
            }
        }else{
            write-verbose "Module folder found at: $($moduleOutputFolder), need to replace"
            try{
                #-LiteralPath, so nothing in the path is read as a wildcard
                remove-item -LiteralPath $moduleOutputFolder -force -Recurse -ErrorAction Stop
                #Windows can hold a brief lock on the folder after remove-item returns. Poll until it
                #clears (usually near-instant) rather than blindly sleeping a fixed couple of seconds.
                $waitUntil = (get-date).AddSeconds(5)
                while((test-path -LiteralPath $moduleOutputFolder) -and (get-date) -lt $waitUntil)
                {
                    start-sleep -Milliseconds 100
                }
                #Save to var to lose the output. More efficient than |out-null
                $null = new-item -ItemType Directory -Path $moduleOutputFolder -ErrorAction Stop
            }catch{
                throw "Unable to recreate Module folder: $($_.Exception.Message)"
            }
        }
        $moduleOutputFolder
    }
}
