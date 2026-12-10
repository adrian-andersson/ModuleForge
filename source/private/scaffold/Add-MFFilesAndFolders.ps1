function Add-MFFilesAndFolders
{

    <#
        .SYNOPSIS
            Add the file and folder structure required by moduleForge
            
        .DESCRIPTION
            Creates the ModuleForge source folder structure (source\functions, enums, classes,
            validationClasses, private, bin, resource) and seeds .gitignore and .mfignore placeholder
            files in each source subfolder, and source/about/en-US for about topics. Existing folders and files are left untouched. Adds /build/ and coverage.xml
            to a .gitignore at the root, making it if there isn't one, and adding only the lines it doesn't have. Finally calls
            Add-MFProjectScripts to copy the script templates into the project.


        .NOTES
            Author: Adrian Andersson
            
    #>

    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessage("PSUseSingularNouns", "", Justification = "Plural 'FilesAndFolders' reflects that the function creates multiple files and folders.")]
    PARAM(
        #Root path for the new module. Defaults to the current working directory
        [Parameter(ValueFromPipelineByPropertyName,ValueFromPipeline)]
        [string]$ModuleRoot = (Get-Item .).FullName, #Use the fullname so that we don't have problems with PSDrive, symlinks, confusing bits etc
        #The folder for exported functions: functions or public. The build reads both, so this only decides which one is created
        [Parameter()]
        [ValidateSet('functions','public')]
        [string]$PublicFolder = 'functions'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        $rootDirectories = @('source')
        $sourceDirectories = @($PublicFolder,'enums','classes','validationClasses','private','bin','resource')
        $emptyFiles = @('.gitignore','.mfignore')
        
        
    }
    
    process{
        write-verbose 'Verifying base folder structure'
        
        

        $rootDirectories.foreach{
            $fullPath = Join-Path -path $moduleRoot -ChildPath $_
            if(test-path $fullPath)
            {
                write-verbose "Directory: $fullpath is OK"
            }else{
                write-information "Directory: $fullpath not found. Will create" -tags 'FileCreation'
                try{
                    $result = new-item -itemtype directory -Path $fullPath -ErrorAction Stop
                }catch{
                    throw "Unable to make new directory: $result. Please check permissions and conflicts"
                }
            }

           

            if($_ -eq 'source')
            {
                write-verbose 'Source Folder: Checking for subdirectories and files in source folder'
                $sourceDirectories.foreach{
                    $subdirectoryFullPath = join-path -path $fullPath -childPath $_
                    
                    if(test-path $subdirectoryFullPath)
                    {
                        write-verbose "Directory: $subdirectoryFullPath is OK"
                    }else{
                        write-information "Directory: $subdirectoryFullPath not found. Will create" -tags 'FileCreation'
                        try{
                            $null = new-item -itemtype directory -Path $subdirectoryFullPath -ErrorAction Stop
                        }catch{
                            throw "Unable to make new directory: $subdirectoryFullPath. Please check permissions and conflicts"
                        }
                        
                    }
                    $emptyFiles.ForEach{
                        $filePath = join-path $subdirectoryFullPath -childPath $_
                        if(test-path $filePath)
                        {
                            write-verbose "File: $filePath is OK"
                        }else{
                            write-information "File: $filePath not found. Will create" -tags 'FileCreation'
                            try{
                                $null = new-item -itemtype File -Path $filePath -ErrorAction Stop
                            }catch{
                                throw "Unable to make new directory: $filePath. Please check permissions and conflicts"
                            }
                            
                        }

                    }

                }

            }
        }

        #About topics, by culture: source/about/en-US/about_*.help.txt, which the build puts beside the manifest for Get-Help.
        #en-US is the one PowerShell falls back to, for any culture without its own folder
        $aboutCulture = Join-Path -Path $ModuleRoot -ChildPath 'source' -AdditionalChildPath 'about','en-US'
        if(!(Test-Path -LiteralPath $aboutCulture))
        {
            write-information "Directory: $aboutCulture not found. Will create" -tags 'FileCreation'
            $null = New-Item -ItemType Directory -Path $aboutCulture -Force
        }
        foreach($file in $emptyFiles)
        {
            $filePath = Join-Path -Path $aboutCulture -ChildPath $file
            if(!(Test-Path -LiteralPath $filePath)){ $null = New-Item -ItemType File -Path $filePath }
        }

        #Keep local builds and coverage out of git. Adds only the lines a .gitignore at the root doesn't have yet
        $rootIgnore = Join-Path -Path $ModuleRoot -ChildPath '.gitignore'
        #@() around the if, as an empty array assigned from an if statement is $null
        $existing = @(if(Test-Path -LiteralPath $rootIgnore){ Get-Content -LiteralPath $rootIgnore })
        $existingPatterns = @($existing | ForEach-Object { "$_".Trim() })
        $ignores = [ordered]@{
            #Anchored to the root, as build/ alone would also ignore a source folder named build, such as source/private/build
            '/build/'      = '#Local builds, from Build-MFProject and Invoke-MFBuildPreRelease'
            'coverage.xml' = '#Code coverage, from scripts/Invoke-MFPester.ps1'
        }
        $toAdd = @(foreach($pattern in $ignores.Keys)
        {
            #The same pattern written another way, such as build, /build or /build/, already covers it
            $bare = $pattern.Trim('/')
            $alreadyIgnored = $existingPatterns.Where({ $_ -in $bare, "$bare/", "/$bare", "/$bare/" }, 'First')
            if(!$alreadyIgnored)
            {
                $ignores[$pattern]
                $pattern
            }
        })
        if($toAdd)
        {
            write-information "File: $rootIgnore - adding $(($ignores.Keys | Where-Object { $_ -in $toAdd }) -join ', ')" -tags 'FileCreation'
            $separator = @(if($existing.Count -and "$($existing[-1])".Trim()){ '' })
            Add-Content -LiteralPath $rootIgnore -Value ($separator + $toAdd)
        }

        Add-MFProjectScripts -ModulePath $moduleRoot -WarningAction SilentlyContinue

    }

}