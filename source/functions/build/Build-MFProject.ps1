function Build-MFProject
{

    <#
        .SYNOPSIS
            Grab all the files from source, compile them into a single PowerShell module file, create a new module manifest.
            
        .DESCRIPTION
            Grab the content, functions, classes, validators etc from the .\source\ directory
            For all functions found in files in the .\source\functions directory, export them in the module manifest
            Add the contents of all scripts to a PSM1 file
            Put validators, and everything that uses them, in files of their own that the PSM1 loads: see below
            Create a new module manifest from the parameters saved with new-mfProject
            Tag as a pre-release if a semverPreRelease label is found

            A module with validators in source/validationClasses is built as three code files, as PowerShell can't use a
            validator on a class property in the file that defines it. {ModuleName}.psm1 loads {ModuleName}.Types.ps1, with
            the enums and validators, then {ModuleName}.Main.ps1, with everything else. The validators work in the module's
            own functions and classes, and aren't loaded into the session that imports it. Before ModuleForge 1.7, they were,
            through ScriptsToProcess, which stops a module importing under Constrained Language Mode, signed or not.
            -ExportEnums still builds it that way, for a module whose callers use its validators.

            Classes and enums stay inside the module unless a comment directly ahead of one exports it, as a type accelerator.
            It's a block comment, holding ModuleForgeTypeHelper: ExportAsTypeAccelerator=true; and is left out of the built
            module. The name then works for whoever imports the module, wherever they import it from. It's shared by the whole
            PowerShell process, so start it with the module's prefix. When something else already has the name, importing the
            module warns, and leaves it alone.

            Records build provenance in the header of each code file and a ModuleForge section in the manifest PrivateData: the ModuleForge version and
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
        #Use this flag to put any classes in ScriptsToProcess, for the importing session to use, and any validators with them
        [Parameter()]
        [switch]$ExportClasses,
        #Use this flag to put any enums in ScriptsToProcess, for the importing session to use, and any validators with them,
        #even when there are no enums
        [Parameter()]
        [switch]$ExportEnums,
        #Use this to keep everything in a single module file, validators and exported classes and enums included. A module
        #with a validator on a class property won't import this way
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
        [switch]$NoBuildProvenance,
        #The folder to put the module's folder in, instead of the project's build folder. Invoke-MFPreFlight gives a temporary one
        [Parameter(DontShow)]
        [string]$OutputFolder
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="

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

        $config = Read-MFProjectConfig -Path $configPath -ErrorAction Stop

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

        #With stageBuilds, the build is made beside the last one, and only replaces it once it has worked
        $stagingFolder = if($config.stageBuilds -eq $true -and !$OutputFolder){ Join-Path -Path $ModulePath -ChildPath 'build' -AdditionalChildPath '.staging' }
        $buildFolder = if($stagingFolder){ $stagingFolder }else{ $OutputFolder }
        $moduleOutputFolder = Initialize-MFBuildFolder -ModulePath $ModulePath -ModuleName $config.moduleName -BuildFolder $buildFolder

        #The ModuleForge that built this, its hashes and the CI run, for the psm1 header and the manifest.
        #Suppressed entirely (header and manifest keys) when -NoBuildProvenance is set.
        if($NoBuildProvenance)
        {
            write-verbose 'NoBuildProvenance set; skipping ModuleForge build provenance'
            $buildProvenance = $null
        }else{
            $buildProvenance = Get-MFBuildProvenance -Config $config -ConfigFile $ConfigFile
        }
        $sourceFolder = join-path -path $ModulePath -childPath 'source'
    }
    
    process{

        write-verbose "Attempt to build:`n`t`tmodule:$($config.moduleName)version:`n`t`t$VersionString"

        #References for our manifest and module root
        $moduleFileShortname = "$($config.moduleName).psm1"
        $moduleFile = join-path $moduleOutputFolder -ChildPath $moduleFileShortname
        $manifestFileShortname = "$($config.moduleName).psd1"
        $manifestFile = join-path $moduleOutputFolder -ChildPath $manifestFileShortname

        write-verbose "Will create module in:`n`t`t$moduleOutputFolder;`n`t`tModule Filename: $moduleFileShortname ;`n`t`tManifest Filename: $manifestFileShortname "

        #Start creating the moduleFile
        if($buildProvenance)
        {
            write-verbose 'Adding Header Comment'
            $buildProvenance.Header|out-file -LiteralPath $moduleFile -Force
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
        #A project New-MFProject has just made has folders and no code. Invoke-MFPreFlight reads the start of this message
        if(!$folderItemDetails)
        {
            throw "Nothing to build yet, as there are no .ps1 files to build under $sourceFolder. New-MFFunction -Name Get-Thing adds a first function, with its test"
        }
        Write-Information "File Dependency Tree:`n`n$($(get-mfdependencyTree ($folderItemDetails|Select-Object relativePath,dependencies)) -join "`n")`n" -tags 'DependencyTree'
        #Start compiling the module file and associated content
        write-verbose "`n`n`n==========================================`n`n"
        $exports = Write-MFBuildModuleContent -Item $folderItemDetails -ModuleFile $moduleFile -ModuleOutputFolder $moduleOutputFolder -ModuleName $config.moduleName -ExportClasses:$ExportClasses -ExportEnums:$ExportEnums -NoExternalFiles:$NoExternalFiles -Header $buildProvenance.Header
        if($exports.LoadsFiles)
        {
            Write-Information "$moduleFileShortname loads $($config.moduleName).Types.ps1, then $($config.moduleName).Main.ps1, as the module has validators, which must load before the code that uses them" -tags 'ModuleLayout'
        }
        if($exports.TypesToExport)
        {
            Write-Information "Exports $($exports.TypesToExport.ForEach{ "[$_]" } -join ', ') as type accelerators, as the comment ahead of each asks" -tags 'ModuleLayout'
        }
        write-verbose "`n`n`n==========================================`n`n"

        Copy-MFBuildContent -SourceFolder $sourceFolder -ModuleOutputFolder $moduleOutputFolder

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
            AliasesToExport = [string[]]@($exports.AliasesToExport | Sort-Object -Unique)
        }

        if($ReleaseNotes)
        {
            #Add the release notes if they were included. Shortened, with a link to the full notes, as PSGallery refuses a
            #manifest whose notes are over 10,600 characters, and a whole series' can be. The GitHub release keeps them in full
            #The manifest's copy is read as plain text, such as on the PowerShell Gallery, so what the changelog escaped for
            #Markdown, a commit's < > and @, goes back to how it was typed
            $plainNotes = $ReleaseNotes -replace '&lt;','<' -replace '&gt;','>' -replace "@$([char]0x200B)",'@' -replace "<$([char]0x200B)!--",'<!--'
            $manifestNotes = Limit-MFReleaseNote -ReleaseNotes $plainNotes -Version $Version -ProjectUri $config.projectUri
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
        foreach($setting in 'Tags', 'IconUri', 'RequiredModules', 'ExternalModuleDependencies', 'DefaultCommandPrefix')
        {
            if($config.$setting){ $splatManifest.$setting = $config.$setting }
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
                Version    = $buildProvenance.Version
                Psd1SHA256 = $buildProvenance.Psd1SHA256
                Psm1SHA256 = $buildProvenance.Psm1SHA256
                BuildDate  = $buildProvenance.BuildDate
            }
            if($buildProvenance.Source)
            {
                $provenance.Source = $buildProvenance.Source
            }
            $splatManifest.PrivateData.ModuleForge = $provenancePlaceholder
        }

        #FunctionsToExport
        if($exports.FunctionsToExport.count -ge 1)
        {

            write-verbose "Making these functions public: $($exports.FunctionsToExport -join ',')"
            #I'm not sure why, but the export of this is not an actual array. In the PSD1 it wont have the @(). I tried to force it unsuccessfully
            [array]$splatManifest.FunctionsToExport = [array]$exports.FunctionsToExport
        }else{
            write-warning 'No public functions'
            [array]$splatManifest.FunctionsToExport = [array]@()
        }

        #Check the build against the source, read separately, so a file left out can't ship.
        #Pester has already passed by this point, so this is the last thing that can stop it
        write-verbose 'Checking every source function is in the module, and every public function is exported'
        $missingFunctions = Get-MFMissingBuildFunction -SourcePath $sourceFolder -ModuleFile $exports.FunctionFile -FunctionsToExport $exports.FunctionsToExport
        if($missingFunctions)
        {
            $missingText = $missingFunctions.ForEach{ "  $($_.Function) ($($_.File)): $($_.Problem)" } -join "`n"
            throw "The build is missing functions from the source, so it was stopped:`n$missingText"
        }

        #If we are exporting any of our enums, classes, validators into the Global Scope, we should do it here.
        # Ideally in the future a module manifest would have ClassesToExport, EnumsToExport - but I'm not gonna hold my breath for that
        if($exports.ScriptsToProcess.count -ge 1)
        {
            write-verbose "Scripts to process on module load: $($exports.ScriptsToProcess -join ',')"
            $splatManifest.ScriptsToProcess = [array]$exports.ScriptsToProcess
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
            Write-MFManifestProvenance -ManifestFile $manifestFile -Placeholder $provenancePlaceholder -Provenance $provenance
        }
        Write-Information 'Created Module Manifest' -tags 'CreatedModuleManifest'

        if($stagingFolder){ Publish-MFStagedBuild -StagingFolder $stagingFolder -ModuleName $config.moduleName }
    }
    clean{
        #However the build ended, so a script that looks through build/ never finds half a module there
        if($stagingFolder -and (Test-Path -LiteralPath $stagingFolder)){ Remove-Item -LiteralPath $stagingFolder -Recurse -Force -ErrorAction SilentlyContinue }
    }

}