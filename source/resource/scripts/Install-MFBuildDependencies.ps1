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

        Pass -ForBuildTest before Invoke-MFBuildTest.ps1, as Build and Release does. It installs what All
        installs, whatever the setting, as the build test imports the built module, which needs every module
        it depends on.

        Pester and PSScriptAnalyzer are always installed for -ForTests unless the setting is None. If the file
        does not pin them, the latest comes from PSGallery with a warning.

        Pass -Bootstrap as the first step of a job. It installs the build tools the file lists, at their pins,
        with ModuleForge, Pester and PSScriptAnalyzer whether it lists them or not: ModuleForge, Pester,
        PSScriptAnalyzer, Microsoft.PowerShell.PlatyPS and Microsoft.PowerShell.SecretManagement. With -Name,
        only those of them. On a runner it then applies the project's repository policy, below.

        The repository policy comes from BuildRepositories.psd1, read by Get-MFBuildRepository.ps1, beside this
        script. A project without that file has the Default policy, and installs as it always has. Anything in
        the two files that breaks the policy's rules stops the install, naming it.
          - Default     everything may come from PSGallery
          - SemiStrict  only the build tools may come from PSGallery. Nothing else falls back to it, and after
                        -Bootstrap on a runner PSGallery is unregistered, so nothing later in the job can
          - Strict      nothing comes from PSGallery, which -Bootstrap unregisters on a runner before it installs
                        anything. A build tool the file doesn't list must already be on the runner

        On a runner, GitHub Actions or Azure Pipelines, the feeds BuildRepositories.psd1 declares are registered
        when they are missing, and MAR is when the policy isn't Default or the file names it. Anywhere else,
        nothing is registered or unregistered. A feed already registered under the same name at another address
        stops the install. So does a repository called PSGallery or MAR that isn't the real one, under SemiStrict
        or Strict. Under Default that is a warning.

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
        .\scripts\Install-MFBuildDependencies.ps1 -ForBuildTest

        Install Pester, PSScriptAnalyzer and everything else in BuildDependencies.psd1 except ModuleForge, before
        the build test.

    .EXAMPLE
        .\scripts\Install-MFBuildDependencies.ps1 -Bootstrap

        Install the build tools BuildDependencies.psd1 lists, then, on a runner, apply the repository policy.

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
    PARAM([scriptblock]$Install, [string]$What)
    $delays = 10, 20
    for($attempt = 1; ; $attempt++)
    {
        try{
            return (& $Install)
        }catch{
            $message = "$($_.Exception.Message)"
            $temporary = $message -match 'status code\D*5\d\d\b|\b(Bad Gateway|Service Unavailable|Gateway Time-?out|Internal Server Error)\b|timed out|\btimeout\b|connection (was )?(reset|closed|refused|aborted)|No such host|temporarily'
            if(!$temporary -or $attempt -gt $delays.Count){ throw }
            $wait = $delays[$attempt - 1]
            Write-Warning "Installing $What failed, in a way that looks temporary: $(@($message -split '\r?\n')[0]) Trying again in $wait seconds, $attempt of $($delays.Count)"
            Start-Sleep -Seconds $wait
        }
    }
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
        'RunnerStrict' { "the runner's own copy, as the repository policy is Strict and $DependencyFile doesn't list it" }
    }
    [PSCustomObject]@{
        Name = $ModuleName
        #Import-Module -RequiredVersion takes the version without any prerelease label
        ModuleVersion = if($Version){ "$Version" }else{ $null }
        Version = if($Version){ "$Version$(if($Prerelease){"-$Prerelease"})" }else{ 'not found' }
        Source = if($From -eq 'RunnerStrict'){ 'Runner' }else{ $From }
        Description = $description
    }
}

$testsAll = $false
if($Bootstrap)
{
    if($ForTests -or $ForBuildTest)
    {
        throw '-Bootstrap can not be used with -ForTests or -ForBuildTest. It installs the build tools, as the first step of a job'
    }
    $notTools = @($Name | Where-Object { $_ -and $_ -notin $buildTools })
    if($notTools)
    {
        throw "-Bootstrap installs build tools only, and $($notTools -join ', ') $(if($notTools.Count -eq 1){ "isn't one" }else{ "aren't" }). The build tools are $($buildTools -join ', ')"
    }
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
        'All' { $testsAll = $true }
        default { throw "Unknown testDependencies value '$testDependencies' in moduleForgeConfig.xml. Use None, PesterAndScriptAnalyzer or All" }
    }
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
    if($policy -eq 'Strict')
    {
        throw 'Microsoft.PowerShell.PSResourceGet 1.0.0 or newer not found, and under the Strict policy it is not installed from PSGallery. PowerShell 7.4 and newer include it'
    }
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
    elseif($Bootstrap){ @($essentialModules + @($dependencies.Keys | Where-Object { $_ -in $buildTools }) | Where-Object { $_ -ne 'Microsoft.PowerShell.PSResourceGet' } | Sort-Object -Unique) }
    elseif($dependencies.Count){ @($dependencies.Keys) }
    else{ $essentialModules }
if($testsAll)
{
    #Tests can't run without Pester, so never leave it to the file to remember it. Tests load from source,
    #so they never need the ModuleForge that builds the module
    $wanted = @(@('Pester','PSScriptAnalyzer') + $wanted | Sort-Object -Unique | Where-Object { $_ -ne 'ModuleForge' })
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
        $isTool = $moduleName -in $buildTools
        if($policy -eq 'Strict' -or ($policy -eq 'SemiStrict' -and !$isTool))
        {
            if($Source -ne 'RequiredResourceFile')
            {
                throw "-Source $Source takes $moduleName from PSGallery, which the $policy policy doesn't allow$(if($policy -eq 'SemiStrict'){ ' for anything but a build tool' })"
            }
            if(!$isTool)
            {
                throw "$moduleName is not pinned in $DependencyFile, and under the $policy policy it can't come from PSGallery. Add it there, with the repository it comes from"
            }
            #Strict, and a build tool the file doesn't list: the maintainer supplies it on the runner
            $moduleSources[$galleryName] = 'RunnerStrict'
            continue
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
if($Bootstrap -and $OnRunner -and $policy -eq 'Strict' -and $galleryRegistered)
{
    Remove-MFGalleryRepository
    $galleryRegistered = $false
}

#Under SemiStrict, PSGallery is gone once the bootstrap has run, so a build tool pinned to it must already be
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

if($fromFile.Count)
{
    Write-Verbose "Installing from $($DependencyFile): $($fromFile.Keys -join ', ')"
    try{
        Invoke-MFInstallWithRetry -What ($fromFile.Keys -join ', ') -Install { Install-PSResource -RequiredResource $fromFile -TrustRepository -AcceptLicense -Quiet -ErrorAction Stop }
    }catch{
        #A range installs only stable versions without prerelease = 'true', so one with no stable version in it fails
        $hint = foreach($moduleName in $fromFile.Keys)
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

#Report the version each module resolved to. For a pinned module that is the newest installed copy the pin
#allows, which may not be the newest installed copy, so workflows import it by exact version
if($Bootstrap -and $OnRunner -and $policy -eq 'SemiStrict')
{
    #The build tools are in, so nothing else in the job can come from PSGallery
    Remove-MFGalleryRepository
}

foreach($moduleName in $moduleSources.Keys)
{
    $from = $moduleSources[$moduleName]
    if($from -eq 'RunnerStrict')
    {
        $found = Get-Module -ListAvailable -Name $moduleName | Sort-Object -Property Version -Descending | Select-Object -First 1
        if(!$found)
        {
            throw "$moduleName isn't on the runner, and $DependencyFile doesn't list it. Under the Strict policy nothing comes from PSGallery: add it to the runner, or list it with a feed BuildRepositories.psd1 declares"
        }
        Get-MFModuleReport -ModuleName $moduleName -From $from -Version $found.Version -Prerelease $found.PrivateData.PSData.Prerelease
        continue
    }
    $pin = if($from -eq 'Pinned'){ $pins[$moduleName] }
    $installedSplat = @{ Name = $moduleName; ErrorAction = 'SilentlyContinue' }
    if($pin){ $installedSplat.Version = $pin }
    $installed = Get-InstalledPSResource @installedSplat | Sort-Object -Property Version -Descending | Select-Object -First 1
    Get-MFModuleReport -ModuleName $moduleName -From $from -Pin $pin -Version $installed.Version -Prerelease $installed.Prerelease
}
