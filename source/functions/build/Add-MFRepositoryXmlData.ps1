function Add-MFRepositoryXmlData
{

    <#
        .SYNOPSIS
            Uncompress a nuspec (Which is just a zip with a different extension), parse the XML, add the URL element for the repository, recreate the ZIP file.

            
        .DESCRIPTION
            Some Nuget Package Providers (such as Github Package Manager) require a repository element with a URL attribute in order to be published correctly,
            For Githup Packages, this is so it can tie the package back to the actual repository.

            At present (March 2024), new-moduleManifest and publish-psresource do not have parameter options that works for this.
            This function provides a work-around
            
        ------------
        .EXAMPLE
            Add-MFRepositoryXmlData -RepositoryUri 'https://github.com/gituser/example' -NugetPackagePath 'c:\example\module.1.2.3-beta.4.nupkg' -Branch 'main' -Commit '1234123412341234'
            
            #### DESCRIPTION
            Unpack module.1.2.3-beta.4.nupkg to a temp location, open the NUSPEC xml and append a repository element with URL, Type, Branch and Commit attributes, repack the nupkg
            
        .INPUTS
            [String] - This function accepts string values for `repositoryUri` and `NugetPackagePath` via pipeline input by property name.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #RepositoryUri
        [Parameter(Mandatory,ValueFromPipelineByPropertyName)]
        [string]$RepositoryUri,
        #Path to the actual file in the repository, should be something like C:\Users\{UserName}\AppData\Local\Temp\LocalTestRepository\{ModuleName}.{ModuleVersion}.nupkg
        [Parameter(Mandatory,ValueFromPipelineByPropertyName)]
        [string]$NugetPackagePath,
        #Temporary path the nupkg is unpacked to before repacking. Defaults to a new, uniquely named folder in the system temp path, which is removed afterwards
        [Parameter()]
        [string]$ExtractionPath,
        #Use force to ignore remove prompt
        [Parameter()]
        [switch]$Force,
        #What branch to add to NUSPEC (Optional)
        [Parameter()]
        [string]$Branch,
        [Parameter()]
        #What commit to add to NUSPEC (Optional)
        [string]$Commit
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        #A unique folder by default, so a persistent runner, or two builds at once, never share one or hit the prompt below
        $removeExtractionPath = !$ExtractionPath
        if(!$ExtractionPath)
        {
            $ExtractionPath = join-path -path ([System.IO.Path]::GetTempPath()) -childpath "mfRepack_$(New-Guid)"
        }

    }
    
    process{
        #Check we have valid NuSpec
        $nuPackage = get-item $NugetPackagePath
        if(!$nuPackage)
        {
            throw "Unable to find: $NugetPackagePath"
        }

        if($nuPackage.Extension -ne '.nupkg')
        {
            throw "$NugetPackagePath not a .nupkg file"
        }

        write-verbose "Found nupkg file at: $($nuPackage.fullname)"

        #Published in the package, and a git remote can carry a token
        $RepositoryUri = ConvertTo-MFSafeUri -Uri $RepositoryUri

        #Get a clean extraction folder
        if(!(test-path $ExtractionPath))
        {
            write-verbose 'Creating Extraction Path'
            $null = New-Item -Path $ExtractionPath -ItemType Directory
        }else{
            Write-warning "Extraction Path will be removed and recreated`nPath: $($ExtractionPath)"
            if(!$Force)
            {
                $action = Read-Host 'Are you sure you want to continue with this action? (y/n)'
                if ($action -eq 'y') {
                    # Insert the risky action here
                    Write-warning 'Continuing with the action...'
                } else {
                    throw 'Action cancelled'
                }
            }
            if($action -eq 'y' -or $Force -eq $true)
            {
                #Probably dont need this IF statement, just a sanity check we have permission to destroy folder
                get-item -LiteralPath $ExtractionPath |remove-item -recurse -force
                $null = New-Item -Path $ExtractionPath -ItemType Directory
            }
            
        }

        write-verbose 'Extracting NuSpec Archive'
        expand-archive -path $nuPackage.FullName -DestinationPath $ExtractionPath
        write-verbose 'Searching for NuSpec file'
        $nuSpec = @(Get-ChildItem -Path $ExtractionPath -Filter *.nuspec)
        if($nuSpec.count -eq 1)
        {
            write-verbose 'Loading XML'

            

            $nuSpecXml = [xml]::new()
            $nuSpecXml.Load($nuSpec.FullName)

            #Repository Element
            $newElement = $nuSpecXml.CreateElement("repository",$nuSpecXml.package.namespaceURI)
            write-verbose 'Adding Repository Type Attribute'
            $newElement.SetAttribute('type','git')
            write-verbose 'Adding Repository URL Attribute'
            $newElement.SetAttribute('url',$RepositoryUri)

            if($Branch)
            {
                write-verbose 'Adding Repository Branch Attribute'
                $newElement.SetAttribute('branch',$Branch)
            }


            if($Commit)
            {
                write-verbose 'Adding Repository commit Attribute'
                $newElement.SetAttribute('commit',$Commit)
            }

            write-verbose 'Appending Element to XML'
            $null = $nuSpecXml.package.metadata.AppendChild($newElement)

            
            #Save, close XML and repackage


            write-verbose 'Saving the NUSPEC'
            $nuSpecXml.Save($nuspec.FullName)
            remove-variable nuSpecXml

            write-verbose 'Repacking the nuPkg'
            write-verbose "Repack Path:$ExtractionPath"
            #Something else, such as a virus scanner, can hold a file just written for a moment, so try again a few
            #times, waiting longer each time, before giving up with the error
            foreach($wait in 0,1,2,4)
            {
                if($wait){ Start-Sleep -Seconds $wait }
                try{
                    #Not Compress-Archive, which on Linux and macOS leaves out every file whose name starts with a dot,
                    #the package's own _rels/.rels included
                    Compress-MFPackageFolder -Path $ExtractionPath -DestinationPath $nuPackage.FullName -ErrorAction Stop
                    break
                }catch{
                    if($wait -eq 4){ throw }
                    write-verbose "Repack failed, trying again: $($_.Exception.Message)"
                }
            }
            write-verbose 'Finished Repack'

        }else{
            throw 'Error finding NuSpec'
        }

        if($removeExtractionPath)
        {
            write-verbose "Removing extraction path: $ExtractionPath"
            #Best-effort clean-up of a temporary folder: a leftover is harmless, and an error here would hide the result
            remove-item -LiteralPath $ExtractionPath -Recurse -Force -ErrorAction SilentlyContinue
        }

        
    }
    
}