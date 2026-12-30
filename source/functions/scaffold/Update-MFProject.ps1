function Update-MFProject
{

    <#
        .SYNOPSIS
            Update the parameters of a moduleForge project
            
        .DESCRIPTION
            This command allows you to update any of the parameters that were saved with the new-mfProject function without
            having to recreate the whole project file from scratch.
            
        ------------
        .EXAMPLE
            Update-MFProject -ModuleName "UpdatedModule" -Description "An updated description for the module" -ModuleAuthors "Jane Doe" -CompanyName "UpdatedCompany" -ModuleTags "updated", "module" -ProjectUri "https://github.com/username/updated-repo" -IconUri "https://example.com/updated-icon.png" -LicenseUri "https://example.com/updated-license" -RequiredModules @("UpdatedModule1", "UpdatedModule2") -ExternalModuleDependencies @("UpdatedDependency1", "UpdatedDependency2") -PrivateData @{}

            #### DESCRIPTION
            This example demonstrates how to use the `Update-MFProject` function to update multiple parameters of an existing module project. 
            It updates the module name, description, authors, company name, tags, project URI, icon URI, license URI, required modules, external module dependencies, and private data.

            #### OUTPUT
            The function will update the specified parameters in the module project configuration file.
            
        .EXAMPLE
            Update-MFProject -ChangeLogTypes @{ ci = $true; docs = $false; security = 'Security Fixes' }

            #### DESCRIPTION
            Lists ci: commits in the changelog, leaves docs: out, and adds security: under its own heading, for releases
            and the docs changelog. The other defaults stay as they are. Get-MFGitPrefixHelp shows the result.

            #### OUTPUT
            The function will update changeLogTypes in the module project configuration file.

        .EXAMPLE
            Update-MFProject -PublishStableToPSGallery $true

            #### DESCRIPTION
            A Promote to Stable then starts the PSGallery Release workflow itself, with the stable release it made, as long
            as the workflow is there and the repository is public. Add -AllowPSGalleryPublishForPrivateRepo $true to let a
            private repository publish too.

            #### OUTPUT
            The function will update publishStableToPSGallery in the module project configuration file.

        .EXAMPLE
            Update-MFProject -LimitReleasesToBranches main, 'release/*'

            #### DESCRIPTION
            Build and Release then releases only from main and branches under release/, and stops at its first step on any
            other branch, naming the ones allowed. Dry runs still work from any branch. -LimitReleasesToBranches @() lets any
            branch release again.

            #### OUTPUT
            The function will update limitReleasesToBranches in the module project configuration file.

        .EXAMPLE
            Update-MFProject -ReleaseBehaviour SimpleSign

            #### DESCRIPTION
            Build and Release then signs each stable release with the organisation's code signing certificate, before it's
            released. It also puts the releaseModule.yml for that in the project, with the scripts it needs, unless that file
            has the project's own changes. The top of the file says how to give it the certificate. -SignPrereleases $true signs
            prereleases too, and -ReleaseBehaviour NoSign goes back to releasing without signing.

            #### OUTPUT
            The function will update releaseBehaviour in the module project configuration file.

        .EXAMPLE
            Update-MFProject -Clear RequiredModules, IconUri

            #### DESCRIPTION
            Empties both settings, as they are in a project that never set them, so moduleForgeConfig.xml needn't be edited
            by hand. The other settings stay as they are.

            #### OUTPUT
            The function will empty requiredModules and iconUri in the module project configuration file.

        .EXAMPLE
            Update-MFProject -ModuleName "UpdatedModule" -Description "An updated description for the module"

            #### DESCRIPTION
            This example demonstrates how to use the `Update-MFProject` function to update only the module name and description of an existing module project. 
            It leaves all other parameters unchanged.

            #### OUTPUT
            The function will update the module name and description in the module project configuration file.   
            
        .NOTES
            Author: Adrian Andersson

            -DefaultCommandPrefix is a legacy setting, kept for the projects that use it and no longer offered by tab completion.
            It adds a prefix when the module is imported, so the names in the source aren't the ones callers use. Write the
            prefix into each function's name instead, such as Get-ABCThing, which -FunctionPrefix does for new ones.
    #>

    [CmdletBinding(SupportsShouldProcess)]
    PARAM(
        #The name of your module
        [Parameter()]
        [ValidateScript({ Test-MFModuleName -Name $_ }, ErrorMessage = "'{0}' can't be a module name. Start with a letter or digit, and use only letters, digits, dots, hyphens and underscores, with no two dots together and no dot at the end, and not a name Windows reserves, such as CON")]
        [string]$ModuleName,
        #A description of your module. Is used as the descriptor in the module repository
        [Parameter()]
        [string]$Description,
        #Minimum PowerShell version for the built module
        [Parameter()]
        [version]$MinimumPsVersion,
        #What the Pester workflows install before running tests: None, PesterAndScriptAnalyzer or All. See New-MFProject
        [Parameter()]
        [ValidateSet('None','PesterAndScriptAnalyzer','All')]
        [string]$TestDependencies,
        #The runner that measures coverage and posts the Pester comment: Linux, Windows or None. See New-MFProject
        [Parameter()]
        [ValidateSet('Linux','Windows','None')]
        [string]$PesterCoverageRunner,
        #Other runners the tests run on, without coverage: any of Windows, macOS and Linux. @() for none. See New-MFProject
        [Parameter()]
        [AllowEmptyCollection()]
        [ValidateSet('Windows','macOS','Linux')]
        [string[]]$PesterAdditionalRunners,
        #Whether a failing test on the coverage runner fails the check. See New-MFProject
        [Parameter()]
        [bool]$PesterCoverageTestsMustPass,
        #Whether a failing test on an additional runner fails the check. See New-MFProject
        [Parameter()]
        [bool]$PesterAdditionalMustPass,
        #The total code coverage to aim for, as a percent. See New-MFProject
        [Parameter()]
        [ValidateRange(0,100)]
        [int]$CoverageTarget,
        #Whether coverage below CoverageTarget fails the check. See New-MFProject
        [Parameter()]
        [bool]$CoverageMustPass,
        #The code coverage to aim for in each file, as a percent. See New-MFProject
        [Parameter()]
        [ValidateRange(0,100)]
        [int]$FileCoverageTarget,
        #Whether a file below FileCoverageTarget fails the check. See New-MFProject
        [Parameter()]
        [bool]$FileCoverageMustPass,
        #Whether a file no test reaches, at 0%, fails the check. See New-MFProject
        [Parameter()]
        [bool]$NoFilesWithZeroCoverage,
        #Whether lint findings fail the lint check. See New-MFProject
        [Parameter()]
        [bool]$LintMustPass,
        #The Project Rules sets whose findings fail the check, such as SecretsScan. @() for none. See New-MFProject
        [Parameter()]
        [AllowEmptyCollection()]
        [string[]]$ProjectRulesMustPass,
        #Where the first release starts, while the project has no version tag: a major version, such as 1 for 1.0.0-prev001,
        #or a full version, such as 2.3.0. See New-MFProject
        [Parameter()]
        [string]$StartVersion,
        #How much of the CI source a build records in the module: Auto, Full, Minimal or None. See New-MFProject
        [Parameter()]
        [ValidateSet('Auto','Full','Minimal','None')]
        [string]$SourceProvenance,
        #Whether the Build Test workflow writes its result into the tested version's GitHub release notes. See New-MFProject
        [Parameter()]
        [bool]$BuildTestReleaseNotes,
        #Whether the changelog ends each entry with who wrote it and the pull request or commit it came in through. See New-MFProject
        [Parameter()]
        [bool]$ChangelogAttribution,
        #The branches Build and Release can release from, such as main. A name can use * and ?, such as release/*.
        #@() lets any branch release again. Dry runs work from any branch. See New-MFProject
        [Parameter()]
        [AllowEmptyCollection()]
        [ValidateScript({ $_ -match '^[^\s~^:\\\[]+$' -and $_ -notmatch '^-|\.\.|//|/$|\.lock$|^/' }, ErrorMessage = "'{0}' can't be a branch name. Use the branch's name as git shows it, such as main or release/1.6, with * or ? to match several, such as release/*")]
        [string[]]$LimitReleasesToBranches,
        #Whether a Promote to Stable starts the PSGallery release itself, with the release it made. See New-MFProject
        [Parameter()]
        [bool]$PublishStableToPSGallery,
        #Whether that can happen from a private repository too. See New-MFProject
        [Parameter()]
        [bool]$AllowPSGalleryPublishForPrivateRepo,
        #How Build and Release releases: NoSign, as it was built, or SimpleSign, signed with a code signing certificate first.
        #It puts the releaseModule.yml for it in the project too, unless that has the project's changes. See New-MFProject
        [Parameter()]
        [ValidateSet('NoSign','SimpleSign')]
        [string]$ReleaseBehaviour,
        #Whether prereleases are signed too, where ReleaseBehaviour signs. See New-MFProject
        [Parameter()]
        [bool]$SignPrereleases,
        #Azure DevOps only. Whether the release tag on a pull request releases it when it merges. See New-MFProject
        [Parameter()]
        [bool]$AllowAZDTagRelease,
        #Whether a build replaces the last one only once it has worked. See New-MFProject
        [Parameter()]
        [bool]$StageBuilds,
        #Whether test runs without coverage share the test files between several processes, one for each processor, up to 12. See New-MFProject
        [Parameter()]
        [bool]$PesterParallel,
        #Where New-MFFunction puts a new function's test: SideBySide or TestsFolder. See New-MFProject
        [Parameter()]
        [ValidateSet('SideBySide','TestsFolder')]
        [string]$PreferredTestFileLocation,
        #A few letters that start each function's noun, such as ABC for Get-ABCThing, which New-MFFunction writes into each new
        #function's name. The functions already there keep their names. -Clear FunctionPrefix for none. See New-MFProject
        [Parameter()]
        [ValidatePattern('^[A-Za-z][A-Za-z0-9]{0,9}$', ErrorMessage = "'{0}' can't be a function prefix. Use up to 10 letters and digits, starting with a letter, such as ABC")]
        [string]$FunctionPrefix,
        #The folder New-MFFunction puts exported functions in: Functions or Public. The build reads both. See New-MFProject
        [Parameter()]
        [ValidateSet('Functions','Public')]
        [string]$PreferredPublicFolder,
        #Changes to the changelog's commit prefixes, kept as changeLogTypes, so releases and the docs changelog follow them.
        #Only the changes: $true lists a known prefix such as ci, $false leaves one out, and text sets the heading, adding a
        #prefix that isn't known. Replaces the project's earlier changes, and @{} goes back to the defaults. See Get-MFGitPrefixHelp
        [Parameter()]
        [hashtable]$ChangeLogTypes,
        #Who are the primary module authors. Can expand later with add-mfmoduleAuthors command
        [Parameter()]
        [string[]]$ModuleAuthors,
        #Company Name. If you are building this module for your organisation, this is where it goes
        [Parameter()]
        [string]$CompanyName,
        #Module Tags. Used to help discoverability and compatibility in package repositories
        [Parameter()]
        [String[]]$ModuleTags,
        #Source Code Repository to use, i.e. your repositories github/azure devops uri
        [Parameter()]
        [string]$ProjectUri,
        # A URL to an icon representing this module.
        [Parameter()]
        [string]$IconUri,
        #URI to use for your projects license. Will try and use the license file if a projectUri is found
        [Parameter()]
        [string]$LicenseUri,
        #Modules that must be imported into the global environment prior to importing this module
        [Parameter()]
        [Object[]]$RequiredModules,
        #Modules that this module depends on but does not bundle - the consumer is expected to supply them
        [Parameter()]
        [String[]]$ExternalModuleDependencies,
        #If you are specifying a Default Command Prefix via your manifest, this will update that prefix
        [Parameter(DontShow)]
        [String]$DefaultCommandPrefix,
        #If you have any additional Private Data you want to add to your module manifest, add it here. Must be a hashtable - it is forwarded directly to New-ModuleManifest, which requires a hashtable
        [Parameter()]
        [hashtable]$PrivateData,
        #Settings to empty, as in a project that never set them, such as RequiredModules. The settings that are always on, off
        #or a number aren't here: give those their value instead
        [Parameter()]
        [ValidateSet('CompanyName','ModuleTags','ProjectUri','IconUri','LicenseUri','RequiredModules','ExternalModuleDependencies','FunctionPrefix','DefaultCommandPrefix','PrivateData','ChangeLogTypes','LimitReleasesToBranches','PesterAdditionalRunners','ProjectRulesMustPass')]
        [string[]]$Clear,
        #Root path of the module. Uses the current working directory by default
        [Parameter()]
        [Alias('path')]
        [string]$ModulePath = $(get-location).path,
        #Module Config File
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml'

    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="

        write-verbose 'Testing module path'
        $moduleTest = get-item $ModulePath
        if(!$moduleTest){
            throw "Unable to read from $ModulePath"
        }

        $ModulePath = $moduleTest.FullName
        write-verbose "update module config in: $ModulePath"

        #Read the config file
        write-verbose 'Importing config file'
        $configPath = join-path -path $ModulePath -ChildPath $ConfigFile

        if(!(test-path $configPath))
        {
            throw "Unable to find config file at: $configPath"
        }

        $config = Read-MFProjectConfig -Path $configPath -ErrorAction Stop

        #Set and cleared in one go is a mistake, and which was meant isn't clear
        $both = @($Clear | Where-Object { $_ -and $PSBoundParameters.ContainsKey($_) })
        if($both){ throw "Unable to both set and clear $($both -join ', '). Give a value, or -Clear, not both" }
        

    }
    
    process{

        if($ModuleName)
        {
            write-verbose "Updating Module name from: $($config.moduleName) -> $($moduleName)"
            $config.moduleName = $moduleName
        }

        if($Description)
        {
            write-verbose "Updating Module description from: $($config.description) -> $($Description)"
            $config.description = $Description
        }

        if($MinimumPsVersion)
        {
            write-verbose "Updating Module minimumPsVersion from: $($config.minimumPsVersion.tostring()) -> $($MinimumPsVersion.tostring())"
            $config.minimumPsVersion = $MinimumPsVersion
        }

        if($TestDependencies)
        {
            write-verbose "Updating Module testDependencies from: $($config.testDependencies) -> $($TestDependencies)"
            #Configs made before this setting existed don't have the property yet
            $config|Add-Member -NotePropertyName 'testDependencies' -NotePropertyValue $TestDependencies -Force
        }

        #The test runners, coverage targets, findings that fail a check, and function prefix. ContainsKey, as $false, 0 and @() are values too. Configs made before these
        #settings existed don't have the properties yet
        $checkSettings = [ordered]@{
            PesterCoverageRunner = 'pesterCoverageRunner'
            PesterAdditionalRunners = 'pesterAdditionalRunners'
            PesterCoverageTestsMustPass = 'pesterCoverageTestsMustPass'
            PesterAdditionalMustPass = 'pesterAdditionalMustPass'
            CoverageTarget = 'coverageTarget'
            CoverageMustPass = 'coverageMustPass'
            FileCoverageTarget = 'fileCoverageTarget'
            FileCoverageMustPass = 'fileCoverageMustPass'
            NoFilesWithZeroCoverage = 'noFilesWithZeroCoverage'
            LintMustPass = 'lintMustPass'
            ProjectRulesMustPass = 'projectRulesMustPass'
            FunctionPrefix = 'functionPrefix'
        }
        #ValidateSet takes any case, but the workflows match the runner names exactly, so store the template's spelling
        $runnerName = { param($name) foreach($known in 'Linux','Windows','macOS','None'){ if($known -eq $name){ return $known } } }
        #Names are matched without regard to case, so keep the first spelling of each
        $uniqueNames = {
            param($names)
            $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            #The comma keeps an empty list a list. Without it, none is nothing, which is saved as an empty object
            ,[string[]]@($names | Where-Object { $_ -and $seen.Add($_) })
        }
        foreach($parameter in $checkSettings.Keys)
        {
            if(!$PSBoundParameters.ContainsKey($parameter)){ continue }
            $value = $PSBoundParameters[$parameter]
            if($parameter -eq 'PesterCoverageRunner'){ $value = & $runnerName $value }
            if($parameter -eq 'PesterAdditionalRunners'){ $value = & $uniqueNames @($value | ForEach-Object { & $runnerName $_ }) }
            if($parameter -eq 'ProjectRulesMustPass'){ $value = & $uniqueNames $value }
            $name = $checkSettings[$parameter]
            write-verbose "Updating Module $name from: $(@($config.$name) -join ', ') -> $(@($value) -join ', ')"
            $config|Add-Member -NotePropertyName $name -NotePropertyValue $value -Force
        }

        #ContainsKey, as 0 is a start version too
        if($PSBoundParameters.ContainsKey('StartVersion'))
        {
            $start = ConvertTo-MFStartVersion -StartVersion $StartVersion
            write-verbose "Updating Module startVersion from: $($config.startVersion) -> $($start.Stored)"
            #Configs made before this setting existed don't have the property yet
            $config|Add-Member -NotePropertyName 'startVersion' -NotePropertyValue $start.Stored -Force
            #It only decides the first release, so say so when there's been one
            $released = try{
                Push-Location -LiteralPath $ModulePath
                @(Get-MFGitVersionTag -ErrorAction Stop) | Select-Object -First 1
            }catch{
                $null
            }finally{
                Pop-Location
            }
            if($released)
            {
                Write-Warning "startVersion only decides the first release, and this project has released $($released.Tag) already, so the next release carries on from there"
            }
        }

        if($SourceProvenance)
        {
            write-verbose "Updating Module sourceProvenance from: $($config.sourceProvenance) -> $($SourceProvenance)"
            #Configs made before this setting existed don't have the property yet
            $config|Add-Member -NotePropertyName 'sourceProvenance' -NotePropertyValue $SourceProvenance -Force
        }

        #Checked by whether it was passed, as $false is a value to set, not a missing one
        if($PSBoundParameters.ContainsKey('BuildTestReleaseNotes'))
        {
            write-verbose "Updating Module buildTestReleaseNotes from: $($config.buildTestReleaseNotes) -> $($BuildTestReleaseNotes)"
            #Configs made before this setting existed don't have the property yet
            $config|Add-Member -NotePropertyName 'buildTestReleaseNotes' -NotePropertyValue $BuildTestReleaseNotes -Force
        }

        #Checked by whether it was passed, as $false is a value to set, not a missing one
        if($PSBoundParameters.ContainsKey('ChangelogAttribution'))
        {
            write-verbose "Updating Module changelogAttribution from: $($config.changelogAttribution) -> $($ChangelogAttribution)"
            #Configs made before this setting existed don't have the property yet
            $config|Add-Member -NotePropertyName 'changelogAttribution' -NotePropertyValue $ChangelogAttribution -Force
        }

        #Checked by whether it was passed, as $false is a value to set, not a missing one
        if($PSBoundParameters.ContainsKey('PublishStableToPSGallery'))
        {
            write-verbose "Updating Module publishStableToPSGallery from: $($config.publishStableToPSGallery) -> $($PublishStableToPSGallery)"
            #Configs made before this setting existed don't have the property yet
            $config|Add-Member -NotePropertyName 'publishStableToPSGallery' -NotePropertyValue $PublishStableToPSGallery -Force
        }

        #Checked by whether it was passed, as $false is a value to set, not a missing one
        if($PSBoundParameters.ContainsKey('AllowPSGalleryPublishForPrivateRepo'))
        {
            write-verbose "Updating Module allowPSGalleryPublishForPrivateRepo from: $($config.allowPSGalleryPublishForPrivateRepo) -> $($AllowPSGalleryPublishForPrivateRepo)"
            #Configs made before this setting existed don't have the property yet
            $config|Add-Member -NotePropertyName 'allowPSGalleryPublishForPrivateRepo' -NotePropertyValue $AllowPSGalleryPublishForPrivateRepo -Force
        }

        if($ReleaseBehaviour)
        {
            #ValidateSet takes any case, but the workflows match the name exactly
            $behaviour = if($ReleaseBehaviour -eq 'SimpleSign'){ 'SimpleSign' }else{ 'NoSign' }
            write-verbose "Updating Module releaseBehaviour from: $($config.releaseBehaviour) -> $behaviour"
            #Configs made before this setting existed don't have the property yet
            $config|Add-Member -NotePropertyName 'releaseBehaviour' -NotePropertyValue $behaviour -Force
        }

        #Checked by whether it was passed, as $false is a value to set, not a missing one
        $switches = [ordered]@{ signPrereleases = $SignPrereleases; allowAZDTagRelease = $AllowAZDTagRelease; stageBuilds = $StageBuilds; pesterParallel = $PesterParallel }
        foreach($setting in @($switches.Keys).Where({ $PSBoundParameters.ContainsKey($_) }))
        {
            write-verbose "Updating Module $setting from: $($config.$setting) -> $($switches[$setting])"
            #Configs made before the setting existed don't have the property yet
            $config|Add-Member -NotePropertyName $setting -NotePropertyValue $switches[$setting] -Force
        }

        #Checked by whether it was passed, as @() is a value to set, letting any branch release
        if($PSBoundParameters.ContainsKey('LimitReleasesToBranches'))
        {
            #Assigned inside the if, as an if's output unrolls a list of one into a single string
            $branches = $null
            if(@($LimitReleasesToBranches).Count){ $branches = [string[]]@($LimitReleasesToBranches | Select-Object -Unique) }
            write-verbose "Updating Module limitReleasesToBranches from: $($config.limitReleasesToBranches -join ', ') -> $($branches -join ', ')"
            #Configs made before this setting existed don't have the property yet
            $config|Add-Member -NotePropertyName 'limitReleasesToBranches' -NotePropertyValue $branches -Force
        }

        if($PreferredTestFileLocation)
        {
            write-verbose "Updating Module preferredTestFileLocation from: $($config.preferredTestFileLocation) -> $($PreferredTestFileLocation)"
            #Configs made before this setting existed don't have the property yet
            $config|Add-Member -NotePropertyName 'preferredTestFileLocation' -NotePropertyValue $PreferredTestFileLocation -Force
        }

        if($PreferredPublicFolder)
        {
            write-verbose "Updating Module preferredPublicFolder from: $($config.preferredPublicFolder) -> $($PreferredPublicFolder)"
            #Configs made before this setting existed don't have the property yet
            $config|Add-Member -NotePropertyName 'preferredPublicFolder' -NotePropertyValue $PreferredPublicFolder -Force
        }

        #Checked by whether it was passed, as @{} is a value to set, going back to the defaults
        if($PSBoundParameters.ContainsKey('ChangeLogTypes'))
        {
            #Refuse what Get-MFGitChangeLog would skip with a warning, so a mistake is seen now, not in a release
            $null = Get-MFChangeLogPrefix -Change $ChangeLogTypes -WarningVariable prefixProblems -WarningAction SilentlyContinue
            if($prefixProblems)
            {
                throw "Unable to set -ChangeLogTypes: $($prefixProblems -join ' ')"
            }
            write-verbose "Updating Module changeLogTypes from: $(($config.changeLogTypes | Out-String).Trim()) -> $(($ChangeLogTypes | Out-String).Trim())"
            #Configs made before this setting existed don't have the property yet
            $config|Add-Member -NotePropertyName 'changeLogTypes' -NotePropertyValue $ChangeLogTypes -Force
        }

        if($ModuleAuthors)
        {
            write-verbose "Updating Module moduleAuthors from: $($config.moduleAuthors) -> $($ModuleAuthors)"
            $config.moduleAuthors = $ModuleAuthors
        }

        if($CompanyName)
        {
            write-verbose "Updating Module companyName from: $($config.companyName) -> $($CompanyName)"
            $config.companyName = $CompanyName
        }

        if($ModuleTags)
        {
            write-verbose "Updating Module tags from: $($config.tags) -> $($ModuleTags)"
            $config.tags = $ModuleTags
        }

        if($ProjectUri)
        {
            #Published in the module manifest, and a git remote can carry a token
            $ProjectUri = ConvertTo-MFSafeUri -Uri $ProjectUri
            write-verbose "Updating Module projectUri from: $($config.projectUri) -> $($ProjectUri)"
            $config.projectUri = $ProjectUri
        }

        if($IconUri)
        {
            write-verbose "Updating Module iconUri from: $($config.iconUri) -> $($IconUri)"
            $config.iconUri = $IconUri
        }

        if($LicenseUri)
        {
            $LicenseUri = ConvertTo-MFSafeUri -Uri $LicenseUri
            write-verbose "Updating Module licenseUri from: $($config.licenseUri) -> $($LicenseUri)"
            $config.licenseUri = $LicenseUri
        }
        if($RequiredModules)
        {
            write-verbose "Updating Module RequiredModules from: $($config.RequiredModules|convertTo-json -depth 4)`n`n`t ->`n $($RequiredModules|convertTo-json -depth 4)"
            $config.RequiredModules = $RequiredModules
        }

        if($ExternalModuleDependencies)
        {
            write-verbose "Updating Module ExternalModuleDependencies from: $($config.ExternalModuleDependencies -join '; ') -> $($ExternalModuleDependencies -join '; ')"
            $config.ExternalModuleDependencies = $ExternalModuleDependencies
        }

        if($DefaultCommandPrefix)
        {
            write-verbose "Updating Module DefaultCommandPrefix from: $($config.DefaultCommandPrefix) -> $($DefaultCommandPrefix)"
            $config.DefaultCommandPrefix = $DefaultCommandPrefix
        }

        if($PrivateData)
        {
            write-verbose "Updating Module PrivateData from: $($config.PrivateData|convertTo-json -depth 4)`n`n`t ->`n $($PrivateData|convertTo-json -depth 4)"
            $config.PrivateData = $PrivateData
        }

        if($Clear){ Clear-MFProjectSetting -Config $config -Setting $Clear }

        #Checked only when one of the two is given, so a project that has both already can still change its other settings
        if(($FunctionPrefix -or $DefaultCommandPrefix) -and $config.functionPrefix -and $config.DefaultCommandPrefix)
        {
            throw 'Unable to use FunctionPrefix with DefaultCommandPrefix, as callers would get both, as in Get-ABCABCThing. FunctionPrefix is written into each name, and DefaultCommandPrefix is added when the module is imported. -Clear empties the other one'
        }

        write-verbose "Exporting config to: $configPath"
        if($PSCmdlet.ShouldProcess($configPath, 'Update ModuleForge project configuration'))
        {
            try{
                Save-MFProjectConfig -Path $configPath -Config $config -ErrorAction Stop
            }catch{
                throw 'Error exporting config'
            }
            #How it releases is a file as well as a setting, and Build and Release stops when the two don't match
            if($ReleaseBehaviour){ Update-MFReleaseModule -ModulePath $ModulePath -ConfigFile $ConfigFile }
            #CONVENTIONS.md shows some of these settings, so bring it up to date
            $null = Update-MFConventionsBlock -ModulePath $ModulePath -ConfigFile $ConfigFile
        }
    }
}