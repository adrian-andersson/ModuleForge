[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Read-MFProjectConfig.ps1'
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFProjectPlatform.ps1'
        'Get-MFChangeLogPrefix.ps1'
        'Get-MFCheckSetting.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Get-MFProjectFacts'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $catalog = @(Get-MFTemplateCatalog -ResourceFolder (Join-Path $sourcePath 'resource'))
    #A project with the config and files given
    $newProject = {
        param([string]$Name, [hashtable]$Config = @{}, [string[]]$Files = @(), [string[]]$Folders = @())
        $root = Join-Path $TestDrive $Name
        $null = New-Item -ItemType Directory -Path $root
        $settings = @{ moduleName = 'FactModule'; description = 'Facts' }
        foreach($key in $Config.Keys){ $settings[$key] = $Config[$key] }
        [PSCustomObject]$settings | Export-Clixml (Join-Path $root 'moduleForgeConfig.xml')
        foreach($folder in $Folders){ $null = New-Item -ItemType Directory -Path (Join-Path $root $folder) -Force }
        foreach($file in $Files){ $full = Join-Path $root $file; $null = New-Item -ItemType Directory -Path (Split-Path $full -Parent) -Force; $null = New-Item -ItemType File -Path $full }
        $root
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFProjectFacts' {
    It 'Should give the defaults for settings an older config doesn''t have' {
        $facts = Get-MFProjectFacts -ModulePath (& $newProject 'defaults' -Folders 'source/functions') -Catalog $catalog
        $facts.ModuleName | Should -Be 'FactModule'
        $facts.PreferredPublicFolder | Should -Be 'Functions'
        $facts.PreferredTestFileLocation | Should -Be 'SideBySide'
        $facts.ChangelogAttribution | Should -BeFalse
        $facts.LimitReleasesToBranches | Should -BeNullOrEmpty
        $facts.PublishStableToPSGallery | Should -BeFalse
        $facts.ReleaseBehaviour | Should -BeExactly 'NoSign'
        $facts.SignPrereleases | Should -BeFalse
        $facts.AllowPSGalleryPublishForPrivateRepo | Should -BeFalse
        $facts.AllowAZDTagRelease | Should -BeFalse
        $facts.StageBuilds | Should -BeFalse
        $facts.PesterParallel | Should -BeFalse
        $facts.ExportFolders | Should -Be @('functions')
    }

    It 'Should give the test runners and coverage targets, and whether any is set' {
        $facts = Get-MFProjectFacts -ModulePath (& $newProject 'testSettings' -Config @{ coverageTarget = 85; pesterAdditionalRunners = [string[]]@('macOS') } -Folders 'source/functions') -Catalog $catalog
        $facts.CoverageTarget | Should -Be 85
        $facts.PesterAdditionalRunners | Should -Be 'macOS'
        $facts.PesterCoverageRunner | Should -Be 'Linux'
        $facts.FileCoverageMustPass | Should -BeFalse
        $facts.CheckSettingsSet | Should -BeTrue
        (Get-MFProjectFacts -ModulePath (& $newProject 'noTestSettings' -Folders 'source/functions') -Catalog $catalog).CheckSettingsSet | Should -BeFalse
    }

    It 'Should read the settings the project has' {
        $root = & $newProject 'settings' -Config @{ preferredPublicFolder = 'Public'; preferredTestFileLocation = 'TestsFolder'; changelogAttribution = $true; minimumPsVersion = [version]'5.1'; limitReleasesToBranches = [string[]]@('main', 'release/*'); publishStableToPSGallery = $true; allowPSGalleryPublishForPrivateRepo = $true; allowAZDTagRelease = $true; stageBuilds = $true; pesterParallel = $true; releaseBehaviour = 'SimpleSign'; signPrereleases = $true } -Folders 'source/functions','source/public'
        $facts = Get-MFProjectFacts -ModulePath $root -Catalog $catalog
        $facts.MinimumPsVersion | Should -Be '5.1'
        $facts.PreferredPublicFolder | Should -Be 'Public'
        $facts.PreferredTestFileLocation | Should -Be 'TestsFolder'
        $facts.ChangelogAttribution | Should -BeTrue
        $facts.LimitReleasesToBranches | Should -Be @('main', 'release/*')
        $facts.PublishStableToPSGallery | Should -BeTrue
        $facts.AllowPSGalleryPublishForPrivateRepo | Should -BeTrue
        $facts.AllowAZDTagRelease | Should -BeTrue
        $facts.StageBuilds | Should -BeTrue
        $facts.PesterParallel | Should -BeTrue
        $facts.ReleaseBehaviour | Should -BeExactly 'SimpleSign'
        $facts.SignPrereleases | Should -BeTrue
        $facts.ExportFolders | Should -Be @('functions','public')
    }

    It 'Should list the platforms, optional workflows and rule sets the project has' {
        $root = & $newProject 'ci' -Files '.github/workflows/pesterTest.yml','.github/workflows/buildTest.yml','PSScriptAnalyzer/clm.psd1','PSScriptAnalyzer/rules/HelpExamples/HelpExamples.psm1'
        $facts = Get-MFProjectFacts -ModulePath $root -Catalog $catalog
        $facts.Platforms | Should -Be @('GitHub')
        $facts.OptionalWorkflows | Should -Be @('BuildTest')
        $facts.RuleSets | Should -Be @('CLM','HelpExamples')
        $facts.RemovedProjectRules | Should -BeNullOrEmpty
    }

    It 'Should give the rule sets the project has recorded as removed' {
        $root = & $newProject 'removedRules' -Config @{ removedProjectRules = [string[]]@('Complexity', 'Verbosity') } -Files 'PSScriptAnalyzer/rules/HelpExamples/HelpExamples.psm1'
        $facts = Get-MFProjectFacts -ModulePath $root -Catalog $catalog
        $facts.RemovedProjectRules | Should -Be @('Complexity', 'Verbosity')
        $facts.RuleSets | Should -Be @('HelpExamples')
    }

    It 'Should give the prefixes, with the project''s changes' {
        $facts = Get-MFProjectFacts -ModulePath (& $newProject 'prefixes' -Config @{ changeLogTypes = @{ ci = $true; security = 'Security Fixes' } }) -Catalog $catalog
        $facts.ChangeLogPrefixes.Where({ $_.Included }).Prefix | Should -Contain 'ci'
        $facts.ChangeLogPrefixes.Where({ $_.Included }).Prefix | Should -Contain 'security'
    }

    It 'Should read the ModuleForge pin from BuildDependencies.psd1' {
        $root = & $newProject 'pin'
        Set-Content -Path (Join-Path $root 'BuildDependencies.psd1') -Value "@{ ModuleForge = @{ version = '[1.5.0, 2.0.0)'; prerelease = 'true' } }"
        $facts = Get-MFProjectFacts -ModulePath $root -Catalog $catalog
        $facts.ModuleForgePin | Should -Be '[1.5.0, 2.0.0)'
        $facts.ModuleForgePinPrerelease | Should -BeTrue
    }

    It 'Should give no pin when there''s no BuildDependencies.psd1' {
        (Get-MFProjectFacts -ModulePath (& $newProject 'noPin') -Catalog $catalog).ModuleForgePin | Should -BeNullOrEmpty
    }
}
