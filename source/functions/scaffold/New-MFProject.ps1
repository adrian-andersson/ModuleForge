function New-MFProject
{
    <#
        .SYNOPSIS
            Capture some basic parameters, and create the scaffold file structure
            
        .DESCRIPTION
            The New-MFProject function streamlines the process of creating a scaffold (or basic structure) for a new PowerShell module.
            Whether you're building a custom module for automation, administration, or any other purpose, this function sets up the initial directory structure, essential files, and variables and properties.
            Think of it as laying the foundation for your module project.
            
        ------------
        .EXAMPLE
            New-MFProject -ModuleName "MyModule" -Description "A module for automating tasks" -ModuleAuthors "John Doe" -CompanyName "MyCompany" -ModuleTags "automation", "tasks" -ProjectUri "https://github.com/username/repo" -IconUri "https://example.com/icon.png" -LicenseUri "https://example.com/license" -RequiredModules @("Module1", "Module2") -ExternalModuleDependencies @("Dependency1", "Dependency2") -PrivateData @{}

            #### DESCRIPTION
            This example demonstrates how to use the 'new-mfProject' function to create a scaffold for a new PowerShell module named "MyModule". 
            It includes a description, authors, company name, tags, project URI, icon URI, license URI, required modules, external module dependencies, and private data.

            #### OUTPUT
            The function will create the directory structure and essential files for the new module "MyModule" in the current working directory. 
            It will also set up the specified metadata and dependencies.

        .EXAMPLE
            New-MFProject -ModuleName "MyModule" -Description "A module for automating tasks" -Scaffold GitHub

            #### DESCRIPTION
            Creates the project, then adds the GitHub Actions workflows and pull request template in the same step,
            as Add-MFGithubScaffold does. Use AzureDevOps for Azure DevOps pipelines, or both.

            #### OUTPUT
            The project scaffold, plus a .github folder with workflows and a pull request template.

        .EXAMPLE
            New-MFProject -ModuleName "MyModule" -Description "A module for automating tasks" -Scaffold GitHub,AzureDevOps -ProjectRules -AddConventions

            #### DESCRIPTION
            Sets up everything in one step: the project, the GitHub and Azure DevOps scaffolds, every Project Rules rule
            set but CLM with the Project Rules workflow enabled, as Add-MFProjectRules does, and CONVENTIONS.md and AGENTS.md for
            contributors and AI assistants, as Add-MFConventions does. Azure DevOps still needs a pipeline creating for
            each pipeline file.

            #### OUTPUT
            The project scaffold, .github and .azuredevops folders, a PSScriptAnalyzer folder of Project Rules, and
            CONVENTIONS.md and AGENTS.md.

        .NOTES
            Author: Adrian Andersson

            -DefaultCommandPrefix is a legacy setting, kept for the projects that use it and no longer offered by tab completion.
            It adds a prefix when the module is imported, so the names in the source aren't the ones callers use. Write the
            prefix into each function's name instead, such as Get-ABCThing, which -FunctionPrefix does for new ones.
    #>

    [CmdletBinding(SupportsShouldProcess)]
    [Diagnostics.CodeAnalysis.SuppressMessage('PSAvoidUsingWriteHost', '', Justification='Welcome banner is intentional decorative console output, not pipeline data')]
    PARAM(
        #The name of your module
        [Parameter(Mandatory)]
        [ValidateScript({ Test-MFModuleName -Name $_ }, ErrorMessage = "'{0}' can't be a module name. Start with a letter or digit, and use only letters, digits, dots, hyphens and underscores, with no two dots together and no dot at the end, and not a name Windows reserves, such as CON")]
        [string]$ModuleName,
        #A description of your module. Is used as the descriptor in the module repository
        [Parameter(Mandatory)]
        [string]$Description,
        #Minimum PowerShell version. Defaults to 7.6 as this is the current LTS version
        [Parameter()]
        [version]$MinimumPsVersion = [version]::new('7.6.0'),
        #Where the first release starts, used while the project has no version tag. A major version: 1 starts at
        #1.0.0-prev001, and 0 at 0.0.0-prev001. Or a full version, such as 2.3.0, for a project moved from versions it
        #has already published, though a new major is recommended. Change it before the first release with
        #Update-MFProject -StartVersion
        [Parameter()]
        [string]$StartVersion = '1',
        #What the Pester workflows install before running tests. None relies on the modules the runner already has.
        #PesterAndScriptAnalyzer installs the versions pinned in BuildDependencies.psd1. All installs everything in
        #BuildDependencies.psd1 except ModuleForge, which tests never need as they load from source
        [Parameter()]
        [ValidateSet('None','PesterAndScriptAnalyzer','All')]
        [string]$TestDependencies = 'PesterAndScriptAnalyzer',
        #The runner the Pester workflow measures coverage on: Linux, Windows or None. Linux by default. Each runner's
        #results show in the pull request's Pester comment as soon as it finishes
        [Parameter()]
        [ValidateSet('Linux','Windows','None')]
        [string]$PesterCoverageRunner = 'Linux',
        #Other runners the tests run on, without coverage: any of Windows, macOS and Linux. None by default. The coverage
        #runner is left out, as it already runs every test
        [Parameter()]
        [AllowEmptyCollection()]
        [ValidateSet('Windows','macOS','Linux')]
        [string[]]$PesterAdditionalRunners = @(),
        #Whether a failing test on the coverage runner fails the check, with a red X. On by default. Off, it's a warning,
        #and Build and Release's Pester gate passes too
        [Parameter()]
        [bool]$PesterCoverageTestsMustPass = $true,
        #Whether a failing test on an additional runner fails the check. On by default. Off, it's a warning
        [Parameter()]
        [bool]$PesterAdditionalMustPass = $true,
        #The total code coverage to aim for, as a percent. 75 by default
        [Parameter()]
        [ValidateRange(0,100)]
        [int]$CoverageTarget = 75,
        #Whether coverage below CoverageTarget fails the check. On by default. Off, it's a warning
        [Parameter()]
        [bool]$CoverageMustPass = $true,
        #The code coverage to aim for in each file, as a percent. 75 by default. A file with nothing to measure is left out
        [Parameter()]
        [ValidateRange(0,100)]
        [int]$FileCoverageTarget = 75,
        #Whether a file below FileCoverageTarget fails the check. On by default. Off, it's a warning
        [Parameter()]
        [bool]$FileCoverageMustPass = $true,
        #Whether a file no test reaches, at 0%, fails the check, whatever FileCoverageTarget is. Off by default
        [Parameter()]
        [bool]$NoFilesWithZeroCoverage = $false,
        #Whether lint findings fail the lint check. Off by default, so they're advisory
        [Parameter()]
        [bool]$LintMustPass = $false,
        #The Project Rules sets whose findings fail the Project Rules check. The rest are advisory. When not given, SecretsScan's
        #do, from when the project first adds Project Rules, here or later. @() leaves every set advisory
        [Parameter()]
        [AllowEmptyCollection()]
        [string[]]$ProjectRulesMustPass,
        #How much of the CI source a build records in the module, for builds in GitHub Actions or Azure Pipelines.
        #Auto records the repository, branch and run URL only when the repository is public, on GitHub; Full always
        #records them; Minimal records only the commit, run ID and attempt, which reveal nothing without access to the
        #repository; None records no CI source. A published module can't be unpublished, so private repositories
        #shouldn't have their names in it by default
        [Parameter()]
        [ValidateSet('Auto','Full','Minimal','None')]
        [string]$SourceProvenance = 'Auto',
        #Whether the Build Test workflow writes its result into the tested version's GitHub release notes, if Build Test
        #is enabled. On by default. Set to $false to keep the release notes as Build and Release wrote them
        [Parameter()]
        [bool]$BuildTestReleaseNotes = $true,
        #Whether the changelog ends each entry with who wrote it and the pull request or commit it came in through,
        #linked to the repository in ProjectUri. Off by default
        [Parameter()]
        [bool]$ChangelogAttribution = $false,
        #The branches Build and Release can release from, such as main. A name can use * and ?, such as release/*. The
        #repository's default branch when not given, or main without one. @() lets any branch release. A run on another
        #branch stops at its first step, unless it's a dry run, which works from any branch. Change it with Update-MFProject
        #-LimitReleasesToBranches
        [Parameter()]
        [AllowEmptyCollection()]
        [ValidateScript({ $_ -match '^[^\s~^:\\\[]+$' -and $_ -notmatch '^-|\.\.|//|/$|\.lock$|^/' }, ErrorMessage = "'{0}' can't be a branch name. Use the branch's name as git shows it, such as main or release/1.6, with * or ? to match several, such as release/*")]
        [string[]]$LimitReleasesToBranches,
        #Whether a Promote to Stable starts the PSGallery Release workflow itself, with the stable release it made. Off by
        #default. Only with the workflow there, from Add-MFProjectWorkflow -Name PSGalleryRelease, and only from a public
        #repository, unless AllowPSGalleryPublishForPrivateRepo is set too. A person still decides a version is stable
        [Parameter()]
        [bool]$PublishStableToPSGallery = $false,
        #Whether PublishStableToPSGallery can publish from a private repository. Off by default, as a version published to
        #PSGallery can only be unlisted, not deleted
        [Parameter()]
        [bool]$AllowPSGalleryPublishForPrivateRepo = $false,
        #How Build and Release releases. NoSign, the default, releases the package as it was built. SimpleSign signs it first,
        #with the organisation's code signing certificate, for machines that only run signed code. That needs the certificate
        #as secrets: the top of releaseModule.yml says how. Most projects never need it. Change it with Update-MFProject
        #-ReleaseBehaviour
        [Parameter()]
        [ValidateSet('NoSign','SimpleSign')]
        [string]$ReleaseBehaviour = 'NoSign',
        #Whether prereleases are signed too, where ReleaseBehaviour signs. Off by default, so only stable releases are
        [Parameter()]
        [bool]$SignPrereleases = $false,
        #Azure DevOps only. Whether the release tag on a pull request releases it when it merges, as a rocket reply under the
        #Release Handover's comment does. Off by default: Azure DevOps doesn't record who added a tag, or when, so the
        #release is put down to whoever completed the pull request, who vouches for a tag someone else may have added
        [Parameter()]
        [bool]$AllowAZDTagRelease = $false,
        #Whether a build is made beside the last one, in build/.staging, and replaces it only once it has worked, so a build
        #that fails leaves the last good one in build/. Off by default, so a failed build leaves nothing to use by mistake
        [Parameter()]
        [bool]$StageBuilds = $false,
        #Whether test runs that don't measure coverage share the test files between several PowerShell processes, one for each
        #processor, up to 12, here and on the additional runners. Off by default: it helps a project whose tests take minutes, and a
        #small one can be slower, as each process takes about a second to start. Test files must then be able to run beside
        #each other, and one that can't has the comment #pester:no-parallel, or #pester:no-parallel group=<name>
        #for files that only clash with each other
        [Parameter()]
        [bool]$PesterParallel = $false,
        #Where New-MFFunction puts a new function's test: SideBySide, beside the source file, or TestsFolder, in the
        #project's tests folder
        [Parameter()]
        [ValidateSet('SideBySide','TestsFolder')]
        [string]$PreferredTestFileLocation = 'SideBySide',
        #The folder for exported functions: source/public, the default since 1.5, or source/functions. The build reads both, so this decides
        #which one the project starts with, and where New-MFFunction puts an exported function
        [Parameter()]
        [ValidateSet('Functions','Public')]
        [string]$PreferredPublicFolder = 'Public',
        #A few letters that start each function's noun, such as ABC for Get-ABCThing, so the module's commands don't clash with
        #another's. New-MFFunction writes it into each new function's name. None by default
        [Parameter()]
        [ValidatePattern('^[A-Za-z][A-Za-z0-9]{0,9}$', ErrorMessage = "'{0}' can't be a function prefix. Use up to 10 letters and digits, starting with a letter, such as ABC")]
        [string]$FunctionPrefix,
        #Who are the primary module authors. Can be updated later with Update-MFProject
        [Parameter()]
        [string[]]$ModuleAuthors,
        #Company Name. If you are building this module for your organisation, this is where it goes
        [Parameter()]
        [string]$CompanyName,
        #Module Tags. Used to help discoverability and compatibility in package repositories
        [Parameter()]
        [String[]]$ModuleTags,
        #Root path of the module. Uses the current working directory by default
        [alias('Path')]
        [string]$ModulePath = $(get-location).path,
        #Project URI. Will try and read from Git if you are using a git repository. Any credentials in it are removed
        [Parameter()]
        [string]$ProjectUri = $(try{git config remote.origin.url}catch{$null}),
        #A URL to an icon representing this module
        [Parameter()]
        [string]$IconUri,
        #URI to use for your project's license. If not passed, and the project root has a LICENSE file and the project URI is a GitHub or Azure DevOps repository, links to that file
        [Parameter()]
        [string]$LicenseUri,
        #Name of the ModuleForge config file. Defaults to 'moduleForgeConfig.xml'
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml',
        #Modules that must be imported into the global environment prior to importing this module
        [Parameter()]
        [Object[]]$RequiredModules,
        #Modules that this module depends on but does not bundle - the consumer is expected to supply them
        [Parameter()]
        [String[]]$ExternalModuleDependencies,
        #Default command prefix applied to all exported function names in the module manifest
        [Parameter(DontShow)]
        [String]$DefaultCommandPrefix,
        #Additional private data to include in the module manifest PrivateData section. Must be a hashtable - it is forwarded directly to New-ModuleManifest, which requires a hashtable
        [Parameter()]
        [hashtable]$PrivateData,
        #Add the CI scaffold too. GitHub runs Add-MFGithubScaffold, AzureDevOps runs Add-MFAzureDevOpsScaffold. Pass both for both
        [Parameter()]
        [ValidateSet('GitHub','AzureDevOps')]
        [string[]]$Scaffold,
        #Add every Project Rules rule set but CLM too, as Add-MFProjectRules does, and enable the Project Rules workflow in the CI scaffold. For only some rule sets, or for CLM, use Add-MFProjectRules -RuleSet afterwards
        [Parameter()]
        [switch]$ProjectRules,
        #Add CONVENTIONS.md, the project's rules and facts for people and AI assistants, and an AGENTS.md pointing to it, as Add-MFConventions does
        [Parameter()]
        [switch]$AddConventions

    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="


        #Strip a trailing slash or backslash so later join-path calls build clean paths
        if($ModulePath -like '*\' -or $ModulePath -like '*/' )
        {
            Write-Verbose 'Superfluous \ or / character found at end of modulePath, removing'
            $ModulePath = $ModulePath.Substring(0,$($ModulePath.Length-1))
            Write-Verbose "New path = $ModulePath"
        }

        if($FunctionPrefix -and $DefaultCommandPrefix){ throw 'Unable to use FunctionPrefix with DefaultCommandPrefix, as callers would get both, as in Get-ABCABCThing. FunctionPrefix is written into each name, and DefaultCommandPrefix is added when the module is imported' }

        $configPath = join-path -path $ModulePath -childpath $configFile

        #These are published in the module manifest, and a git remote can carry a token
        $ProjectUri = ConvertTo-MFSafeUri -Uri $ProjectUri
        $LicenseUri = ConvertTo-MFSafeUri -Uri $LicenseUri

        #Refuses anything but a major or a full version, before anything is made
        $start = ConvertTo-MFStartVersion -StartVersion $StartVersion

    }
    
    process{

        write-verbose 'Validating Module Path'
        if(!(test-path $ModulePath))
        {
            throw "ModulePath: $ModulePath not found"
        }

        write-verbose 'Checking for Existing Config'
        if(test-path $configPath)
        {
            throw "Config already found at: $configPath"
        }

        if(!$LicenseUri)
        {
            $LicenseUri = Get-MFLicenseUri -ProjectUri $ProjectUri -ModulePath $ModulePath
            if($LicenseUri)
            {
                write-verbose "Using the project's license file for LicenseUri: $LicenseUri"
            }
        }


        write-verbose 'Create Folder Scaffold'
        Add-MFFilesAndFolders -moduleRoot $ModulePath -PublicFolder $PreferredPublicFolder.ToLowerInvariant()


        #Should we use JSON for this, or CLIXML.
        #The vote from the internet in July 2024 is stick to CLIXML for PowerShell centric projects. So we will do that
        $moduleForgeReference = get-module 'ModuleForge'|Sort-Object version -Descending|Select-Object -First 1
        if(! $moduleForgeReference)
        {
            $moduleForgeReference = get-module -listavailable 'ModuleForge'|Sort-Object version -Descending|Select-Object -First 1
        }

        #Only the default branch releases, unless told otherwise. main without a repository, as the workflows' pull request triggers name it.
        #Assigned inside the if, as an if's output unrolls a list of one into a single string
        $releaseBranches = $null
        if(!$PSBoundParameters.ContainsKey('LimitReleasesToBranches'))
        {
            $defaultBranch = Get-MFDefaultBranch -ModulePath $ModulePath
            $LimitReleasesToBranches = @($(if($defaultBranch){ $defaultBranch }else{ 'main' }))
        }
        if($LimitReleasesToBranches){ $releaseBranches = [string[]]@($LimitReleasesToBranches | Select-Object -Unique) }

        #ValidateSet takes any case, but the workflows match the runner names exactly, so store the template's spelling
        $runnerName = { param($name) foreach($known in 'Linux','Windows','macOS','None'){ if($known -eq $name){ return $known } } }
        #Names are matched without regard to case, so keep the first spelling of each
        $uniqueNames = {
            param($names)
            $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            #The comma keeps an empty list a list. Without it, none is nothing, which is saved as an empty object
            ,[string[]]@($names | Where-Object { $_ -and $seen.Add($_) })
        }

        #Nothing, rather than an empty list, when it wasn't given, so Add-MFProjectRules knows nobody has chosen yet
        $rulesMustPass = $null
        if($PSBoundParameters.ContainsKey('ProjectRulesMustPass')){ $rulesMustPass = & $uniqueNames $ProjectRulesMustPass }

        write-verbose 'Create config file'
        $config = [psCustomObject]@{
            #The params set from this function
            moduleName = $ModuleName
            description = $description
            minimumPsVersion = $minimumPsVersion
            startVersion = $start.Stored
            testDependencies = $TestDependencies
            pesterCoverageRunner = & $runnerName $PesterCoverageRunner
            pesterAdditionalRunners = & $uniqueNames @($PesterAdditionalRunners | ForEach-Object { & $runnerName $_ })
            pesterCoverageTestsMustPass = $PesterCoverageTestsMustPass
            pesterAdditionalMustPass = $PesterAdditionalMustPass
            coverageTarget = $CoverageTarget
            coverageMustPass = $CoverageMustPass
            fileCoverageTarget = $FileCoverageTarget
            fileCoverageMustPass = $FileCoverageMustPass
            noFilesWithZeroCoverage = $NoFilesWithZeroCoverage
            lintMustPass = $LintMustPass
            projectRulesMustPass = $rulesMustPass
            sourceProvenance = $SourceProvenance
            buildTestReleaseNotes = $BuildTestReleaseNotes
            changelogAttribution = $ChangelogAttribution
            limitReleasesToBranches = $releaseBranches
            publishStableToPSGallery = $PublishStableToPSGallery
            allowPSGalleryPublishForPrivateRepo = $AllowPSGalleryPublishForPrivateRepo
            #ValidateSet takes any case, but the workflows match the name exactly
            releaseBehaviour = $(if($ReleaseBehaviour -eq 'SimpleSign'){ 'SimpleSign' }else{ 'NoSign' })
            signPrereleases = $SignPrereleases
            allowAZDTagRelease = $AllowAZDTagRelease
            stageBuilds = $StageBuilds
            pesterParallel = $PesterParallel
            preferredTestFileLocation = $PreferredTestFileLocation
            preferredPublicFolder = $PreferredPublicFolder
            functionPrefix = $FunctionPrefix
            moduleAuthors = [array]$moduleAuthors
            companyName = $companyName
            tags = [array]$moduleTags
            #Some automatic variables
            projectUri = $projectUri
            licenseUri = $licenseUri
            guid = $(new-guid).guid
            moduleforgeVersion = $(if($moduleForgeReference){ $moduleForgeReference.Version.ToString()}else{'n/a'})
            iconUri = $iconUri
            requiredModules = $RequiredModules
            ExternalModuleDependencies = $ExternalModuleDependencies
            DefaultCommandPrefix = $DefaultCommandPrefix
            PrivateData = $PrivateData

        }

        

        write-verbose "Exporting config to: $configPath"
        if($PSCmdlet.ShouldProcess($configPath, 'Create new ModuleForge project configuration'))
        {
            try{
                Save-MFProjectConfig -Path $configPath -Config $config -ErrorAction Stop
            }catch{
                throw 'Error exporting config'
            }

            #Welcome banner - intentional decorative console output for a freshly scaffolded project
            $mfVersion = if($moduleForgeReference){ $moduleForgeReference.Version.ToString() }else{ 'unknown' }
            $docsUri = 'https://adrian-andersson.github.io/ModuleForge/'
            Write-Host ''
            Write-Host '  ModuleForge' -ForegroundColor Cyan -NoNewline
            Write-Host " v$mfVersion" -ForegroundColor DarkCyan
            Write-Host "  Project '$ModuleName' scaffolded." -ForegroundColor Green
            Write-Host "  Docs: $docsUri" -ForegroundColor Gray
            Write-Host "  The first release will be $($start.Version)-prev001. To start elsewhere, run Update-MFProject -StartVersion before it." -ForegroundColor Gray
            if($releaseBranches){ Write-Host "  Releases come from $($releaseBranches -join ', ') only. Update-MFProject -LimitReleasesToBranches changes that." -ForegroundColor Gray }
            Write-Host '  Start a function, with its test, with New-MFFunction -Name Get-Thing.' -ForegroundColor Gray
            Write-Host '  Run the Get-MFGitPrefixHelp function for git commit message guidance.' -ForegroundColor Gray
            Write-Host '  Keep your workflows current with Get-MFProjectTemplate and Update-MFProjectTemplate.' -ForegroundColor Gray
            Write-Host '  Get-MFProject shows where the project stands. Add-MFConventions adds rules for AI assistants.' -ForegroundColor Gray
            Write-Host '  Happy forging PowerShell.' -ForegroundColor Yellow
            Write-Host ''

            #The scaffold commands need the config file, so they run after it is written
            foreach($platform in @($Scaffold | Select-Object -Unique))
            {
                switch($platform)
                {
                    'GitHub' { Add-MFGithubScaffold -ModulePath $ModulePath }
                    'AzureDevOps' { Add-MFAzureDevOpsScaffold -ModulePath $ModulePath }
                }
            }

            #After the scaffold, so the Project Rules workflow it enables is there
            if($ProjectRules)
            {
                Add-MFProjectRules -ModulePath $ModulePath
            }

            #Last, so its Project facts include the scaffold and the Project Rules
            if($AddConventions)
            {
                $null = Add-MFConventions -ModulePath $ModulePath
            }
        }
    }
}