[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Reference Current Path
    $currentPath = $(get-location).path
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    #Dependencies by filename anywhere under source/, loaded in this order. Throws if a name is missing or found more than once
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Read-MFProjectConfig.ps1'
        'Save-MFProjectConfig.ps1'
        'Clear-MFProjectSetting.ps1'
        'ConvertTo-MFStartVersion.ps1'
        'ConvertTo-MFSafeUri.ps1'
        'Test-MFModuleName.ps1'
        'Get-MFLicenseUri.ps1'
        'Get-MFDefaultBranch.ps1'
        'New-MFProject.ps1'
        'Add-MFProjectScripts.ps1'
        'Add-MFFilesAndFolders.ps1'
        'Get-MFChangeLogPrefix.ps1'
        'ConvertTo-MFSemver.ps1'
        'Get-MFGitVersionTag.ps1'
        'Update-MFConventionsBlock.ps1'
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
        'Update-MFReleaseModule.ps1'
    )
    $dependencies.ForEach{ . $_ }
    
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    
    #Create a temp folder so we don't clobber anything
    $testPath = join-path -path $TestDrive -childPath 'moduleTest'

}

Describe 'Update-MFProject' {
    BeforeAll{
        new-item -ItemType Directory -path $testPath
        Set-Location $testPath
    }
    It 'Should fail to update due to missing config file' {
        
        {$update = @{
                moduleName = 'UpdatedName'
            };
        Update-MFProject $update} | Should -throw '*Unable to find config file at*'
    }


    AfterAll{
        Set-Location $currentPath
        Remove-Item $testPath -Force -Recurse -ProgressAction SilentlyContinue
    }

}
Describe 'Update-MFProject' {
    BeforeAll{
        new-item -ItemType Directory -path $testPath
        set-location $testPath
        $moduleConfig = join-path $testPath -ChildPath moduleForgeConfig.xml
        $sourceFolder = join-path $testPath -ChildPath 'source'

    }
    It 'should create scaffold with mandatory parameters' {
        $params = @{
            ModuleName = 'TestModule'
            description = 'Test description'
        }
        new-mfProject @params
        Test-Path -Path $moduleConfig | Should -Be $true
        Test-Path -Path $sourceFolder | Should -Be $true
    }


    It 'Should refuse a module name that could point outside the build folder, and leave the config alone' {
        $before = (Import-Clixml -LiteralPath $moduleConfig).moduleName
        foreach($badName in '..', 'a/b', 'My..Module'){
            { Update-MFProject -ModuleName $badName } | Should -Throw "*can't be a module name*"
        }
        (Import-Clixml -LiteralPath $moduleConfig).moduleName | Should -Be $before
    }

    It 'Should update the config file' {
        $update = @{
            moduleName = 'UpdatedName'
            description = 'Test Description 2'
            companyName = 'TestCompany2'
            minimumPsVersion = '7.4'
            moduleAuthors = @('brian.may','jeremy.clarkson','richard.hammond')
            moduleTags = @('one','two')
            projectUri = 'https://example.com'
            iconUri = 'https://example.com/logo.png'
            licenseUri = 'https://example.com/license.md'
            DefaultCommandPrefix = 'tst'
            RequiredModules = @('Microsoft.PowerShell.PSResourceGet','Pester')
            ExternalModuleDependencies = 'PSReadLine'
            PrivateData = @{ TestKey = 'TestValue' }
        }
        Update-MFProject @update
        $config = Import-Clixml -Path $moduleConfig
        $config.moduleName | Should -Be $update.moduleName
        $config.description | Should -Be $update.description
        $config.companyName | Should -Be $update.companyName
        $config.minimumPsVersion | Should -Be $update.minimumPsVersion
        $config.moduleAuthors | Should -Be $update.moduleAuthors
        $config.tags | should -be $update.moduleTags
        $config.projectUri | Should -Be $update.projectUri
        $config.iconUri | Should -Be $update.iconUri
        $config.licenseUri | Should -Be $update.licenseUri
        $config.DefaultCommandPrefix | Should -Be $update.DefaultCommandPrefix
        $config.RequiredModules | Should -Contain 'Pester'
        $config.ExternalModuleDependencies | Should -Contain 'PSReadLine'
        $config.PrivateData.TestKey | Should -Be 'TestValue'
    }

    It 'Should add testDependencies to a config made before the setting existed' {
        #Strip the setting, as a config from an older ModuleForge would not have it
        $config = Import-Clixml -Path $moduleConfig
        $config.PSObject.Properties.Remove('testDependencies')
        $config | Export-Clixml -Path $moduleConfig
        (Import-Clixml -Path $moduleConfig).PSObject.Properties.Name | Should -Not -Contain 'testDependencies'

        Update-MFProject -TestDependencies All
        (Import-Clixml -Path $moduleConfig).testDependencies | Should -Be 'All'
    }

    It 'Should add sourceProvenance to a config made before the setting existed' {
        $config = Import-Clixml -Path $moduleConfig
        $config.PSObject.Properties.Remove('sourceProvenance')
        $config | Export-Clixml -Path $moduleConfig
        Update-MFProject -SourceProvenance Minimal
        (Import-Clixml -Path $moduleConfig).sourceProvenance | Should -Be 'Minimal'
    }

    It 'Should reject an unknown sourceProvenance setting' {
        { Update-MFProject -SourceProvenance Everything } | Should -Throw "*parameter 'SourceProvenance'*"
    }

    It 'Should turn buildTestReleaseNotes off and on again, including on a config made before the setting existed' {
        $config = Import-Clixml -Path $moduleConfig
        $config.PSObject.Properties.Remove('buildTestReleaseNotes')
        $config | Export-Clixml -Path $moduleConfig
        Update-MFProject -BuildTestReleaseNotes $false
        (Import-Clixml -Path $moduleConfig).buildTestReleaseNotes | Should -BeFalse
        Update-MFProject -BuildTestReleaseNotes $true
        (Import-Clixml -Path $moduleConfig).buildTestReleaseNotes | Should -BeTrue
    }

    It 'Should turn changelogAttribution on and off again, including on a config made before the setting existed' {
        $config = Import-Clixml -Path $moduleConfig
        $config.PSObject.Properties.Remove('changelogAttribution')
        $config | Export-Clixml -Path $moduleConfig
        Update-MFProject -ChangelogAttribution $true
        (Import-Clixml -Path $moduleConfig).changelogAttribution | Should -BeTrue
        Update-MFProject -ChangelogAttribution $false
        (Import-Clixml -Path $moduleConfig).changelogAttribution | Should -BeFalse
    }

    It 'Should set the test runners, coverage targets and findings that fail, including false, 0 and none, on a config made before them' {
        $config = Import-Clixml -Path $moduleConfig
        foreach($name in 'pesterCoverageRunner','pesterAdditionalRunners','pesterCoverageTestsMustPass','pesterAdditionalMustPass','coverageTarget','coverageMustPass','fileCoverageTarget','fileCoverageMustPass','noFilesWithZeroCoverage','lintMustPass','projectRulesMustPass'){ $config.PSObject.Properties.Remove($name) }
        $config | Export-Clixml -Path $moduleConfig
        Update-MFProject -PesterCoverageRunner Windows -PesterAdditionalRunners macOS, Linux, macOS -PesterCoverageTestsMustPass $false -PesterAdditionalMustPass $false -CoverageTarget 85 -CoverageMustPass $false -FileCoverageTarget 0 -FileCoverageMustPass $true -NoFilesWithZeroCoverage $true -LintMustPass $true -ProjectRulesMustPass SecretsScan, CrossPlatform, SecretsScan
        $saved = Import-Clixml -Path $moduleConfig
        $saved.lintMustPass | Should -BeTrue
        $saved.projectRulesMustPass | Should -Be @('SecretsScan', 'CrossPlatform')
        $saved.pesterCoverageRunner | Should -Be 'Windows'
        $saved.pesterAdditionalRunners | Should -Be @('macOS', 'Linux')
        $saved.pesterCoverageTestsMustPass | Should -BeFalse
        $saved.pesterAdditionalMustPass | Should -BeFalse
        $saved.coverageTarget | Should -Be 85
        $saved.coverageMustPass | Should -BeFalse
        $saved.fileCoverageTarget | Should -Be 0
        $saved.fileCoverageMustPass | Should -BeTrue
        $saved.noFilesWithZeroCoverage | Should -BeTrue
    }

    It 'Should leave the test settings alone when they''re not passed, and clear the additional runners with @()' {
        Update-MFProject -PesterAdditionalRunners Windows -CoverageTarget 90
        Update-MFProject -Description 'Something else'
        $saved = Import-Clixml -Path $moduleConfig
        $saved.pesterAdditionalRunners | Should -Be 'Windows'
        $saved.coverageTarget | Should -Be 90
        Update-MFProject -PesterAdditionalRunners @() -ProjectRulesMustPass @()
        $saved = Import-Clixml -Path $moduleConfig
        #Counted, as an empty object where the list should be passes BeNullOrEmpty, and the workflows read one as a name
        @($saved.pesterAdditionalRunners).Count | Should -Be 0
        @($saved.projectRulesMustPass).Count | Should -Be 0
        $saved.PSObject.Properties.Name | Should -Contain 'pesterAdditionalRunners'
    }

    It 'Should store the runners as the template spells them, and drop names that differ only in case' {
        Update-MFProject -PesterCoverageRunner linux -PesterAdditionalRunners MACOS, windows, macOS -ProjectRulesMustPass secretsscan, CrossPlatform, SecretsScan
        $saved = Import-Clixml -Path $moduleConfig
        $saved.pesterCoverageRunner | Should -BeExactly 'Linux'
        $saved.pesterAdditionalRunners | Should -BeExactly @('macOS', 'Windows')
        $saved.projectRulesMustPass | Should -BeExactly @('secretsscan', 'CrossPlatform')
    }

    It 'Should refuse a coverage target over 100, and a runner it doesn''t know' {
        { Update-MFProject -CoverageTarget 101 } | Should -Throw "*parameter 'CoverageTarget'*"
        { Update-MFProject -PesterAdditionalRunners FreeBSD } | Should -Throw "*parameter 'PesterAdditionalRunners'*"
    }

    It 'Should set limitReleasesToBranches, and clear it with @(), including on a config made before the setting existed' {
        $config = Import-Clixml -Path $moduleConfig
        $config.PSObject.Properties.Remove('limitReleasesToBranches')
        $config | Export-Clixml -Path $moduleConfig
        Update-MFProject -LimitReleasesToBranches main, 'release/*', main
        (Import-Clixml -Path $moduleConfig).limitReleasesToBranches | Should -Be @('main', 'release/*')
        Update-MFProject -Description 'Something else'
        (Import-Clixml -Path $moduleConfig).limitReleasesToBranches | Should -Be @('main', 'release/*')
        Update-MFProject -LimitReleasesToBranches @()
        (Import-Clixml -Path $moduleConfig).limitReleasesToBranches | Should -BeNullOrEmpty
    }

    It 'Should turn <Setting> on and off again, including on a config made before the setting existed' -ForEach @(
        @{ Setting = 'publishStableToPSGallery' }
        @{ Setting = 'allowPSGalleryPublishForPrivateRepo' }
        @{ Setting = 'allowAZDTagRelease' }
        @{ Setting = 'stageBuilds' }
        @{ Setting = 'pesterParallel' }
        @{ Setting = 'signPrereleases' }
    ) {
        $config = Import-Clixml -Path $moduleConfig
        $config.PSObject.Properties.Remove($Setting)
        $config | Export-Clixml -Path $moduleConfig
        $splat = @{ $Setting = $true }
        Update-MFProject @splat
        (Import-Clixml -Path $moduleConfig).$Setting | Should -BeTrue
        Update-MFProject -Description 'Something else'
        (Import-Clixml -Path $moduleConfig).$Setting | Should -BeTrue
        $splat[$Setting] = $false
        Update-MFProject @splat
        (Import-Clixml -Path $moduleConfig).$Setting | Should -BeFalse
    }

    It 'Should set releaseBehaviour as the workflows spell it, and put the releaseModule.yml for it in place once it''s saved' {
        $config = Import-Clixml -Path $moduleConfig
        $config.PSObject.Properties.Remove('releaseBehaviour')
        $config | Export-Clixml -Path $moduleConfig
        $seen = [Collections.Generic.List[string]]::new()
        Mock -CommandName Update-MFReleaseModule -MockWith { $seen.Add((Import-Clixml -Path (Join-Path $ModulePath $ConfigFile)).releaseBehaviour) }
        Update-MFProject -ReleaseBehaviour simplesign
        (Import-Clixml -Path $moduleConfig).releaseBehaviour | Should -BeExactly 'SimpleSign'
        $seen | Should -BeExactly 'SimpleSign'
        #Another setting leaves both alone, and -WhatIf changes neither
        Update-MFProject -Description 'Something else'
        Update-MFProject -ReleaseBehaviour NoSign -WhatIf
        (Import-Clixml -Path $moduleConfig).releaseBehaviour | Should -BeExactly 'SimpleSign'
        $seen | Should -HaveCount 1
        Update-MFProject -ReleaseBehaviour NoSign
        (Import-Clixml -Path $moduleConfig).releaseBehaviour | Should -BeExactly 'NoSign'
        { Update-MFProject -ReleaseBehaviour Other } | Should -Throw '*NoSign,SimpleSign*'
    }

    It 'Should keep one branch as a list, as the setting is always one' {
        Update-MFProject -LimitReleasesToBranches main
        $saved = (Import-Clixml -Path $moduleConfig).limitReleasesToBranches
        $saved -is [Collections.IList] | Should -BeTrue -Because "it was saved as $($saved.GetType().Name)"
        @($saved) | Should -Be @('main')
        Update-MFProject -LimitReleasesToBranches @()
    }

    It 'Should refuse <Name> as a branch to release from' -ForEach @(
        @{ Name = 'a name with a space'; Branch = 'release 1' }
        @{ Name = 'a bracket'; Branch = 'release[1]' }
        @{ Name = 'two dots'; Branch = 'release..1' }
        @{ Name = 'an empty name'; Branch = '' }
        @{ Name = 'a leading dash'; Branch = '-main' }
    ) {
        { Update-MFProject -LimitReleasesToBranches $Branch } | Should -Throw "*can't be a branch name*"
    }

    It 'Should set preferredTestFileLocation, including on a config made before the setting existed' {
        $config = Import-Clixml -Path $moduleConfig
        $config.PSObject.Properties.Remove('preferredTestFileLocation')
        $config | Export-Clixml -Path $moduleConfig
        Update-MFProject -PreferredTestFileLocation TestsFolder
        (Import-Clixml -Path $moduleConfig).preferredTestFileLocation | Should -Be 'TestsFolder'
        Update-MFProject -PreferredTestFileLocation SideBySide
        (Import-Clixml -Path $moduleConfig).preferredTestFileLocation | Should -Be 'SideBySide'
    }

    It 'Should set preferredPublicFolder, including on a config made before the setting existed' {
        $config = Import-Clixml -Path $moduleConfig
        $config.PSObject.Properties.Remove('preferredPublicFolder')
        $config | Export-Clixml -Path $moduleConfig
        Update-MFProject -PreferredPublicFolder Public
        (Import-Clixml -Path $moduleConfig).preferredPublicFolder | Should -Be 'Public'
        Update-MFProject -PreferredPublicFolder Functions
        (Import-Clixml -Path $moduleConfig).preferredPublicFolder | Should -Be 'Functions'
    }

    It 'Should reject an unknown preferredPublicFolder' {
        { Update-MFProject -PreferredPublicFolder Exported } | Should -Throw "*parameter 'PreferredPublicFolder'*"
    }

    It 'Should reject an unknown preferredTestFileLocation' {
        { Update-MFProject -PreferredTestFileLocation Elsewhere } | Should -Throw "*parameter 'PreferredTestFileLocation'*"
    }

    It 'Should set changeLogTypes, including on a config made before the setting existed' {
        $config = Import-Clixml -Path $moduleConfig
        $config.PSObject.Properties.Remove('changeLogTypes')
        $config | Export-Clixml -Path $moduleConfig
        Update-MFProject -ChangeLogTypes @{ ci = $true; docs = $false; security = 'Security Fixes' }
        $saved = (Import-Clixml -Path $moduleConfig).changeLogTypes
        $saved | Should -BeOfType [hashtable]
        $saved.ci | Should -BeTrue
        $saved.docs | Should -BeFalse
        $saved.security | Should -Be 'Security Fixes'
    }

    It 'Should replace the earlier changes, and go back to the defaults with @{}' {
        Update-MFProject -ChangeLogTypes @{ ci = $true }
        Update-MFProject -ChangeLogTypes @{ docs = $false }
        (Import-Clixml -Path $moduleConfig).changeLogTypes.Keys | Should -Be @('docs')
        Update-MFProject -ChangeLogTypes @{}
        (Import-Clixml -Path $moduleConfig).changeLogTypes.Count | Should -Be 0
    }

    It 'Should refuse changeLogTypes that Get-MFGitChangeLog couldn''t use, and keep what was there' {
        Update-MFProject -ChangeLogTypes @{ ci = $true }
        { Update-MFProject -ChangeLogTypes @{ security = $true } } | Should -Throw "*isn't a known prefix*"
        { Update-MFProject -ChangeLogTypes @{ 'Not A Prefix' = 'Heading' } } | Should -Throw "*isn't a prefix commits can use*"
        (Import-Clixml -Path $moduleConfig).changeLogTypes.ci | Should -BeTrue
    }

    It 'Should leave changeLogTypes alone when it is not passed' {
        Update-MFProject -ChangeLogTypes @{ ci = $true }
        Update-MFProject -Description 'Something else again'
        (Import-Clixml -Path $moduleConfig).changeLogTypes.ci | Should -BeTrue
    }

    It 'Should leave changelogAttribution alone when it is not passed' {
        Update-MFProject -ChangelogAttribution $true
        Update-MFProject -Description 'Something else again'
        (Import-Clixml -Path $moduleConfig).changelogAttribution | Should -BeTrue
    }

    It 'Should leave buildTestReleaseNotes alone when it is not passed' {
        Update-MFProject -BuildTestReleaseNotes $false
        Update-MFProject -Description 'Something else'
        (Import-Clixml -Path $moduleConfig).buildTestReleaseNotes | Should -BeFalse
    }
    It 'Should add startVersion to a config made before the setting existed, including 0' {
        $config = Import-Clixml -Path $moduleConfig
        $config.PSObject.Properties.Remove('startVersion')
        $config | Export-Clixml -Path $moduleConfig
        Mock Get-MFGitVersionTag { }
        Update-MFProject -StartVersion 0 -WarningVariable startWarnings -WarningAction SilentlyContinue
        (Import-Clixml -Path $moduleConfig).startVersion | Should -Be 0
        $startWarnings | Should -BeNullOrEmpty
    }

    It 'Should warn that startVersion is too late once the project has a release' {
        Mock Get-MFGitVersionTag { [PSCustomObject]@{ Tag = 'v1.2.0'; Version = [semver]'1.2.0' } }
        $warnings = Update-MFProject -StartVersion 3 -WarningAction Continue 3>&1
        (Import-Clixml -Path $moduleConfig).startVersion | Should -Be 3
        "$warnings" | Should -BeLike '*released v1.2.0 already*'
    }

    It 'Should keep a full startVersion as text, and a major as a number' {
        Mock Get-MFGitVersionTag { }
        Update-MFProject -StartVersion '2.3.0'
        (Import-Clixml -Path $moduleConfig).startVersion | Should -Be '2.3.0'
        Update-MFProject -StartVersion '2.0.0'
        (Import-Clixml -Path $moduleConfig).startVersion | Should -BeOfType [int]
    }

    It 'Should refuse a startVersion that is not a major or a full version, and keep the config' {
        Mock Get-MFGitVersionTag { }
        Update-MFProject -StartVersion 4
        { Update-MFProject -StartVersion '4.1' } | Should -Throw '*major version*'
        (Import-Clixml -Path $moduleConfig).startVersion | Should -Be 4
    }
    It 'Should empty each setting -Clear names, as a project that never set it has, and leave the rest' {
        $given = @{
            CompanyName = 'Contoso'; ModuleTags = 'one', 'two'; ProjectUri = 'https://example.com/project'; IconUri = 'https://example.com/icon.png'
            LicenseUri = 'https://example.com/license'; RequiredModules = @('PSReadLine'); ExternalModuleDependencies = @('Az'); DefaultCommandPrefix = 'Abc'
            PrivateData = @{ a = 1 }; ChangeLogTypes = @{ ci = $true }; LimitReleasesToBranches = 'main'; PesterAdditionalRunners = 'Windows'
            ProjectRulesMustPass = 'SecretsScan'
        }
        #Not beside DefaultCommandPrefix, as a project can't set both
        Update-MFProject -FunctionPrefix 'Abc' -Clear DefaultCommandPrefix
        Update-MFProject -Clear FunctionPrefix
        (Import-Clixml $moduleConfig).functionPrefix | Should -BeNullOrEmpty
        $fields = @{}
        foreach($name in $given.Keys){ $fields[$name] = if($name -eq 'ModuleTags'){ 'tags' }else{ $name } }
        Update-MFProject @given
        $set = Import-Clixml $moduleConfig
        foreach($name in $fields.Values){ "$($set.$name)" | Should -Not -BeNullOrEmpty -Because "$name was set" }
        $before = @($set.PSObject.Properties.Name)

        Update-MFProject -Clear ([string[]]$given.Keys)
        $cleared = Import-Clixml $moduleConfig
        foreach($name in $fields.Values){ @($cleared.$name | Where-Object { "$_" }).Count | Should -Be 0 -Because "$name was cleared" }
        #No second copy of a setting under another case
        @($cleared.PSObject.Properties.Name | Sort-Object) | Should -Be @($before | Sort-Object)
        #The workflows read these two as lists
        foreach($name in 'pesterAdditionalRunners', 'projectRulesMustPass'){ , $cleared.$name | Should -BeOfType [Collections.IList] }
        $cleared.moduleName | Should -Be $set.moduleName
        $cleared.description | Should -Be $set.description
        $cleared.guid | Should -Be $set.guid
    }

    It 'Should clear one setting and set another in one go, but not the same one' {
        Update-MFProject -Clear DefaultCommandPrefix -CompanyName 'Contoso'
        (Import-Clixml $moduleConfig).companyName | Should -Be 'Contoso'
        { Update-MFProject -Clear CompanyName -CompanyName 'Fabrikam' } | Should -Throw '*both set and clear CompanyName*'
        (Import-Clixml $moduleConfig).companyName | Should -Be 'Contoso'
    }

    It 'Should change nothing with -Clear and -WhatIf' {
        Update-MFProject -Clear CompanyName -WhatIf
        (Import-Clixml $moduleConfig).companyName | Should -Be 'Contoso'
    }

    It 'Should no longer offer the legacy command prefix, but still take it, as New-MFProject does' {
        foreach($command in 'Update-MFProject', 'New-MFProject')
        {
            $offered = @((TabExpansion2 -inputScript "$command -D" -cursorColumn "$command -D".Length).CompletionMatches.CompletionText)
            $offered | Should -Contain '-Description'
            $offered | Should -Not -Contain '-DefaultCommandPrefix'
        }
        Update-MFProject -DefaultCommandPrefix 'Old'
        (Import-Clixml $moduleConfig).DefaultCommandPrefix | Should -Be 'Old'
    }

    It 'Should set the function prefix, moving from DefaultCommandPrefix in one go, and refuse to have both' {
        Update-MFProject -DefaultCommandPrefix 'Old'
        { Update-MFProject -FunctionPrefix 'ABC' } | Should -Throw 'Unable to use FunctionPrefix with DefaultCommandPrefix*'
        (Import-Clixml $moduleConfig).functionPrefix | Should -BeNullOrEmpty
        Update-MFProject -FunctionPrefix 'ABC' -Clear DefaultCommandPrefix
        $config = Import-Clixml $moduleConfig
        $config.functionPrefix | Should -BeExactly 'ABC'
        $config.DefaultCommandPrefix | Should -BeNullOrEmpty
        { Update-MFProject -DefaultCommandPrefix 'Old' } | Should -Throw 'Unable to use FunctionPrefix with DefaultCommandPrefix*'
        { Update-MFProject -FunctionPrefix 'A-B' } | Should -Throw "*'A-B' can't be a function prefix*"
        Update-MFProject -Clear FunctionPrefix
    }

    It 'Should refuse to clear a setting that has to have a value' {
        { Update-MFProject -Clear ModuleName } | Should -Throw '*ValidateSet*'
    }

    It 'Should change an existing testDependencies setting' {
        Update-MFProject -TestDependencies None
        (Import-Clixml -Path $moduleConfig).testDependencies | Should -Be 'None'
    }

    It 'Should reject an unknown testDependencies value' {
        { Update-MFProject -TestDependencies Everything } | Should -Throw "*parameter 'TestDependencies'*"
    }

    AfterAll{

        Set-Location $currentPath
        Remove-Item $testPath -Force -Recurse -ProgressAction SilentlyContinue
    }

}
