<#
    .SYNOPSIS
        Install the modules a ModuleForge project needs to test and build, from its BuildDependencies.psd1.

    .DESCRIPTION
        Reads BuildDependencies.psd1 from the project root, in the format Install-PSResource -RequiredResourceFile
        reads, and installs the modules it lists. Prints the version of each module installed.

        Sources:
          - RequiredResourceFile  the versions and repositories pinned in the file. The default
          - PSGallery             the latest stable version of each module in the file, from PSGallery
          - PSGalleryPrerelease   the latest version of each, prereleases included, from PSGallery

        Pass -Name to install only some of the file's modules.

        Pass -ForTests in a Pester workflow. It installs what the testDependencies setting in
        moduleForgeConfig.xml asks for:
          - None                     nothing, so tests use the modules the runner already has
          - PesterAndScriptAnalyzer  Pester and PSScriptAnalyzer. The default, and used when the setting is missing
          - All                      Pester and PSScriptAnalyzer, plus everything else in the file except
                                     ModuleForge, which tests never need as they load from source. Mock anything
                                     else your code depends on where you can

        Pass -ForBuildTest before Invoke-MFBuildTest.ps1, in a job that saves nothing with -SavePath. It installs
        what All installs, whatever the setting, as the build test imports the built module, which needs every
        module it depends on. Build and Release uses -Bootstrap and -SavePath instead.

        Pester and PSScriptAnalyzer are always installed for -ForTests unless the setting is None. If the file
        does not pin them, the latest comes from PSGallery with a warning.

        Pass -SavePath with -ForTests, as the Pester workflow does, to install only the build tools. What All adds is
        then saved into that folder, and where each module came from is checked, as -SavePath does on its own, below.
        With the other settings nothing is saved, and the folder isn't made.

        Pass -Bootstrap as the first step of a job. It installs the build tools the file lists, at their pins,
        with ModuleForge, Pester and PSScriptAnalyzer whether it lists them or not: ModuleForge, Pester,
        PSScriptAnalyzer, Microsoft.PowerShell.PlatyPS and Microsoft.PowerShell.SecretManagement. With -Name,
        only those of them. With -Exclude, all but those, such as -Exclude ModuleForge in a job that only tests the
        built package, or that already has its ModuleForge. On a runner it then applies the project's repository
        policy, below.

        Pass -SavePath, after -Bootstrap, to save what the module depends on, as Build and Release does before it
        builds. Every module the file lists that isn't a build tool is saved into that folder, with
        Save-PSResource, at the version it pins and from the repository it names, so nothing already installed
        can stand in for it. Then:
          - where each module came from is checked, by Get-MFDependencyRecord.ps1, beside this script. A listed
            module that came from another repository than its entry names, a dependency that came from another
            repository than the module that needs it, or a module nothing lists or needs, stops the run, naming it
          - the build setup file is written, mfBuildSetup.json in the folder unless -SetupFile says otherwise: each
            saved module's version, repository and hashes, and what it depends on, in Dependencies for what the
            module needs when it runs, from requiredModules and ExternalModuleDependencies in
            moduleForgeConfig.xml, and in BuildToolDependencies for the build tools and anything else the file
            lists. With the repository policy, and the PowerShell and OS used
        Put the folder first on PSModulePath afterwards, so later steps import what was saved.

        The repository policy comes from BuildRepositories.psd1, read by Get-MFBuildRepository.ps1, beside this
        script. A project without that file has the Default policy, and installs as it always has. Anything in
        the two files that breaks the policy's rules stops the install, naming it.
          - Default  everything may come from PSGallery
          - Strict   only the build tools may come from PSGallery. Nothing else falls back to it, and after
                     -Bootstrap on a runner PSGallery is unregistered, so nothing later in the job can.
                     SemiStrict is an old name for it

        On a runner, GitHub Actions or Azure Pipelines, the feeds BuildRepositories.psd1 declares are registered
        when they are missing, and MAR is when the policy isn't Default or the file names it. Anywhere else,
        nothing is registered or unregistered. A feed already registered under the same name at another address
        stops the install. So does a repository called PSGallery or MAR that isn't the real one, under Strict.
        Under Default that is a warning.

        A feed with a Token in BuildRepositories.psd1 is signed in to with the token in the environment variable of
        that name, MF_FEED_TOKEN_1 to MF_FEED_TOKEN_5, which the workflows fill from the secret of the same name. The
        token goes only to that feed's address, and only when something being installed comes from it. On a runner, an
        empty one stops the install before any feed is contacted, naming the feed and the secret. Anywhere else, the
        feed is used as this machine has it registered, such as with a secret vault.

        If the file is missing, or does not list a module named in -Name, that module is installed from
        PSGallery with a warning, so a project without the file still builds.

        Microsoft.PowerShell.PSResourceGet does all the installing, so it can't come from the file. PowerShell
        7.4 and newer include it. If it is missing or older than 1.0.0, it is installed with Install-Module.

        A brief outage of the feed, such as a 502 Bad Gateway from PSGallery, a timeout or a lost connection, is
        tried twice more, 10 then 20 seconds apart, with a warning, before the install fails. Any other error fails
        at once.

        Does not import or depend on ModuleForge. Safe to run in a clean CI environment.

    .EXAMPLE
        .\scripts\Install-MFBuildDependencies.ps1

        Install every module in BuildDependencies.psd1, at the versions it pins.

    .EXAMPLE
        .\scripts\Install-MFBuildDependencies.ps1 -Name Pester

        Install only Pester, at the version the file pins.

    .EXAMPLE
        .\scripts\Install-MFBuildDependencies.ps1 -ForTests

        Install what the project's testDependencies setting asks for, before a Pester run.

    .EXAMPLE
        .\scripts\Install-MFBuildDependencies.ps1 -ForTests -SavePath $env:RUNNER_TEMP/mfModules

        The same, with everything but the build tools saved into the run's folder and checked, as the Pester workflow
        does. Put the folder first on PSModulePath before the tests.

    .EXAMPLE
        .\scripts\Install-MFBuildDependencies.ps1 -ForBuildTest

        Install Pester, PSScriptAnalyzer and everything else in BuildDependencies.psd1 except ModuleForge, before
        the build test.

    .EXAMPLE
        .\scripts\Install-MFBuildDependencies.ps1 -Bootstrap

        Install the build tools BuildDependencies.psd1 lists, then, on a runner, apply the repository policy.

    .EXAMPLE
        .\scripts\Install-MFBuildDependencies.ps1 -Bootstrap -Exclude ModuleForge

        The same without ModuleForge, for a job that tests the built package and builds nothing.

    .EXAMPLE
        .\scripts\Install-MFBuildDependencies.ps1 -SavePath $env:RUNNER_TEMP/mfModules

        Save what the module depends on into the run's folder, check where each came from, and write
        mfBuildSetup.json there.

    .EXAMPLE
        .\scripts\Install-MFBuildDependencies.ps1 -Source PSGalleryPrerelease -Name ModuleForge

        Install the newest ModuleForge from PSGallery, prereleases included, ignoring the version pinned in the file.

    .OUTPUTS
        [PSCustomObject] - Name and Version of each module installed

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
PARAM(
    #Where to install from. RequiredResourceFile uses the versions pinned in the file
    [Parameter()]
    [ValidateSet('RequiredResourceFile','PSGallery','PSGalleryPrerelease')]
    [string]$Source = 'RequiredResourceFile',
    #Only install these modules. Installs everything in the file by default
    [Parameter()]
    [string[]]$Name,
    #Install what the testDependencies setting in moduleForgeConfig.xml asks for, before a Pester run
    [Parameter()]
    [switch]$ForTests,
    #Install everything the build test needs, before Invoke-MFBuildTest.ps1: what testDependencies All installs, whatever the setting
    [Parameter()]
    [switch]$ForBuildTest,
    #Install the build tools, as the first step of a job, then apply the repository policy when on a runner
    [Parameter()]
    [switch]$Bootstrap,
    #With -Bootstrap, the build tools to leave out, such as ModuleForge in a job that doesn't build
    [Parameter()]
    [string[]]$Exclude,
    #Save what the module depends on into this folder, not install it, then check where each came from and write the build setup file
    [Parameter()]
    [string]$SavePath,
    #Where to write the build setup file, with -SavePath. mfBuildSetup.json in that folder by default
    [Parameter()]
    [string]$SetupFile,
    #Root path of the project. Walks up from this script's directory to moduleForgeConfig.xml by default
    [Parameter()]
    [string]$ProjectPath,
    #Name of the dependency file in the project root
    [Parameter(DontShow)]
    [string]$DependencyFile = 'BuildDependencies.psd1',
    #Whether this is a CI runner, whose repositories the policy may change. GitHub Actions and Azure Pipelines by default
    [Parameter(DontShow)]
    [bool]$OnRunner = ($env:GITHUB_ACTIONS -eq 'true' -or $env:TF_BUILD -eq 'True')
)

#Modules every ModuleForge project needs, used when the file is missing
$essentialModules = 'ModuleForge','Pester','PSScriptAnalyzer'
#The modules that build and test a project, not ones it depends on. The repository policy treats them apart
$buildTools = 'ModuleForge','Pester','PSScriptAnalyzer','Microsoft.PowerShell.PlatyPS','Microsoft.PowerShell.SecretManagement','Microsoft.PowerShell.PSResourceGet'
$psGalleryUri = 'https://www.powershellgallery.com/api/v2'
$psGalleryHosts = 'www.powershellgallery.com','powershellgallery.com'
$marUri = 'https://mcr.microsoft.com'

function ConvertTo-MFFeedUri
{
    #Lowercase scheme and host, and no trailing slash, so the same feed always reads the same
    PARAM([object]$Uri)
    $parsed = $null
    if([uri]::TryCreate("$Uri", [System.UriKind]::Absolute, [ref]$parsed)){ $parsed.GetLeftPart([System.UriPartial]::Path).TrimEnd('/') }else{ "$Uri" }
}

function Invoke-MFInstallWithRetry
{
    #A feed such as PSGallery can have a brief outage, such as a 502 Bad Gateway, so an install is tried twice more,
    #10 then 20 seconds apart, before failing. Only for an error that looks temporary: a 5xx response, a timeout, or a
    #lost connection. Anything else, such as a pin no version matches, fails at once
    #-Repository says which feed it comes from, so an error from a sign-in can name the secret to look at
    PARAM([scriptblock]$Install, [string]$What, [string]$Repository)
    $delays = 10, 20
    for($attempt = 1; ; $attempt++)
    {
        try{
            return (& $Install)
        }catch{
            $message = "$($_.Exception.Message)"
            $temporary = $message -match 'status code\D*5\d\d\b|\b(Bad Gateway|Service Unavailable|Gateway Time-?out|Internal Server Error)\b|timed out|\btimeout\b|connection (was )?(reset|closed|refused|aborted)|No such host|temporarily'
            if(!$temporary -or $attempt -gt $delays.Count)
            {
                $hint = if($Repository){ Get-MFFeedHint -Repository $Repository -Message $message }
                if($hint){ throw "Installing $What failed. $hint The feed's own error: $message" }
                throw
            }
            $wait = $delays[$attempt - 1]
            Write-Warning "Installing $What failed, in a way that looks temporary: $(@($message -split '\r?\n')[0]) Trying again in $wait seconds, $attempt of $($delays.Count)"
            Start-Sleep -Seconds $wait
        }
    }
}

function Get-MFFeedHint
{
    #What a failed sign-in to a declared feed most likely means. A feed can answer that a package isn't there when the token
    #just can't read it. Nothing when the error looks like something else
    PARAM([string]$Repository, [string]$Message)
    $feed = $declaredFeeds | Where-Object { $_.Name -eq $Repository } | Select-Object -First 1
    if(!$feed){ return }
    $refused = $Message -match '\b(401|403|Unauthorized|Forbidden)\b'
    if($refused -and $feedCredentials[$feed.Name]){ "The feed $($feed.Name) refused the token in $($feed.Token). It may have expired or been revoked, or it can't read this feed." }
    elseif($refused -and !$feed.Token){ "The feed $($feed.Name) needs a sign-in. Give it a Token in BuildRepositories.psd1, such as MF_FEED_TOKEN_1, and put a read-only token in the secret of that name." }
    elseif($refused){ "The feed $($feed.Name) needs a sign-in, and $($feed.Token) isn't set here. Set that environment variable, or register the feed on this machine with a secret vault." }
    elseif($feedCredentials[$feed.Name] -and $Message -match 'not (be )?found|no match|could not be'){ "If it is in the feed $($feed.Name), the token in $($feed.Token) may not be able to read it." }
}

function Repair-MFFolderCase
{
    #GitHub Packages lowercases the package id, so a module from it lands in a lowercase folder, and Import-Module doesn't
    #find it by its own name on Linux. Its manifest's file name keeps the case. Resolve-MFModuleCase does the same job, but
    #most of the workflows that run this script never install ModuleForge
    PARAM([string]$Path, [string[]]$Name)
    foreach($folder in Get-ChildItem -LiteralPath $Path -Directory | Where-Object { !$Name -or $_.Name -in $Name })
    {
        $manifest = Get-ChildItem -LiteralPath $folder.FullName -Directory | Get-ChildItem -File -Filter '*.psd1' | Where-Object { $_.BaseName -ieq $folder.Name } | Select-Object -First 1
        if($manifest -and $manifest.BaseName -cne $folder.Name)
        {
            Write-Verbose "Renaming the folder $($folder.Name) to $($manifest.BaseName)"
            #Something else, such as a virus scanner, can hold a folder for a moment, so wait and try again, as
            #Resolve-MFModuleCase does. Only a warning if it never works, as the name matters only where case does
            foreach($wait in 0, 1, 2, 4)
            {
                if($wait){ Start-Sleep -Seconds $wait }
                try{
                    Rename-Item -LiteralPath $folder.FullName -NewName $manifest.BaseName -ErrorAction Stop
                    $renameError = $null
                    break
                }catch{
                    $renameError = $_.Exception.Message
                }
            }
            if($renameError){ Write-Warning "Could not rename the folder $($folder.FullName) to $($manifest.BaseName), so it may not import on Linux: $renameError" }
        }
    }
}

function Get-MFEntrySplat
{
    #An entry of the dependency file as Install-PSResource and Save-PSResource take it, with its feed's token when it has one
    PARAM([string]$ModuleName, [object]$Entry)
    #A bare version is read as one, as Install-PSResource reads it
    if($Entry -isnot [System.Collections.IDictionary]){ $Entry = @{ version = $Entry } }
    $splat = @{ Name = $ModuleName; TrustRepository = $true; AcceptLicense = $true; Quiet = $true; ErrorAction = 'Stop' }
    if($Entry.version){ $splat.Version = "$($Entry.version)" }
    if($Entry.repository)
    {
        $splat.Repository = "$($Entry.repository)"
        if($feedCredentials[$splat.Repository]){ $splat.Credential = $feedCredentials[$splat.Repository] }
    }
    if("$($Entry.prerelease)" -eq 'true'){ $splat.Prerelease = $true }
    if("$($Entry.skipDependencyCheck)" -eq 'true'){ $splat.SkipDependencyCheck = $true }
    $splat
}

if(!$ProjectPath)
{
    # Walk up from this script's directory to find moduleForgeConfig.xml
    $searchPath = $PSScriptRoot
    while($searchPath)
    {
        if(Get-ChildItem -LiteralPath $searchPath -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq 'moduleForgeConfig.xml' })
        {
            $ProjectPath = $searchPath
            break
        }
        $parent = Split-Path $searchPath -Parent
        if($parent -eq $searchPath){ break }
        $searchPath = $parent
    }
    if(!$ProjectPath)
    {
        throw "Unable to locate 'moduleForgeConfig.xml' in '$PSScriptRoot' or any parent directory. Is this a ModuleForge project?"
    }
}
Write-Verbose "Project root: $ProjectPath"

function Get-MFModuleReport
{
    #One line per module: the version to import, and where it came from, for the log and PR comments
    PARAM([string]$ModuleName,[string]$From,[string]$Pin,[object]$Version,[string]$Prerelease)
    $description = switch($From)
    {
        'Pinned' { "pinned $Pin in $DependencyFile" }
        'NotPinned' { "latest from PSGallery, not pinned in $DependencyFile" }
        'NoFile' { "latest from PSGallery, no $DependencyFile" }
        'PSGallery' { 'latest from PSGallery' }
        'PSGalleryPrerelease' { 'latest from PSGallery, prereleases included' }
        'Runner' { "the runner's own copy, as testDependencies is None" }
    }
    [PSCustomObject]@{
        Name = $ModuleName
        #Import-Module -RequiredVersion takes the version without any prerelease label
        ModuleVersion = if($Version){ "$Version" }else{ $null }
        Version = if($Version){ "$Version$(if($Prerelease){"-$Prerelease"})" }else{ 'not found' }
        Source = $From
        Description = $description
    }
}

$testsAll = $false
#With -ForTests and -SavePath, what's saved once the build tools are installed
$saveAfter = $null
if($Exclude -and (!$Bootstrap -or $Name))
{
    throw '-Exclude can only be used with -Bootstrap, and not with -Name. It leaves build tools out of the ones the bootstrap installs'
}
if($Bootstrap)
{
    if($ForTests -or $ForBuildTest)
    {
        throw '-Bootstrap can not be used with -ForTests or -ForBuildTest. It installs the build tools, as the first step of a job'
    }
    $notTools = @(@($Name) + @($Exclude) | Where-Object { $_ -and $_ -notin $buildTools })
    if($notTools)
    {
        throw "-Bootstrap installs build tools only, and $($notTools -join ', ') $(if($notTools.Count -eq 1){ "isn't one" }else{ "aren't" }). The build tools are $($buildTools -join ', ')"
    }
}
if($SavePath -and ($Bootstrap -or $ForBuildTest))
{
    throw '-SavePath can not be used with -Bootstrap or -ForBuildTest. It saves what the module depends on, after the bootstrap'
}
if($ForBuildTest)
{
    if($Name -or $ForTests)
    {
        throw '-ForBuildTest can not be used with -Name or -ForTests. It installs everything in the file except ModuleForge'
    }
    $testsAll = $true
}
if($ForTests)
{
    if($Name)
    {
        throw '-ForTests and -Name can not be used together. -ForTests takes its list from moduleForgeConfig.xml'
    }
    $testDependencies = $null
    $configFile = Get-ChildItem -LiteralPath $ProjectPath -File | Where-Object { $_.Name -ieq 'moduleForgeConfig.xml' } | Select-Object -First 1
    if($configFile)
    {
        try{
            $testDependencies = (Import-Clixml -LiteralPath $configFile.FullName -ErrorAction Stop).testDependencies
        }catch{
            Write-Warning "Unable to read moduleForgeConfig.xml, so using the default testDependencies"
        }
    }
    if(!$testDependencies)
    {
        $testDependencies = 'PesterAndScriptAnalyzer'
    }
    Write-Verbose "testDependencies: $testDependencies"
    switch($testDependencies)
    {
        'None' {
            Write-Information 'testDependencies is None, so nothing is installed. Tests use the modules the runner already has' -InformationAction Continue
            #Still report what the runner has, so the workflow imports a known version and the comment can say so
            foreach($toolName in 'Pester','PSScriptAnalyzer')
            {
                $found = Get-Module -ListAvailable -Name $toolName | Sort-Object -Property Version -Descending | Select-Object -First 1
                Get-MFModuleReport -ModuleName $toolName -From 'Runner' -Version $found.Version -Prerelease $found.PrivateData.PSData.Prerelease
            }
            return
        }
        'PesterAndScriptAnalyzer' { $Name = 'Pester','PSScriptAnalyzer' }
        'All' {
            $testsAll = $true
            #What All adds to the build tools is saved after them, at the end of this script. Until then, this is an ordinary install
            if($SavePath)
            {
                $saveAfter = @{ SavePath = $SavePath; Source = $Source; ProjectPath = $ProjectPath; DependencyFile = $DependencyFile; OnRunner = $OnRunner }
                if($SetupFile){ $saveAfter.SetupFile = $SetupFile }
            }
        }
        default { throw "Unknown testDependencies value '$testDependencies' in moduleForgeConfig.xml. Use None, PesterAndScriptAnalyzer or All" }
    }
    $SavePath = $null
}

#The repository policy and feeds, and anything in the two files that breaks the policy's rules, before anything installs
$policyScript = Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFBuildRepository.ps1'
$plan = $null
if(Test-Path -LiteralPath $policyScript -PathType Leaf)
{
    $plan = & $policyScript -ProjectPath $ProjectPath -DependencyFile $DependencyFile -FailOnProblem
    foreach($warning in $plan.Warnings){ Write-Warning $warning }
}elseif(Get-ChildItem -LiteralPath $ProjectPath -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq 'BuildRepositories.psd1' }){
    #Never install as if there were no policy when the project has set one
    throw "The project has a BuildRepositories.psd1, but no scripts/Get-MFBuildRepository.ps1 to read it with. Update-MFProjectTemplate adds it"
}
$policy = if($plan){ $plan.Policy }else{ 'Default' }
Write-Verbose "Repository policy: $policy"

#PSResourceGet installs everything else, so it is bootstrapped with the older PowerShellGet
$resourceGet = Get-Module -ListAvailable -Name Microsoft.PowerShell.PSResourceGet | Sort-Object -Property Version -Descending | Select-Object -First 1
if(!$resourceGet -or $resourceGet.Version -lt [version]'1.0.0')
{
    Write-Warning 'Microsoft.PowerShell.PSResourceGet 1.0.0 or newer not found. Installing it from PSGallery'
    Install-Module -Name Microsoft.PowerShell.PSResourceGet -Repository PSGallery -Force -SkipPublisherCheck -Scope CurrentUser
}
Import-Module Microsoft.PowerShell.PSResourceGet

$dependencyPath = Get-ChildItem -LiteralPath $ProjectPath -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq $DependencyFile } | Select-Object -First 1
$dependencies = @{}
if($dependencyPath)
{
    #A data file, so loading it can't run code
    $dependencies = Import-PowerShellDataFile -LiteralPath $dependencyPath.FullName
}else{
    Write-Warning "No $DependencyFile found in $ProjectPath. Installing from PSGallery without version pinning"
}

$wanted = if($Name){ $Name }
    #The build tools the file lists, and the three every project needs. PSResourceGet is doing the installing, so it isn't one to install
    elseif($Bootstrap){ @($essentialModules + @($dependencies.Keys | Where-Object { $_ -in $buildTools }) | Where-Object { $_ -ne 'Microsoft.PowerShell.PSResourceGet' -and $_ -notin $Exclude } | Sort-Object -Unique) }
    #What the module depends on, and anything else the file lists that isn't a build tool. Nothing, when it lists none
    elseif($SavePath){ @($dependencies.Keys | Where-Object { $_ -notin $buildTools }) }
    elseif($dependencies.Count){ @($dependencies.Keys) }
    else{ $essentialModules }
if($testsAll)
{
    #Tests can't run without Pester, so never leave it to the file to remember it. Tests load from source,
    #so they never need the ModuleForge that builds the module
    $wanted = @(@('Pester','PSScriptAnalyzer') + $wanted | Sort-Object -Unique | Where-Object { $_ -ne 'ModuleForge' })
    if($saveAfter){ $wanted = @($wanted | Where-Object { $_ -in $buildTools -and $_ -ne 'Microsoft.PowerShell.PSResourceGet' }) }
}

#Match the file's module names case-insensitively, as PowerShell does
$fileNames = @{}
$dependencies.Keys.ForEach{ $fileNames[$_.ToLower()] = $_ }

$fromFile = @{}
$fromGallery = [System.Collections.Generic.List[string]]::new()
#Why each module comes from where it does, in the order asked for
$moduleSources = [ordered]@{}
#Each pinned module's version range, kept when an entry leaves $fromFile as it is already installed
$pins = @{}
foreach($moduleName in $wanted)
{
    $fileName = $fileNames[$moduleName.ToLower()]
    if($Source -eq 'RequiredResourceFile' -and $fileName)
    {
        $fromFile[$fileName] = $dependencies[$fileName]
        $moduleSources[$fileName] = 'Pinned'
        $pins[$fileName] = $dependencies[$fileName].version
    }
    else
    {
        $galleryName = if($fileName){ $fileName }else{ $moduleName }
        #Only what the policy lets come from PSGallery may fall back to it
        if($policy -ne 'Default' -and $moduleName -notin $buildTools)
        {
            if($Source -ne 'RequiredResourceFile')
            {
                throw "-Source $Source takes $moduleName from PSGallery, which the $policy policy doesn't allow for anything but a build tool"
            }
            throw "$moduleName is not pinned in $DependencyFile, and under the $policy policy it can't come from PSGallery. Add it there, with the repository it comes from"
        }
        if($Source -eq 'RequiredResourceFile')
        {
            Write-Warning "$moduleName is not pinned in $DependencyFile. Installing the latest from PSGallery"
        }
        $fromGallery.Add($galleryName)
        $moduleSources[$galleryName] = if($Source -ne 'RequiredResourceFile'){ $Source }elseif($dependencyPath){ 'NotPinned' }else{ 'NoFile' }
    }
}

#The repositories this install will use, by the names the file gives them
$usedRepositories = @(
    foreach($entry in $fromFile.Values){ if($entry -is [System.Collections.IDictionary] -and $entry.repository){ "$($entry.repository)" } }
    if($fromGallery.Count){ 'PSGallery' }
) | Sort-Object -Unique
$registered = @(Get-PSResourceRepository -ErrorAction SilentlyContinue)

#A repository counts as PSGallery or MAR by where it is, never by its name: another feed registered under the name
#would serve its own copy of any module asked for from the real one
foreach($known in @{ Name = 'PSGallery'; Uri = $psGalleryUri }, @{ Name = 'MAR'; Uri = $marUri })
{
    $found = $registered | Where-Object { $_.Name -eq $known.Name } | Select-Object -First 1
    if($found -and $known.Name -in $usedRepositories -and (ConvertTo-MFFeedUri -Uri $found.Uri) -ne $known.Uri)
    {
        $message = "The repository registered as $($known.Name) is at $(ConvertTo-MFFeedUri -Uri $found.Uri), not $($known.Uri). A feed of your own needs a name of its own, declared in BuildRepositories.psd1"
        if($policy -eq 'Default'){ Write-Warning $message }else{ throw $message }
    }
}

$declaredFeeds = @($plan.Feeds | Where-Object { $_.Kind -eq 'Declared' })

#The tokens of the feeds this install uses, and no others. Checked before any feed is registered or contacted, as neither
#GitHub nor Azure DevOps reports a secret that doesn't exist, and PSResourceGet says the same for an empty token as a wrong one
$feedCredentials = @{}
$noToken = [System.Collections.Generic.List[object]]::new()
foreach($feed in $declaredFeeds | Where-Object { $_.Token -and $_.Name -in $usedRepositories })
{
    $token = "$([Environment]::GetEnvironmentVariable($feed.Token))".Trim()
    #GitHub gives an empty value for a secret that isn't there, and Azure DevOps leaves $(NAME) as it is
    if(!$token -or $token -match '^\$\(.*\)$')
    {
        $noToken.Add($feed)
        continue
    }
    #A credential needs a user name, but PSResourceGet sends only the token
    $feedCredentials[$feed.Name] = [pscredential]::new('token', [System.Net.NetworkCredential]::new('', $token).SecurePassword)
}
if($noToken.Count -and $OnRunner)
{
    $where = if($env:TF_BUILD -eq 'True'){ "Add each one as a secret variable of the pipeline, or in a variable group it uses, and pass it in the step's env" }
        else{ "Add each one under the repository's Settings, Secrets and variables, Actions, and pass it in the step's env, as ModuleForge's workflows do" }
    throw "$(@($noToken | ForEach-Object { "The feed $($_.Name) needs the secret $($_.Token), which is empty or missing" }) -join '. '). $where. A pull request from a fork, or from Dependabot, gets none of the repository's secrets"
}
foreach($feed in $noToken){ Write-Verbose "$($feed.Token) isn't set, so the feed $($feed.Name) is used as it is registered here" }

foreach($feed in $declaredFeeds)
{
    $found = $registered | Where-Object { $_.Name -eq $feed.Name } | Select-Object -First 1
    if($found)
    {
        #Never overwritten, as the registration belongs to the runner's account, and something else may rely on it
        if((ConvertTo-MFFeedUri -Uri $found.Uri) -ne $feed.Uri)
        {
            throw "The feed $($feed.Name) is already registered, at $(ConvertTo-MFFeedUri -Uri $found.Uri), not the $($feed.Uri) BuildRepositories.psd1 declares. Unregister it, or give the feed another name"
        }
    }elseif($OnRunner){
        $registerSplat = @{ Name = $feed.Name; Uri = $feed.Uri; Priority = $feed.Priority; ErrorAction = 'Stop' }
        if($feed.Type -eq 'ContainerRegistry'){ $registerSplat.ApiVersion = 'ContainerRegistry' }
        Write-Verbose "Registering the feed $($feed.Name)"
        Register-PSResourceRepository @registerSplat
    }
}
#Microsoft's own modules. PSResourceGet 1.3 registers it, and a repository store an older one made hasn't got it
if($OnRunner -and !($registered | Where-Object { $_.Name -eq 'MAR' }) -and ($policy -ne 'Default' -or 'MAR' -in $usedRepositories))
{
    Write-Verbose 'Registering MAR'
    Register-PSResourceRepository -Name 'MAR' -Uri $marUri -ApiVersion 'ContainerRegistry' -Trusted -Priority 40 -ErrorAction Stop
}

function Remove-MFGalleryRepository
{
    #Every repository at PSGallery's address, whatever its name, for the rest of the job. On a self-hosted runner
    #that is a lasting change to the runner's account, which a strict environment intends
    foreach($repository in @(Get-PSResourceRepository -ErrorAction SilentlyContinue | Where-Object { ([uri]"$($_.Uri)").Host -in $psGalleryHosts }))
    {
        Write-Information "Unregistering $($repository.Name), as the repository policy is $policy" -InformationAction Continue
        Unregister-PSResourceRepository -Name $repository.Name -ErrorAction Stop
    }
}
$galleryRegistered = [bool]($registered | Where-Object { ([uri]"$($_.Uri)").Host -in $psGalleryHosts })

#Under Strict, PSGallery is gone once the bootstrap has run, so a build tool pinned to it must already be
#installed, and is used as it is
if($policy -ne 'Default' -and !$galleryRegistered)
{
    foreach($moduleName in @($fromFile.Keys))
    {
        if("$($fromFile[$moduleName].repository)" -ne 'PSGallery'){ continue }
        $present = Get-InstalledPSResource -Name $moduleName -Version $fromFile[$moduleName].version -ErrorAction SilentlyContinue
        if(!$present)
        {
            throw "$moduleName comes from PSGallery, which isn't registered, as the repository policy is $policy, and no installed copy matches $($fromFile[$moduleName].version). Run this script with -Bootstrap first, as the first step of the job"
        }
        Write-Verbose "$moduleName is already installed, and PSGallery is unregistered, so it is used as it is"
        $fromFile.Remove($moduleName)
    }
}

if($SavePath)
{
    $recordScript = Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFDependencyRecord.ps1'
    if(!(Test-Path -LiteralPath $recordScript -PathType Leaf))
    {
        throw '-SavePath needs scripts/Get-MFDependencyRecord.ps1, to check where each module came from. Update-MFProjectTemplate adds it'
    }
    #A full path, as PSResourceGet and .NET resolve a relative one from different folders
    $SavePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SavePath)
    if(!(Test-Path -LiteralPath $SavePath)){ $null = New-Item -ItemType Directory -Path $SavePath -Force }
    $SetupFile = if($SetupFile){ $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SetupFile) }else{ Join-Path -Path $SavePath -ChildPath 'mfBuildSetup.json' }

    #One save for each entry, in name order, so a run is the same each time. Each names its repository, so nothing falls through to another
    foreach($moduleName in @($fromFile.Keys | Sort-Object))
    {
        $saveSplat = Get-MFEntrySplat -ModuleName $moduleName -Entry $fromFile[$moduleName]
        $saveSplat.Path = $SavePath
        $saveSplat.IncludeXml = $true
        Write-Verbose "Saving $moduleName$(if($saveSplat.Repository){ " from $($saveSplat.Repository)" })"
        Invoke-MFInstallWithRetry -What $moduleName -Repository $saveSplat.Repository -Install { Save-PSResource @saveSplat }
    }
    foreach($moduleName in $fromGallery)
    {
        $saveSplat = @{ Name = $moduleName; Repository = 'PSGallery'; Path = $SavePath; IncludeXml = $true; TrustRepository = $true; AcceptLicense = $true; Quiet = $true; ErrorAction = 'Stop' }
        if($Source -eq 'PSGalleryPrerelease'){ $saveSplat.Prerelease = $true }
        Write-Verbose "Saving $moduleName from PSGallery"
        Invoke-MFInstallWithRetry -What $moduleName -Install { Save-PSResource @saveSplat }
    }

    Repair-MFFolderCase -Path $SavePath

    #Where each listed module should have come from: the repository its entry names, at that repository's address.
    #PSGallery and MAR are at their own addresses under Strict, and wherever this machine has them under Default
    $registered = @(Get-PSResourceRepository -ErrorAction SilentlyContinue)
    $expected = @{}
    foreach($moduleName in @($dependencies.Keys) + @($fromGallery) | Sort-Object -Unique)
    {
        $entry = $dependencies[$moduleName]
        $repository = if($moduleName -in $fromGallery){ 'PSGallery' }elseif($entry -is [System.Collections.IDictionary]){ "$($entry.repository)" }
        $known = if($repository){ @{ PSGallery = $psGalleryUri; MAR = $marUri }[$repository] }
        $declaredFeed = $declaredFeeds | Where-Object { $_.Name -eq $repository } | Select-Object -First 1
        $found = $registered | Where-Object { $_.Name -eq $repository } | Select-Object -First 1
        $uri = if(!$repository){ $null }
            elseif($known -and $policy -ne 'Default'){ $known }
            elseif($declaredFeed){ $declaredFeed.Uri }
            elseif($found){ ConvertTo-MFFeedUri -Uri $found.Uri }
            else{ $known }
        $expected[$moduleName] = @{ Repository = $repository; Uri = $uri }
    }

    #What the module needs when it runs, from the project's settings. The rest of what was saved is there for the build and its tests
    $configFile = Get-ChildItem -LiteralPath $ProjectPath -File | Where-Object { $_.Name -ieq 'moduleForgeConfig.xml' } | Select-Object -First 1
    $config = if($configFile){ try{ Import-Clixml -LiteralPath $configFile.FullName -ErrorAction Stop }catch{ Write-Warning 'Unable to read moduleForgeConfig.xml, so every saved module is recorded as a build tool dependency' } }
    $runtime = @(@($config.requiredModules) + @($config.ExternalModuleDependencies) | ForEach-Object { if($_ -is [System.Collections.IDictionary]){ "$($_.ModuleName)" }else{ "$_" } } | Where-Object { $_ })
    #The build tools are never in the folder, so they are not looked for there
    $direct = @($runtime + @($dependencies.Keys | Where-Object { $_ -notin $buildTools }) | Sort-Object -Unique)

    $record = & $recordScript -Path $SavePath -Direct $direct -Expected $expected
    if($record.Problems)
    {
        throw "$($record.Problems.Count) module$(if($record.Problems.Count -ne 1){ 's' }) in $SavePath didn't come from where the project says, so nothing is built with them:`n - $($record.Problems -join "`n - ")"
    }

    #Everything the runtime modules need, walked to the end. An entry is visited once, so modules that need each other end the walk
    $byKey = @{}
    foreach($entry in $record.Entries){ $byKey["$($entry.Name)@$($entry.Version)"] = $entry }
    $runtimeKeys = [System.Collections.Generic.HashSet[string]]::new()
    $queue = [System.Collections.Generic.Queue[object]]::new()
    foreach($entry in $record.Entries | Where-Object { $_.Name -in $runtime }){ $queue.Enqueue($entry) }
    while($queue.Count)
    {
        $entry = $queue.Dequeue()
        if(!$runtimeKeys.Add("$($entry.Name)@$($entry.Version)")){ continue }
        foreach($key in $entry.DependsOn){ if($byKey[$key]){ $queue.Enqueue($byKey[$key]) } }
    }

    #The build tools as they are installed: the ones every project uses, and any other the file lists. ModuleForge
    #is left out, as the manifest already records the one that built the module
    $toolBases = @(
        foreach($tool in $buildTools | Where-Object { $_ -ne 'ModuleForge' })
        {
            if($tool -eq 'Microsoft.PowerShell.PSResourceGet')
            {
                (Get-Module -Name $tool | Select-Object -First 1).ModuleBase
                continue
            }
            $fileName = $fileNames[$tool.ToLower()]
            if($tool -notin $essentialModules -and !$fileName){ continue }
            $installedSplat = @{ Name = $tool; ErrorAction = 'SilentlyContinue' }
            if($fileName -and $dependencies[$fileName].version){ $installedSplat.Version = $dependencies[$fileName].version }
            $installed = Get-InstalledPSResource @installedSplat | Sort-Object -Property Version -Descending | Select-Object -First 1
            $base = if($installed){ Join-Path -Path $installed.InstalledLocation -ChildPath $tool -AdditionalChildPath "$($installed.Version)" }
            if($base -and (Test-Path -LiteralPath $base))
            {
                $base
            }else{
                #Not installed by PSResourceGet, such as a copy that came with the runner
                (Get-Module -ListAvailable -Name $tool | Sort-Object -Property Version -Descending | Select-Object -First 1).ModuleBase
            }
        }
    ) | Where-Object { $_ }
    $toolEntries = @(if($toolBases){ (& $recordScript -ModuleBase $toolBases).Entries })
    foreach($entry in $toolEntries){ $entry.Direct = [bool]$fileNames[$entry.Name.ToLower()] }

    $setup = [ordered]@{
        SchemaVersion = 1
        Policy = $policy
        Dependencies = @($record.Entries | Where-Object { $runtimeKeys.Contains("$($_.Name)@$($_.Version)") })
        BuildToolDependencies = @($toolEntries) + @($record.Entries | Where-Object { !$runtimeKeys.Contains("$($_.Name)@$($_.Version)") })
        Environment = [ordered]@{
            PSVersion = "$($PSVersionTable.PSVersion)"
            PSEdition = "$($PSVersionTable.PSEdition)"
            OS = "$($PSVersionTable.OS)"
            Platform = "$($PSVersionTable.Platform)"
            Architecture = "$([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture)"
            #The hosted runner's image, where the runner says
            RunnerImage = "$env:ImageOS $env:ImageVersion".Trim()
        }
    }
    $setup | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $SetupFile -Encoding utf8
    Write-Verbose "Wrote $SetupFile"

    foreach($moduleName in $moduleSources.Keys)
    {
        #The newest saved version of each module asked for
        $saved = $record.Entries | Where-Object { $_.Installed -and $_.Name -eq $moduleName } | Sort-Object -Property { [version](($_.Version -split '-')[0]) } -Descending | Select-Object -First 1
        $label = @(if($saved){ $saved.Version -split '-', 2 })
        Get-MFModuleReport -ModuleName $moduleName -From $moduleSources[$moduleName] -Pin $pins[$moduleName] -Version $label[0] -Prerelease $label[1]
    }
    return
}

#What comes from a feed with a token is installed one module at a time, each with its own feed's token, so none is sent to another feed
$signedIn = @($fromFile.Keys | Where-Object { $fromFile[$_] -is [System.Collections.IDictionary] -and $fromFile[$_].repository -and $feedCredentials["$($fromFile[$_].repository)"] } | Sort-Object)
$together = @{}
foreach($moduleName in $fromFile.Keys | Where-Object { $_ -notin $signedIn }){ $together[$moduleName] = $fromFile[$moduleName] }
if($fromFile.Count)
{
    Write-Verbose "Installing from $($DependencyFile): $($fromFile.Keys -join ', ')"
    $installing = @($together.Keys)
    try{
        if($together.Count)
        {
            Invoke-MFInstallWithRetry -What ($together.Keys -join ', ') -Install { Install-PSResource -RequiredResource $together -TrustRepository -AcceptLicense -Quiet -ErrorAction Stop }
        }
        foreach($moduleName in $signedIn)
        {
            $installing = @($moduleName)
            $entrySplat = Get-MFEntrySplat -ModuleName $moduleName -Entry $fromFile[$moduleName]
            #The keys only an install takes, which -RequiredResource reads for itself
            if($fromFile[$moduleName].scope){ $entrySplat.Scope = "$($fromFile[$moduleName].scope)" }
            foreach($key in 'Reinstall', 'NoClobber'){ if("$($fromFile[$moduleName].$key)" -eq 'true'){ $entrySplat.$key = $true } }
            $installedNow = Invoke-MFInstallWithRetry -What $moduleName -Repository $entrySplat.Repository -Install { Install-PSResource @entrySplat -PassThru }
            foreach($location in @($installedNow | Where-Object { $_.InstalledLocation } | Group-Object -Property InstalledLocation)){ Repair-MFFolderCase -Path $location.Name -Name $location.Group.Name }
        }
    }catch{
        #A range installs only stable versions without prerelease = 'true', so one with no stable version in it fails
        $hint = foreach($moduleName in $installing)
        {
            $entry = $fromFile[$moduleName]
            if("$($entry.prerelease)" -ne 'true' -and "$($entry.version)" -match '-' -and "$($entry.version)" -match '[\[\(,]')
            {
                "$moduleName's range $($entry.version) names a prerelease, but PSResourceGet installs only stable versions from a range unless it has prerelease = 'true'. Add that to $moduleName in $DependencyFile, or pin the prerelease alone, such as '$(([regex]::Match("$($entry.version)", '[^\[\(,\s]+-[^\]\),\s]+')).Value)'"
            }
        }
        if($hint){ throw "$($_.Exception.Message) $($hint -join ' ')" }
        throw
    }
}
foreach($moduleName in $fromGallery)
{
    Write-Verbose "Installing $moduleName from PSGallery"
    $gallerySplat = @{
        Name = $moduleName
        Repository = 'PSGallery'
        TrustRepository = $true
        AcceptLicense = $true
        Quiet = $true
        ErrorAction = 'Stop'
    }
    if($Source -eq 'PSGalleryPrerelease')
    {
        $gallerySplat.Prerelease = $true
    }
    Invoke-MFInstallWithRetry -What $moduleName -Install { Install-PSResource @gallerySplat }
}

if($Bootstrap -and $OnRunner -and $policy -ne 'Default')
{
    #The build tools are in, so nothing else in the job can come from PSGallery
    Remove-MFGalleryRepository
}

#Report the version each module resolved to. For a pinned module that is the newest installed copy the pin
#allows, which may not be the newest installed copy, so workflows import it by exact version
foreach($moduleName in $moduleSources.Keys)
{
    $from = $moduleSources[$moduleName]
    $pin = if($from -eq 'Pinned'){ $pins[$moduleName] }
    $installedSplat = @{ Name = $moduleName; ErrorAction = 'SilentlyContinue' }
    if($pin){ $installedSplat.Version = $pin }
    $installed = Get-InstalledPSResource @installedSplat | Sort-Object -Property Version -Descending | Select-Object -First 1
    Get-MFModuleReport -ModuleName $moduleName -From $from -Pin $pin -Version $installed.Version -Prerelease $installed.Prerelease
}

if($saveAfter)
{
    #What else the tests load, saved and checked by this same script, now the build tools are in
    & $PSCommandPath @saveAfter
}
