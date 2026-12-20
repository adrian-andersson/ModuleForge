function Build-MFProject
{

    <#
        .SYNOPSIS
            Grab all the files from source, compile them into a single PowerShell module file, create a new module manifest.
            
        .DESCRIPTION
            Grab the content, functions, classes, validators etc from the .\source\ directory
            For all functions found in files in the .\source\functions directory, export them in the module manifest
            Add the contents of all scripts to a PSM1 file
            Add the contents of any Validators to a separate external ps1 file as a module dependency
            Create a new module manifest from the parameters saved with new-mfProject
            Tag as a pre-release if a semverPreRelease label is found

            Records build provenance in the psm1 header and a ModuleForge section in the manifest PrivateData: the ModuleForge version and
            SHA256 hashes, and the build date. When the build runs in GitHub Actions or Azure Pipelines, it also
            records the commit, run ID and run attempt in a Source group, so an installed module can be traced back
            to the exact source and run that built it. The repository, branch and run URL are added for a public
            GitHub repository, as they'd name a private one. The project's sourceProvenance setting changes this:
            see New-MFProject. Local builds leave these out. -NoBuildProvenance turns all of it off.

        .EXAMPLE
            Build-MFProject -Version '0.12.2-prerelease.1'
            
            #### DESCRIPTION
            Make a PowerShell module from the current folder, and mark it as a pre-release version
            
        .NOTES
            Author: Adrian Andersson
                    
    #>

    [CmdletBinding()]
    PARAM(
        #What version are we building?
        [Parameter(Mandatory,ValueFromPipeline,ValueFromPipelineByPropertyName)]
        [semver]$Version,
        #Root path of the module. Uses the current working directory by default
        [Parameter()]
        [alias('Path')]
        [string]$ModulePath = $(get-location).path,
        #Path to the ModuleForge config file. Defaults to 'moduleForgeConfig.xml' in the module root
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml',
        #Use this flag to put any classes in ScriptsToProcess
        [Parameter()]
        [switch]$ExportClasses,
        #Use this flag to put any enums in ScriptsToProcess
        [Parameter()]
        [switch]$ExportEnums,
        #Use this to keep everything in a single module file. By default validators (and exported classes/enums) are written to separate scripts loaded via ScriptsToProcess so they resolve correctly; this switch inlines them into the module file instead
        [Parameter()]
        [switch]$NoExternalFiles,
        #Release notes to include in the module manifest and GitHub release output
        [Parameter()]
        [string]$ReleaseNotes,
        #If set, appends the release notes to the module description in the manifest
        [Parameter()]
        [switch]$IncludeReleaseNotesInDescription,
        #If set, omits the ModuleForge build provenance (the psm1 header marker and the ModuleForge section in
        #the manifest PrivateData, including the CI source and run). Provenance is on by default - the SHA256 hashes it records match the checksums
        #published on the ModuleForge release, so impacted builds can be traced if a vulnerability is found in the tooling
        [Parameter()]
        [switch]$NoBuildProvenance


    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        write-verbose 'Testing module path'
        try{
            $moduleTest = get-item -LiteralPath $ModulePath -ErrorAction SilentlyContinue
        }catch{
            $moduleTest = $null
        }
        
        if(!$moduleTest){
            throw "Unable to read from $ModulePath"
        }

        $ModulePath = $moduleTest.FullName
        write-verbose "Building from: $ModulePath"

        #Read the config file
        write-verbose 'Importing config file'
        $configPath = join-path -path $ModulePath -ChildPath $ConfigFile

        if(!(test-path -LiteralPath $configPath))
        {
            throw "Unable to find config file at: $configPath"
        }

        $config = import-clixml -LiteralPath $configPath -erroraction stop

        if(!$config)
        {
            throw "Unable to import config file from: $configPath"
        }

        #The module name becomes a folder the build deletes and recreates, so check it before anything touches the disk.
        #The config can be edited by hand, so New-MFProject and Update-MFProject checking it isn't enough
        if(!(Test-MFModuleName -Name $config.moduleName))
        {
            throw "'$($config.moduleName)', the moduleName in $ConfigFile, can't be used to build: it could point outside the build folder, or isn't a valid file name on every platform. Start with a letter or digit, and use only letters, digits, dots, hyphens and underscores, with no two dots together and no dot at the end. Change it with Update-MFProject -ModuleName"
        }

        #Reference version as a string
        $VersionString = $Version.tostring()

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

        $moduleOutputFolder = join-path -path $buildFolder -ChildPath $($config.moduleName)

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

        #Capture the ModuleForge version (including any prerelease label) and the SHA256 of the ModuleForge
        #psd1/psm1 used for this build. The prerelease label lives in PrivateData.PSData.Prerelease because a
        #manifest ModuleVersion cannot hold a SemVer prerelease tag, so get-module's .Version alone drops it.
        #The hashes provide build provenance - they match the SHA256 checksums published on the corresponding
        #ModuleForge GitHub release, letting a consumer verify which ModuleForge build produced this module.
        #Suppressed entirely (header and manifest keys) when -NoBuildProvenance is set.
        if($NoBuildProvenance)
        {
            write-verbose 'NoBuildProvenance set; skipping ModuleForge build provenance'
            $moduleHeader = $null
        }else{
            $moduleForgeDetails = (get-module 'ModuleForge' |Sort-Object -Property Version -Descending|select-object -First 1)
            if($moduleForgeDetails)
            {
                $mfVersion = $moduleForgeDetails.version.tostring()
                $mfPrerelease = $moduleForgeDetails.PrivateData.PSData.Prerelease
                if($mfPrerelease)
                {
                    $mfVersion = "$mfVersion-$mfPrerelease"
                }
                #Hash the ModuleForge psd1/psm1 from the loaded module base. Guard each so a hashing failure
                #(e.g. an unusual module layout) degrades to 'unknown' rather than failing the build.
                $mfPsd1Path = join-path -path $moduleForgeDetails.ModuleBase -ChildPath 'ModuleForge.psd1'
                $mfPsm1Path = join-path -path $moduleForgeDetails.ModuleBase -ChildPath 'ModuleForge.psm1'
                $mfPsd1Hash = if(test-path $mfPsd1Path){(Get-FileHash -Path $mfPsd1Path -Algorithm SHA256).Hash.ToLower()}else{'unknown'}
                $mfPsm1Hash = if(test-path $mfPsm1Path){(Get-FileHash -Path $mfPsm1Path -Algorithm SHA256).Hash.ToLower()}else{'unknown'}
            }else{
                $mfVersion = 'unknown'
                $mfPsd1Hash = 'unknown'
                $mfPsm1Hash = 'unknown'
            }

            #Single timestamp shared by the psm1 header and the manifest provenance block. With its UTC offset, as CI
            #runners use UTC and local builds use local time, so the same text could otherwise mean different times
            $mfBuildDate = get-date -format 'yyyy-MM-ddTHH:mm:sszzz'
            #The CI run and commit this was built from, so the module can be traced back to them once installed.
            #Nothing outside GitHub Actions or Azure Pipelines, so local builds don't record any of this.
            #The project's sourceProvenance setting decides how much: Auto (the default, and for configs made before
            #the setting existed), Full, Minimal or None. A private repository isn't named in the module unless it asks
            $sourceProvenance = if($config.sourceProvenance){ "$($config.sourceProvenance)" }else{ 'Auto' }
            if($sourceProvenance -notin 'Auto','Full','Minimal','None')
            {
                throw "sourceProvenance in $ConfigFile is '$sourceProvenance'. It should be Auto, Full, Minimal or None. Set it with Update-MFProject -SourceProvenance"
            }
            $ciProvenance = if($sourceProvenance -ne 'None'){ Get-MFCIProvenance -Detail $sourceProvenance }else{ write-verbose 'sourceProvenance is None, so no CI source is recorded' }
            $ciHeader = if($ciProvenance){ ($ciProvenance.GetEnumerator().ForEach{ "`n`tSource $($_.Key): $($_.Value)" }) -join '' }
            $moduleHeader = "<#`nModule built with ModuleForge`n`t ModuleForge Version: $mfVersion`n`tModuleForge psd1 SHA256: $mfPsd1Hash`n`tModuleForge psm1 SHA256: $mfPsm1Hash`n`tBuildDate: $mfBuildDate$ciHeader`n#>"
        }
        $sourceFolder = join-path -path $ModulePath -childPath 'source'

        #What folders do we need to copy the files contents of
        [array]$copyFolders = @('resource','bin')

        $scriptsToProcess = [System.Collections.Generic.List[string]]::new()
        $functionsToExport = [System.Collections.Generic.List[string]]::new()
        $aliasesToExport = [System.Collections.Generic.List[string]]::new()
        #$DscResourcesToExport = New-Object System.Collections.Generic.List[string] #No Dsc Support presently

    }
    
    process{

        write-verbose "Attempt to build:`n`t`tmodule:$($config.moduleName)version:`n`t`t$VersionString"

        #References for our manifest and module root
        $moduleFileShortname = "$($config.moduleName).psm1"
        $moduleFile = join-path $moduleOutputFolder -ChildPath $moduleFileShortname
        $manifestFileShortname = "$($config.moduleName).psd1"
        $manifestFile = join-path $moduleOutputFolder -ChildPath $manifestFileShortname

        write-verbose "Will create module in:`n`t`t$moduleOutputFolder;`n`t`tModule Filename: $moduleFileShortname ;`n`t`tManifest Filename: $manifestFileShortname "

        #References for external files, if needed
        $classesFileShortname = "$($config.moduleName).Classes.ps1"
        $classesFile = join-path -path $moduleOutputFolder -ChildPath $classesFileShortname

        $validatorsFileShortname = "$($config.moduleName).Validators.ps1"
        $validatorsFile = join-path -path $moduleOutputFolder -ChildPath $validatorsFileShortname

        $enumsFileShortname = "$($config.moduleName).Enums.ps1"
        $enumsFile = join-path -path $moduleOutputFolder -ChildPath $enumsFileShortname

        
        #Start creating the moduleFile
        if($moduleHeader)
        {
            write-verbose 'Adding Header Comment'
            $moduleHeader|out-file -LiteralPath $moduleFile -Force
        }else{
            #No provenance header (-NoBuildProvenance); still need to initialise/overwrite the module file
            write-verbose 'Skipping header comment; initialising empty module file'
            $null = new-item -Path $moduleFile -ItemType File -Force
        }


        
        #Do a check for DSC Resources because they change how we handle everything
        #Actually, for now lets not worry about DesiredStateConfig stuff - Future Release, 
        # - its a bit broken as of July 2024,
        # - It changes how we build modules because nestedmodules, scriptstoprocess dont work (From previous experience)
        # - I don't have any need to build DSC resources at this time, so my testing will be limited
        # - DSC Resources are being reworked by MicroSoft so this is a moving target anyway 
        write-verbose 'Checking for DSC Resources. DSC Resources add nuance to module build'
        $dscResourcesFolder = join-path -path $sourceFolder -ChildPath 'dscClasses'
        if(test-path -LiteralPath $dscResourcesFolder)
        {
            $dscResourceFiles = @(get-mfFolderItems -path $dscResourcesFolder -psScriptsOnly)
            if($dscResourceFiles.count -ge 1)
            {
                #write-warning 'DSC Resources Found - Ignoring Export Switches and Compiling to single module file'
                #$NoExternalFiles = $true
                #See above comments
                throw 'DSC is not supported in this version of moduleForge. Its on the roadmap'
            }else{
                write-verbose 'No DSC Resources found'
            }
        }else{
            #write-verbose 'No DSC folder found'
        }
        

        write-verbose 'Getting all the Script Details'
        $folderItemDetails = get-mfFolderItemDetails -path $sourceFolder
        Write-Information "File Dependency Tree:`n`n$($(get-mfdependencyTree ($folderItemDetails|Select-Object relativePath,dependencies)) -join "`n")`n" -tags 'DependencyTree'
        #Start compiling the module file and associated content
        write-verbose "`n`n`n==========================================`n`n"
        write-verbose 'Starting module Compile'
        write-debug 'Starting module Compile'
        foreach($item in $folderItemDetails)
        {
            switch($item.group)
            {
                'dscClasses' {
                    Write-Information "Processing $($item.name) as a DSCClass" -tags 'FilesProcessed'
                    write-verbose "Processing $($item.name) as a DSCClass"
                    throw 'DSC Classes currently not supported, sorry!'
                }

                #Exported functions, from source/functions or source/public
                { $_ -in 'functions','public' } {
                    Write-Information "Processing $($item.name) as a Function" -tags 'FilesProcessed'
                    write-verbose "Processing $($item.name) as a Function"

                    $item.content|out-file -LiteralPath $moduleFile -Append
                    
                    $item.functionDetails.functionName.forEach{
                        write-verbose "Adding $_ as functionToExport"
                        $functionsToExport.add($_)
                    }

                    $item.functionDetails.aliases.forEach{
                        write-verbose "Adding $_ as aliasToExport"
                        $aliasesToExport.add($_)
                    }

                    #Set-Alias or New-Alias at the top of the file, which the psm1 runs at load time
                    $item.ScriptLevelAliases.forEach{
                        if($_.Name)
                        {
                            write-verbose "Adding $($_.Name) as aliasToExport, from $($_.Text)"
                            $aliasesToExport.add($_.Name)
                        }else{
                            write-warning "$($item.name) creates an alias whose name is only known at runtime, so it will not be exported: $($_.Text). Use a literal name, or [Alias()] on the function"
                        }
                    }

                }

                'enums' {
                    Write-Information "Processing $($item.name) as a Enum" -tags 'FilesProcessed'
                    write-verbose "Processing $($item.name) as an Enum"

                    if($ExportEnums -and !$NoExternalFiles){
                        write-verbose 'Exporting enum content to external enum file'
                        $item.content|Out-file -LiteralPath $enumsFile -Append

                        if($enumsFileShortname -notIn $scriptsToProcess)
                        {
                            $scriptsToProcess.Add($enumsFileShortname)
                        }
                    }else{
                        write-verbose 'Exporting enum content to module file'
                        $item.content|out-file -LiteralPath $moduleFile -Append

                    }
                }

                'validationClasses' {
                    Write-Information "Processing $($item.name) as a ValidationClass" -tags 'FilesProcessed'
                    write-verbose "Processing $($item.name) as ValidationClass"

                    if($NoExternalFiles)
                    {
                        write-verbose 'No ExternalFiles flag set'
                        write-warning 'By setting NoExternalFiles with files in the validationClasses folder, you run the risk of your validator class objects not loading correctly.'
                        write-warning 'If your module has DSC Classes, the NoExternalFiles switch will be forced. Avoid using custom validators with DSC Modules for predictable results'
                        write-verbose 'Exporting validator content to external module file'
                        $item.content|out-file -LiteralPath $moduleFile -append
                    }else{
                        write-verbose 'Exporting validator content to external validators file'
                        $item.content|Out-file -LiteralPath $validatorsFile -Append
                        if($validatorsFileShortname -notIn $scriptsToProcess)
                        {
                            $scriptsToProcess.Add($validatorsFileShortname)
                        }

                    }
                }

                'classes' {
                    Write-Information "Processing $($item.name) as a Class" -tags 'FilesProcessed'
                    write-verbose "Processing $($item.name) as Class"

                    if($ExportClasses -and !$NoExternalFiles){
                        write-verbose 'Exporting classes content to external classes file'
                        $item.content|Out-file -LiteralPath $classesFile -Append

                        if($classesFileShortname -notIn $scriptsToProcess)
                        {
                            $scriptsToProcess.Add($classesFileShortname)
                        }

                    }else{
                        write-verbose 'Exporting classes content to external module file'
                        $item.content|out-file -LiteralPath $moduleFile -append
                    }

                }

                'private' {
                    Write-Information "Processing $($item.name) as a Private (Non Exported) Function" -tags 'FilesProcessed'
                    write-verbose "Processing $($item.name) as a Private (Non Exported) Function"

                    $item.content|out-file -LiteralPath $moduleFile -Append
                }

                Default {
                    write-warning "$($item.group) grouptype is unknown. Uncertain how to handle file: $($item.name). Will be skipped"
                }

            }
        }

        write-verbose 'Finished compiling module file'
        write-verbose "`n`n`n==========================================`n`n"



        foreach($folder in $copyFolders)
        {

            write-verbose "Processing folder for content copy: $folder"

            $fullFolderPath = join-path -path $sourceFolder -ChildPath $folder
            $folderItems = @(get-mfFolderItems -path $fullFolderPath)
            if($folderItems.count -ge 1) #Now we are on PS7 we don't need to worry about measure-object
            {
                write-verbose "$($folderItems.Count) Files found, need to copy"
                $destinationFolder = join-path -path $moduleOutputFolder -childPath $folder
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
        $aboutFolder = join-path -path $sourceFolder -ChildPath 'about'
        foreach($cultureFolder in @(Get-ChildItem -LiteralPath $aboutFolder -Directory -ErrorAction Ignore))
        {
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
            $destinationFolder = join-path -path $moduleOutputFolder -childPath $cultureFolder.Name
            if(!(test-path -LiteralPath $destinationFolder))
            {
                $null = new-item -ItemType Directory -Path $destinationFolder -ErrorAction Stop
            }
            $null = get-mfFolderItems -path $cultureFolder.FullName -destination $destinationFolder -copy
            Write-Information "Copied $($aboutItems.Count) about topic files for $($cultureFolder.Name) to the module" -tags 'FoldersCopied'
        }

        write-verbose 'Building Manifest'
        #Manifest Base
        $splatManifest = @{
            Path = $manifestFile
            RootModule = $moduleFileShortname
            Author = $($config.moduleAuthors -join ',')
            Copyright = "$(get-date -f yyyy)$(if($config.companyName){" $($config.companyName)"}else{" $($config.moduleAuthors -join ' ')"})"
            CompanyName = $config.companyName
            Description = $config.Description
            ModuleVersion = $VersionString
            Guid = $config.guid
            PowershellVersion = $config.minimumPsVersion.tostring()
            CmdletsToExport = [array]@()
            #Explicit lists rather than New-ModuleManifest's '*', so the manifest names what it exports
            #New-ModuleManifest writes an empty VariablesToExport as a commented line, which exports nothing
            VariablesToExport = [string[]]@()
            AliasesToExport = [string[]]@($aliasesToExport.ToArray() | Sort-Object -Unique)
        }

        if($ReleaseNotes)
        {
            #Add the release notes if they were included. Shortened, with a link to the full notes, as PSGallery refuses a
            #manifest whose notes are over 10,600 characters, and a whole series' can be. The GitHub release keeps them in full
            $manifestNotes = Limit-MFReleaseNote -ReleaseNotes $ReleaseNotes -Version $Version -ProjectUri $config.projectUri
            $splatManifest.releaseNotes = $manifestNotes
            if($IncludeReleaseNotesInDescription)
            {
                $splatManifest.Description = "$($config.Description)`n`n$($manifestNotes)"
            }
        }
        #Add the extra bits if present
        #Splatting really doesn't like nulls
        #Cleaned again here, so a config written before ModuleForge removed credentials can't publish a token
        if($config.licenseUri)
        {
            $splatManifest.licenseUri = ConvertTo-MFSafeUri -Uri $config.licenseUri
        }
        if($config.projecturi){
            $splatManifest.projecturi = ConvertTo-MFSafeUri -Uri $config.projecturi
        }
        if($config.tags){
            $splatManifest.tags = $config.tags
        }
        if($config.iconUri){
            $splatManifest.iconUri = $config.iconUri
        }
        if($config.requiredModules){
            $splatManifest.requiredModules = $config.RequiredModules
        }
        if($config.ExternalModuleDependencies){
            $splatManifest.ExternalModuleDependencies = $config.ExternalModuleDependencies
        }
        if($config.DefaultCommandPrefix){
            $splatManifest.DefaultCommandPrefix = $config.DefaultCommandPrefix
        }
        if($config.PrivateData){
            #Recast to a clean hashtable. The value comes back from Import-Clixml as a deserialized hashtable
            #which New-ModuleManifest rejects with 'PrivateData ... must be a hash table' when Tags/ProjectUri/etc are also set
            $splatManifest.PrivateData = [hashtable]$config.PrivateData
        }elseif(!$NoBuildProvenance){
            $splatManifest.PrivateData = @{}
        }
        #ModuleForge build provenance, as one PrivateData.ModuleForge section beside PSData. The SHA256 hashes match
        #the checksums on the ModuleForge GitHub release, and the Source values can be checked against the CI platform.
        #New-ModuleManifest writes a nested hashtable in custom PrivateData as 'System.Collections.Hashtable', losing
        #its values, so it gets a placeholder here, and the section is written over it once the manifest exists.
        #Skipped when -NoBuildProvenance is set.
        $provenancePlaceholder = 'ModuleForgeProvenancePlaceholder'
        if(!$NoBuildProvenance)
        {
            if($splatManifest.PrivateData.ContainsKey('ModuleForge'))
            {
                write-warning 'PrivateData already has a ModuleForge key in moduleForgeConfig.xml. It is replaced by the ModuleForge build provenance'
            }
            $provenance = [ordered]@{
                Version    = $mfVersion
                Psd1SHA256 = $mfPsd1Hash
                Psm1SHA256 = $mfPsm1Hash
                BuildDate  = $mfBuildDate
            }
            if($ciProvenance)
            {
                $provenance.Source = $ciProvenance
            }
            $splatManifest.PrivateData.ModuleForge = $provenancePlaceholder
        }

        #FunctionsToExport
        if($functionsToExport.count -ge 1)
        {

            write-verbose "Making these functions public: $($functionsToExport.ToArray() -join ',')"
            #I'm not sure why, but the export of this is not an actual array. In the PSD1 it wont have the @(). I tried to force it unsuccessfully
            [array]$splatManifest.FunctionsToExport = [array]$functionsToExport.ToArray()
        }else{
            write-warning 'No public functions'
            [array]$splatManifest.FunctionsToExport = [array]@()
        }

        #Check the build against the source, read separately, so a file left out can't ship.
        #Pester has already passed by this point, so this is the last thing that can stop it
        write-verbose 'Checking every source function is in the module, and every public function is exported'
        $missingFunctions = Get-MFMissingBuildFunction -SourcePath $sourceFolder -ModuleFile $moduleFile -FunctionsToExport $functionsToExport.ToArray()
        if($missingFunctions)
        {
            $missingText = $missingFunctions.ForEach{ "  $($_.Function) ($($_.File)): $($_.Problem)" } -join "`n"
            throw "The build is missing functions from the source, so it was stopped:`n$missingText"
        }

        #If we are exporting any of our enums, classes, validators into the Global Scope, we should do it here.
        # Ideally in the future a module manifest would have ClassesToExport, EnumsToExport - but I'm not gonna hold my breath for that
        if($scriptsToProcess.count -ge 1)
        {
            write-verbose "Scripts to process on module load: $($scriptsToProcess.ToArray() -join ',')"
            $splatManifest.ScriptsToProcess = [array]$scriptsToProcess.ToArray()
        }else{
            write-verbose 'No scripts to process on module load'
        }

        #This block should not trigger right now. Maybe we can add it in if we revisit DSC
        <#
        $DscResourcesToExport
        if($DscResourcesToExport.count -ge 1)
        {
            write-verbose "Included in dscResources: $($DscResourcesToExport.ToArray() -join ',')"
            $splatManifest.DscResourcesToExport = [array]$DscResourcesToExport.ToArray()

        }else{
            write-verbose 'No dsc Resources to include'
        }
        #>

        #Extra Stuff
        if($Version.PreReleaseLabel)
        {
            #Semver supplied had a pre-release label
            write-verbose 'Incrementing Prerelease Version'
            write-verbose "Setting Prerelease tag to: $($Version.PreReleaseLabel)"
            $splatManifest.Prerelease = $Version.PreReleaseLabel
            
        }

        $splatManifest.ModuleVersion = $Version
        #New-ModuleManifest can't write into a folder whose name has brackets, escaped or not, so write it in the temp
        #folder and move it into place. Any other path is written where it belongs, as before
        if([WildcardPattern]::ContainsWildcardCharacters($manifestFile))
        {
            $stagedManifest = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfManifest_$([guid]::NewGuid().Guid)" -AdditionalChildPath $manifestFileShortname
            $null = New-Item -ItemType Directory -Path (Split-Path -Path $stagedManifest -Parent) -Force
            $splatManifest.Path = $stagedManifest
            try{
                New-ModuleManifest @splatManifest
                Move-Item -LiteralPath $stagedManifest -Destination $manifestFile -Force
            }finally{
                #Clean-up of the staging folder, which may not exist if the manifest step failed, so an error here would hide that one
                Remove-Item -LiteralPath (Split-Path -Path $stagedManifest -Parent) -Recurse -Force -ErrorAction Ignore
            }
        }else{
            New-ModuleManifest @splatManifest
        }

        if(!$NoBuildProvenance)
        {
            write-verbose 'Writing the ModuleForge build provenance section into the manifest'
            $manifestText = Get-Content -LiteralPath $manifestFile -Raw
            $placeholderPattern = "(?m)^(?<indent>[ \t]*)ModuleForge = '$provenancePlaceholder'[ \t]*\r?$"
            $placeholderMatch = [regex]::Match($manifestText, $placeholderPattern)
            if(!$placeholderMatch.Success)
            {
                throw 'Unable to find where to write the ModuleForge build provenance in the manifest'
            }
            $newline = if($manifestText.Contains("`r`n")){ "`r`n" }else{ "`n" }
            $section = (Format-MFManifestBlock -Name 'ModuleForge' -Data $provenance -Indent $placeholderMatch.Groups['indent'].Value) -replace "`n",$newline
            $manifestText = $manifestText.Remove($placeholderMatch.Index, $placeholderMatch.Length).Insert($placeholderMatch.Index, $section)
            Set-Content -LiteralPath $manifestFile -Value $manifestText -NoNewline -Encoding utf8
            #Stop rather than publish a manifest that doesn't load
            $null = Import-PowerShellDataFile -LiteralPath $manifestFile -ErrorAction Stop
        }
        Write-Information 'Created Module Manifest' -tags 'CreatedModuleManifest'
    }
    
}