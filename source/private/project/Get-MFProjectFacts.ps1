function Get-MFProjectFacts
{
    <#
        .SYNOPSIS
            Gets a project's settled facts, from its config and files, without asking git

        .DESCRIPTION
            The facts that only change when the project's settings or files do: its name, where its functions and tests
            go, the CI platforms and optional workflows it uses, its Project Rules, its commit prefixes, and the
            ModuleForge version CI builds with. Settings a config made by an earlier ModuleForge doesn't have yet are
            given their defaults.

            Get-MFProject adds what changes with each commit, such as versions. ConvertTo-MFConventionsBlock writes these
            into CONVENTIONS.md, so they're the same everywhere they appear.

        .EXAMPLE
            Get-MFProjectFacts -ModulePath C:\Projects\MyModule -Catalog (Get-MFTemplateCatalog -ResourceFolder $resourceFolder)

            #### DESCRIPTION
            The facts of the project in C:\Projects\MyModule.

            #### OUTPUT
            ModuleName                : MyModule
            ExportFolders             : {functions}
            PreferredPublicFolder     : Functions
            PreferredTestFileLocation : SideBySide
            Platforms                 : {GitHub}

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Facts are what it gets, together')]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project root
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #The templates, from Get-MFTemplateCatalog, to tell which platforms and optional workflows the project uses
        [Parameter(Mandatory)]
        [PSCustomObject[]]$Catalog,
        #Module Config reference
        [Parameter()]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
    }
    process{
        $config = Read-MFProjectConfig -Path (Join-Path -Path $ModulePath -ChildPath $ConfigFile) -ErrorAction Stop
        $source = Join-Path -Path $ModulePath -ChildPath 'source'

        #Exported functions are read from both folders, so list the ones there are
        $exportFolders = @('functions','public').Where({ Test-Path -LiteralPath (Join-Path -Path $source -ChildPath $_) })
        $platforms = @(Get-MFProjectPlatform -ModulePath $ModulePath -Catalog $Catalog)
        $workflows = @($Catalog.Where({ $_.Optional -and $_.Platform -in $platforms -and (Test-Path -LiteralPath (Join-Path -Path $ModulePath -ChildPath $_.ProjectPath) -PathType Leaf) }) |
            ForEach-Object { $_.Name } | Sort-Object -Unique)
        $rulesFolder = Join-Path -Path $ModulePath -ChildPath 'PSScriptAnalyzer'
        $ruleSets = @(
            if(Test-Path -LiteralPath (Join-Path -Path $rulesFolder -ChildPath 'clm.psd1')){ 'CLM' }
            if(Test-Path -LiteralPath (Join-Path -Path $rulesFolder -ChildPath 'compatibility.psd1')){ 'Compatibility' }
            foreach($folder in 'rules','testRules')
            {
                Get-ChildItem -LiteralPath (Join-Path -Path $rulesFolder -ChildPath $folder) -Directory -ErrorAction Ignore | ForEach-Object { $_.Name }
            }
        ) | Sort-Object

        $changeSplat = if($config.changeLogTypes -is [hashtable]){ @{ Change = $config.changeLogTypes } }else{ @{} }
        $prefixes = @(Get-MFChangeLogPrefix @changeSplat -WarningAction SilentlyContinue)

        $pinFile = Join-Path -Path $ModulePath -ChildPath 'BuildDependencies.psd1'
        $pin = if(Test-Path -LiteralPath $pinFile){ (Import-PowerShellDataFile -LiteralPath $pinFile).ModuleForge }

        #The test runners and coverage targets, with what a missing setting means
        $tests = Get-MFCheckSetting -ModulePath $ModulePath -ConfigFile $ConfigFile

        [PSCustomObject]@{
            ModuleName                = "$($config.moduleName)"
            Description               = "$($config.description)"
            #The PowerShell the built module needs, as its manifest's PowerShellVersion. Building it needs 7.6 or newer either way
            MinimumPsVersion          = $(if($config.minimumPsVersion){ "$($config.minimumPsVersion)" })
            ModulePath                = $ModulePath
            ExportFolders             = $exportFolders
            PreferredPublicFolder     = $(if($config.preferredPublicFolder){ "$($config.preferredPublicFolder)" }else{ 'Functions' })
            PreferredTestFileLocation = $(if($config.preferredTestFileLocation){ "$($config.preferredTestFileLocation)" }else{ 'SideBySide' })
            #Written into each function's name by New-MFFunction. Null for a project without one
            FunctionPrefix            = $(if("$($config.functionPrefix)".Trim()){ "$($config.functionPrefix)".Trim() })
            Platforms                 = $platforms
            OptionalWorkflows         = $workflows
            RuleSets                  = @($ruleSets)
            #The sets Remove-MFProjectRules took out, which Add-MFProjectRules leaves out unless one is named
            RemovedProjectRules       = @($config.removedProjectRules | Where-Object { $_ } | ForEach-Object { "$_" })
            ChangeLogPrefixes         = $prefixes
            ChangelogAttribution      = [bool]($config.changelogAttribution -eq $true)
            #The branches Build and Release can release from. Empty means any branch
            LimitReleasesToBranches   = @($config.limitReleasesToBranches | Where-Object { $_ } | ForEach-Object { "$_" })
            #Whether a Promote to Stable publishes to PSGallery itself, and whether it can from a private repository
            PublishStableToPSGallery  = [bool]($config.publishStableToPSGallery -eq $true)
            AllowPSGalleryPublishForPrivateRepo = [bool]($config.allowPSGalleryPublishForPrivateRepo -eq $true)
            #How releases are made, NoSign or SimpleSign, and whether prereleases are signed too
            ReleaseBehaviour          = $(if($config.releaseBehaviour -eq 'SimpleSign'){ 'SimpleSign' }else{ 'NoSign' })
            SignPrereleases           = [bool]($config.signPrereleases -eq $true)
            #Whether the release tag alone releases a pull request on Azure DevOps, put down to whoever completed it
            AllowAZDTagRelease        = [bool]($config.allowAZDTagRelease -eq $true)
            #Whether a build replaces the last one only once it has worked
            StageBuilds               = [bool]($config.stageBuilds -eq $true)
            #Whether test runs without coverage share the test files between several processes
            PesterParallel            = [bool]($config.pesterParallel -eq $true)
            ModuleForgePin            = $(if($pin.version){ "$($pin.version)" })
            ModuleForgePinPrerelease  = "$($pin.prerelease)" -eq 'true'
            #The runner that measures coverage and posts the Pester comment, and the others, from Get-MFCheckSetting
            PesterCoverageRunner      = $tests.PesterCoverageRunner
            PesterAdditionalRunners   = $tests.PesterAdditionalRunners
            PesterCoverageTestsMustPass = $tests.PesterCoverageTestsMustPass
            PesterAdditionalMustPass  = $tests.PesterAdditionalMustPass
            CoverageTarget            = $tests.CoverageTarget
            CoverageMustPass          = $tests.CoverageMustPass
            FileCoverageTarget        = $tests.FileCoverageTarget
            FileCoverageMustPass      = $tests.FileCoverageMustPass
            NoFilesWithZeroCoverage   = $tests.NoFilesWithZeroCoverage
            LintMustPass              = $tests.LintMustPass
            ProjectRulesMustPass      = $tests.ProjectRulesMustPass
            #Whether any of those is set, the test runners, coverage and findings. CONVENTIONS.md's facts show them only then, so a project that hasn't set them
            #keeps the block it has
            CheckSettingsSet           = $tests.Set
        }
    }
}
