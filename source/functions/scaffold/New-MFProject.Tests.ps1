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
        'ConvertTo-MFStartVersion.ps1'
        'ConvertTo-MFSafeUri.ps1'
        'Test-MFModuleName.ps1'
        'Get-MFLicenseUri.ps1'
        'Get-MFDefaultBranch.ps1'
        'Update-MFProject.ps1'
        'Update-MFReleaseModule.ps1'
        'Add-MFProjectScripts.ps1'
        'Add-MFFilesAndFolders.ps1'
        'Add-MFGithubScaffold.ps1'
        'Add-MFAzureDevOpsScaffold.ps1'
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateHash.ps1'
        'Get-MFTemplateStatus.ps1'
        'Get-MFTemplateUnreadSetting.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFProjectPlatform.ps1'
        'Get-MFIgnoredOutput.ps1'
        'Get-MFProjectTemplate.ps1'
        'Add-MFBuildDependency.ps1'
        'Add-MFProjectWorkflow.ps1'
        'Add-MFProjectRules.ps1'
        'Get-MFChangeLogPrefix.ps1'
        'Get-MFProjectFacts.ps1'
        'Get-MFCheckSetting.ps1'
        'ConvertTo-MFConventionsBlock.ps1'
        'Add-MFConventions.ps1'
        'Update-MFConventionsBlock.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
        'Get-MFMovedScript.ps1'
        'Get-MFOwnScript.ps1'
    )
    $dependencies.ForEach{ . $_ }
    #The scaffold commands read their templates from source/resource when not running from the module
    $mockPsScriptRoot = $sourcePath
    
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    
    #Create a temp folder so we don't clobber anything
    $testPath = join-path -path $TestDrive -childPath 'moduleTest'

}

Describe 'New-MFProject' {
    BeforeAll{
        new-item -ItemType Directory -path $testPath -force
        set-location $testPath
    }
    It 'should create scaffold with mandatory parameters' {
        $params = @{
            ModuleName = 'TestModule'
            description = 'Test description'
        }
        New-MFProject @params
        $moduleConfig = join-path $testPath -ChildPath moduleForgeConfig.xml
        Test-Path -Path $moduleConfig | Should -Be $true
        $sourceFolder = join-path $testPath -ChildPath 'source'
        Test-Path -Path $sourceFolder | Should -Be $true
    }


    AfterAll{

        Set-Location $currentPath
        Remove-Item $testPath -Force -Recurse -ProgressAction SilentlyContinue
    }

}

Describe 'New-MFProject should throw if config already exists' {
    BeforeAll{
        new-item -ItemType Directory -path $testPath -force
        set-location $testPath
        New-MFProject -ModuleName 'TestModule' -description 'Test description'
    }
    It 'Should throw when a config file already exists in the target path' {
        { New-MFProject -ModuleName 'TestModule' -description 'Test description' } | Should -Throw '*Config already found at*'
    }
    It 'Should refuse a module name that could point outside the build folder, before writing anything' {
        $nameCheck = Join-Path $TestDrive 'nameCheck'
        $null = New-Item -ItemType Directory -Path $nameCheck -Force
        foreach($badName in '..', '../Escape', 'My*', 'My Module', 'CON'){
            { New-MFProject -ModuleName $badName -Description 'Bad name' -ModulePath $nameCheck } | Should -Throw "*can't be a module name*"
        }
        Test-Path -LiteralPath (Join-Path $nameCheck 'moduleForgeConfig.xml') | Should -BeFalse
    }
    It 'Should keep one branch to release from as a list' {
        $branchCheck = Join-Path $TestDrive 'branchCheck'
        $null = New-Item -ItemType Directory -Path $branchCheck -Force
        New-MFProject -ModuleName 'BranchModule' -Description 'Releases from main' -ModulePath $branchCheck -LimitReleasesToBranches main 6>$null
        $saved = (Import-Clixml -Path (Join-Path $branchCheck 'moduleForgeConfig.xml')).limitReleasesToBranches
        $saved -is [Collections.IList] | Should -BeTrue -Because "it was saved as $($saved.GetType().Name)"
        @($saved) | Should -Be @('main')
    }
    It 'Should store the runners as the template spells them, and drop names that differ only in case' {
        $caseCheck = Join-Path $TestDrive 'caseCheck'
        $null = New-Item -ItemType Directory -Path $caseCheck -Force
        New-MFProject -ModuleName 'CaseModule' -Description 'Mixed case' -ModulePath $caseCheck -PesterCoverageRunner windows -PesterAdditionalRunners MACOS, linux, macOS -ProjectRulesMustPass secretsscan, CrossPlatform, SecretsScan 6>$null
        $saved = Import-Clixml -Path (Join-Path $caseCheck 'moduleForgeConfig.xml')
        $saved.pesterCoverageRunner | Should -BeExactly 'Windows'
        $saved.pesterAdditionalRunners | Should -BeExactly @('macOS', 'Linux')
        $saved.projectRulesMustPass | Should -BeExactly @('secretsscan', 'CrossPlatform')
    }
    AfterAll{
        Set-Location $currentPath
        Remove-Item $testPath -Force -Recurse -ProgressAction SilentlyContinue
    }
}

Describe 'New-MFProject' {
    BeforeAll{
        new-item -ItemType Directory -path $testPath
        set-location $testPath
        $moduleConfig = join-path $testPath -ChildPath moduleForgeConfig.xml

    }
    It 'should create a config file with correct parameters' {
        $params = @{
            ModuleName = 'TestModule'
            description = 'Test description'
            moduleAuthors = @('Author1', 'Author2')
            companyName = 'TestCompany'
            moduleTags = @('tag1', 'tag2')
            minimumPsVersion = '7.4'
            projectUri = 'https://example.com'
            iconUri = 'https://example.com/logo.png'
            licenseUri = 'https://example.com/license.md'
            DefaultCommandPrefix = 'tst'

        }
        New-MFProject @params
        $config = Import-Clixml -Path $moduleConfig
        $config.moduleName | Should -Be $params.ModuleName
        $config.description | Should -Be $params.description
        $config.moduleAuthors | Should -Be $params.moduleAuthors
        $config.companyName | Should -Be $params.companyName
        $config.tags | Should -Be $params.moduleTags
        $config.minimumPsVersion |should -be $params.minimumPsVersion
        $config.projectUri |should -be $params.projectUri
        $config.iconUri | should -be $params.iconUri
        $config.licenseUri | should -be $params.licenseUri
        $config.DefaultCommandPrefix |should -be $params.DefaultCommandPrefix
    }

    AfterAll{

        Set-Location $currentPath
        Remove-Item $testPath -Force -Recurse -ProgressAction SilentlyContinue
    }

}

Describe 'New-MFProject -Scaffold' {
    BeforeAll{
        $null = new-item -ItemType Directory -path $testPath -force
        Set-Location $currentPath
    }
    It 'Should add no CI scaffold when -Scaffold is not passed' {
        $plainPath = join-path $testPath -ChildPath 'plain'
        $null = new-item -ItemType Directory -Path $plainPath -Force
        New-MFProject -ModuleName 'PlainModule' -description 'No scaffold' -ModulePath $plainPath
        Test-Path (join-path $plainPath '.github') | Should -Be $false
        Test-Path (join-path $plainPath '.azuredevops') | Should -Be $false
    }
    It 'Should add the GitHub and Azure DevOps scaffolds when both are asked for' {
        $bothPath = join-path $testPath -ChildPath 'both'
        $null = new-item -ItemType Directory -Path $bothPath -Force
        New-MFProject -ModuleName 'BothModule' -description 'Both scaffolds' -ModulePath $bothPath -Scaffold GitHub,AzureDevOps
        Test-Path (join-path $bothPath '.github' -AdditionalChildPath 'workflows','buildandrelease.yml') | Should -Be $true
        Test-Path (join-path $bothPath '.azuredevops' -AdditionalChildPath 'pipelines','buildAndRelease.yml') | Should -Be $true
    }
    It 'Should add only the scaffold asked for' {
        $githubPath = join-path $testPath -ChildPath 'githubOnly'
        $null = new-item -ItemType Directory -Path $githubPath -Force
        New-MFProject -ModuleName 'GithubModule' -description 'GitHub only' -ModulePath $githubPath -Scaffold GitHub
        Test-Path (join-path $githubPath '.github' -AdditionalChildPath 'workflows','pesterTest.yml') | Should -Be $true
        Test-Path (join-path $githubPath '.azuredevops') | Should -Be $false
    }
    It 'Should add no scaffold with -WhatIf' {
        $whatIfPath = join-path $testPath -ChildPath 'whatIf'
        $null = new-item -ItemType Directory -Path $whatIfPath -Force
        New-MFProject -ModuleName 'WhatIfModule' -description 'WhatIf' -ModulePath $whatIfPath -Scaffold GitHub -WhatIf
        Test-Path (join-path $whatIfPath 'moduleForgeConfig.xml') | Should -Be $false
        Test-Path (join-path $whatIfPath '.github') | Should -Be $false
    }
    It 'Should reject an unknown scaffold' {
        { New-MFProject -ModuleName 'BadModule' -description 'Bad' -ModulePath $testPath -Scaffold GitLab } | Should -Throw "*parameter 'Scaffold'*"
    }
    AfterAll{
        Set-Location $currentPath
        Remove-Item $testPath -Force -Recurse -ProgressAction SilentlyContinue
    }
}

Describe 'New-MFProject welcome message' {
    BeforeAll{
        $null = new-item -ItemType Directory -path $testPath -force
        Set-Location $currentPath
        $welcomePath = join-path $testPath -ChildPath 'welcome'
        $null = new-item -ItemType Directory -Path $welcomePath -Force
        #Write-Host goes to the information stream, so capture that, and the output on its own
        $output = New-MFProject -ModuleName 'WelcomeModule' -description 'Welcome' -ModulePath $welcomePath -InformationVariable welcome 6>$null
    }
    It 'Should point to Get-MFGitPrefixHelp for commit message guidance' {
        "$welcome" | Should -Match 'Run the Get-MFGitPrefixHelp function for git commit message guidance'
    }
    It 'Should point to New-MFFunction for starting a function' {
        "$welcome" | Should -Match 'New-MFFunction -Name Get-Thing'
    }
    It 'Should point to the commands that keep the workflows current' {
        "$welcome" | Should -Match 'Get-MFProjectTemplate and Update-MFProjectTemplate'
    }
    It 'Should not put the welcome message in the output' {
        $output | Should -BeNullOrEmpty
    }
    AfterAll{
        Set-Location $currentPath
        Remove-Item $testPath -Force -Recurse -ProgressAction SilentlyContinue
    }
}

Describe 'New-MFProject -ProjectRules' {
    BeforeAll{
        $null = new-item -ItemType Directory -path $testPath -force
        Set-Location $currentPath
    }
    It 'Should add every rule set but CLM and enable Project Rules on both platforms, in one step' {
        $allPath = join-path $testPath -ChildPath 'everything'
        $null = new-item -ItemType Directory -Path $allPath -Force
        New-MFProject -ModuleName 'EverythingModule' -description 'Everything' -ModulePath $allPath -Scaffold GitHub,AzureDevOps -ProjectRules
        foreach($rule in 'rules/HelpExamples/HelpExamples.psm1','rules/ArrayAddition/ArrayAddition.psm1','rules/NestedFunctions/NestedFunctions.psm1','rules/CrossPlatform/CrossPlatform.psm1','rules/SecretsScan/SecretsScan.psm1','rules/Suppressions/Suppressions.psm1','rules/Placeholders/Placeholders.psm1','rules/Pitfalls/Pitfalls.psm1','rules/ErrorHygiene/ErrorHygiene.psm1','rules/Contract/Contract.psm1','compatibility.psd1','rules/Modernize/Modernize.psm1','rules/DynamicCode/DynamicCode.psm1','rules/Complexity/Complexity.psm1','rules/Verbosity/Verbosity.psm1','testRules/PesterIntegrity/PesterIntegrity.psm1')
        {
            Test-Path (join-path $allPath 'PSScriptAnalyzer' -AdditionalChildPath ($rule -split '/')) | Should -Be $true
        }
        #Only when it's named, as it's for a module that has to run in Constrained Language Mode
        Test-Path (join-path $allPath 'PSScriptAnalyzer' -AdditionalChildPath 'clm.psd1') | Should -Be $false
        Test-Path (join-path $allPath '.github' -AdditionalChildPath 'workflows','projectRules.yml') | Should -Be $true
        Test-Path (join-path $allPath '.github' -AdditionalChildPath 'workflows','projectRules.yml.example') | Should -Be $false
        Test-Path (join-path $allPath '.azuredevops' -AdditionalChildPath 'pipelines','projectRules.yml') | Should -Be $true
        #A new project's scaffold has the Release Handover, which releases nothing until someone asks on a pull request
        Test-Path (join-path $allPath '.github' -AdditionalChildPath 'workflows','releaseHandover.yml') | Should -Be $true
        Test-Path (join-path $allPath '.azuredevops' -AdditionalChildPath 'pipelines','releaseHandover.yml') | Should -Be $true
    }
    It 'Should add the rules without a CI scaffold' {
        $rulesOnlyPath = join-path $testPath -ChildPath 'rulesOnly'
        $null = new-item -ItemType Directory -Path $rulesOnlyPath -Force
        New-MFProject -ModuleName 'RulesOnlyModule' -description 'Rules only' -ModulePath $rulesOnlyPath -ProjectRules
        Test-Path (join-path $rulesOnlyPath 'PSScriptAnalyzer' -AdditionalChildPath 'compatibility.psd1') | Should -Be $true
        Test-Path (join-path $rulesOnlyPath '.github') | Should -Be $false
        Test-Path (join-path $rulesOnlyPath 'scripts' -AdditionalChildPath 'Invoke-MFProjectRules.ps1') | Should -Be $true
    }
    It 'Should add no rules when -ProjectRules is not passed' {
        $noRulesPath = join-path $testPath -ChildPath 'noRules'
        $null = new-item -ItemType Directory -Path $noRulesPath -Force
        New-MFProject -ModuleName 'NoRulesModule' -description 'No rules' -ModulePath $noRulesPath -Scaffold GitHub
        Test-Path (join-path $noRulesPath 'PSScriptAnalyzer') | Should -Be $false
        Test-Path (join-path $noRulesPath '.github' -AdditionalChildPath 'workflows','projectRules.yml') | Should -Be $false
    }
    It 'Should add no rules with -WhatIf' {
        $whatIfRulesPath = join-path $testPath -ChildPath 'whatIfRules'
        $null = new-item -ItemType Directory -Path $whatIfRulesPath -Force
        New-MFProject -ModuleName 'WhatIfRulesModule' -description 'WhatIf' -ModulePath $whatIfRulesPath -ProjectRules -WhatIf
        Test-Path (join-path $whatIfRulesPath 'PSScriptAnalyzer') | Should -Be $false
    }
    It 'Should add CONVENTIONS.md and AGENTS.md with -AddConventions, with facts that include the scaffold and rules' {
        $conventionsPath = join-path $testPath -ChildPath 'withConventions'
        $null = new-item -ItemType Directory -Path $conventionsPath -Force
        New-MFProject -ModuleName 'ConventionsModule' -description 'Conventions' -ModulePath $conventionsPath -Scaffold GitHub -ProjectRules -AddConventions
        $conventions = Get-Content (join-path $conventionsPath 'CONVENTIONS.md') -Raw
        $conventions.Contains('# Conventions for ConventionsModule') | Should -BeTrue
        $conventions.Contains('| CI | GitHub Actions |') | Should -BeTrue
        $conventions.Contains('`SecretsScan`') | Should -BeTrue
        Test-Path (join-path $conventionsPath 'AGENTS.md') | Should -Be $true
    }
    It 'Should add no conventions when -AddConventions is not passed' {
        Test-Path (join-path (join-path $testPath -ChildPath 'noRules') 'CONVENTIONS.md') | Should -Be $false
    }
    AfterAll{
        Set-Location $currentPath
        Remove-Item $testPath -Force -Recurse -ProgressAction SilentlyContinue
    }
}

Describe 'New-MFProject trims a trailing path separator' {
    BeforeAll{
        new-item -ItemType Directory -path $testPath -force
        #Run from elsewhere and pass an explicit ModulePath so we exercise the trailing-separator trim branch
        Set-Location $currentPath
    }
    It 'Should handle a ModulePath that ends with a separator' {
        $trailingPath = "$testPath$([IO.Path]::DirectorySeparatorChar)"
        New-MFProject -ModuleName 'TrailingModule' -description 'Trailing separator test' -ModulePath $trailingPath
        #Config should land at the trimmed path, not a double-separator path
        Test-Path -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml') | Should -Be $true
    }
    It 'Should strip credentials from the project URI' {
        $tokenPath = join-path $testPath -ChildPath 'tokenProject'
        $null = new-item -ItemType Directory -Path $tokenPath -Force
        New-MFProject -ModuleName 'TokenModule' -description 'Token test' -ModulePath $tokenPath -ProjectUri 'https://org:pat123@dev.azure.com/org/project/_git/repo'
        (Import-Clixml -Path (join-path $tokenPath -ChildPath 'moduleForgeConfig.xml')).projectUri | Should -Be 'https://dev.azure.com/org/project/_git/repo'
    }
    It 'Should link the license file when LicenseUri is not passed' {
        $licensePath = join-path $testPath -ChildPath 'licenseProject'
        $null = new-item -ItemType Directory -Path $licensePath -Force
        'MIT' | Set-Content -Path (join-path $licensePath 'LICENSE')
        New-MFProject -ModuleName 'LicenseModule' -description 'License test' -ModulePath $licensePath -ProjectUri 'git@github.com:owner/repo.git'
        (Import-Clixml -Path (join-path $licensePath -ChildPath 'moduleForgeConfig.xml')).licenseUri | Should -Be 'https://github.com/owner/repo/blob/HEAD/LICENSE'
    }
    It 'Should keep a LicenseUri that is passed' {
        $passedPath = join-path $testPath -ChildPath 'licensePassed'
        $null = new-item -ItemType Directory -Path $passedPath -Force
        'MIT' | Set-Content -Path (join-path $passedPath 'LICENSE')
        New-MFProject -ModuleName 'PassedModule' -description 'License test' -ModulePath $passedPath -ProjectUri 'https://github.com/owner/repo' -LicenseUri 'https://example.com/license'
        (Import-Clixml -Path (join-path $passedPath -ChildPath 'moduleForgeConfig.xml')).licenseUri | Should -Be 'https://example.com/license'
    }
    It 'Should default startVersion to 1, so the first release is 1.0.0-prev001' {
        (Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')).startVersion | Should -Be 1
    }
    It 'Should keep a startVersion of 0, for a project starting at 0.0.0-prev001' {
        $zeroPath = join-path $testPath -ChildPath 'startZero'
        $null = new-item -ItemType Directory -Path $zeroPath -Force
        New-MFProject -ModuleName 'ZeroModule' -description 'Start version test' -ModulePath $zeroPath -StartVersion 0
        (Import-Clixml -Path (join-path $zeroPath -ChildPath 'moduleForgeConfig.xml')).startVersion | Should -Be 0
    }
    It 'Should keep a full startVersion, such as 2.3.0, for a project moving from versions it has published' {
        $fullPath = join-path $testPath -ChildPath 'startFull'
        $null = new-item -ItemType Directory -Path $fullPath -Force
        New-MFProject -ModuleName 'FullModule' -description 'Start version test' -ModulePath $fullPath -StartVersion '2.3.0' 6>$null
        (Import-Clixml -Path (join-path $fullPath -ChildPath 'moduleForgeConfig.xml')).startVersion | Should -Be '2.3.0'
    }
    It 'Should reject a startVersion that is not a major or a full version, before making anything' {
        $badPath = join-path $testPath -ChildPath 'startBad'
        $null = new-item -ItemType Directory -Path $badPath -Force
        { New-MFProject -ModuleName 'BadModule' -description 'Start version test' -ModulePath $badPath -StartVersion '1.5' } | Should -Throw '*major version*'
        join-path $badPath -ChildPath 'moduleForgeConfig.xml' | Should -Not -Exist
    }
    It 'Should reject a negative startVersion' {
        { New-MFProject -ModuleName 'NegativeModule' -description 'Start version test' -ModulePath $testPath -StartVersion -1 } | Should -Throw "*isn't a major version*"
    }
    It 'Should default testDependencies to Pester and PSScriptAnalyzer' {
        (Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')).testDependencies | Should -Be 'PesterAndScriptAnalyzer'
    }
    It 'Should default sourceProvenance to Auto, so a private repository is not named in its modules' {
        (Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')).sourceProvenance | Should -Be 'Auto'
    }
    It 'Should default preferredPublicFolder to Public, and start with source/public' {
        (Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')).preferredPublicFolder | Should -Be 'Public'
        join-path $testPath -ChildPath 'source' -AdditionalChildPath 'public' | Should -Exist
        join-path $testPath -ChildPath 'source' -AdditionalChildPath 'functions' | Should -Not -Exist
    }
    It 'Should have no function prefix unless it is given one, and refuse it with DefaultCommandPrefix' {
        $config = Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')
        $config.PSObject.Properties['functionPrefix'] | Should -Not -BeNullOrEmpty
        $config.functionPrefix | Should -Be '' -Because 'an if with no else would be saved as an empty object, which counts as set'
        $prefixPath = join-path $TestDrive -ChildPath 'prefixed'
        $null = New-Item -ItemType Directory -Path $prefixPath -Force
        { New-MFProject -ModuleName 'Prefixed' -Description 'A test' -ModulePath $prefixPath -FunctionPrefix ABC -DefaultCommandPrefix ABC } | Should -Throw 'Unable to use FunctionPrefix with DefaultCommandPrefix*'
        New-MFProject -ModuleName 'Prefixed' -Description 'A test' -ModulePath $prefixPath -FunctionPrefix ABC
        (Import-Clixml -Path (join-path $prefixPath -ChildPath 'moduleForgeConfig.xml')).functionPrefix | Should -BeExactly 'ABC'
    }
    It 'Should default preferredTestFileLocation to SideBySide' {
        (Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')).preferredTestFileLocation | Should -Be 'SideBySide'
    }
    It 'Should leave PSGallery publishing to a person by default, from public and private repositories alike' {
        $saved = Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')
        $saved.publishStableToPSGallery | Should -BeFalse
        $saved.allowPSGalleryPublishForPrivateRepo | Should -BeFalse
    }
    It 'Should leave the release tag out of an Azure DevOps release handover by default, so every release names who asked' {
        (Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')).allowAZDTagRelease | Should -BeFalse
        (Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')).pesterParallel | Should -BeFalse
    }
    It 'Should release without signing by default, with the releaseModule.yml for that' {
        $saved = Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')
        $saved.releaseBehaviour | Should -BeExactly 'NoSign'
        $saved.signPrereleases | Should -BeFalse
        #Dropped before 1.7 was released
        $saved.PSObject.Properties.Name | Should -Not -Contain 'autoSignReleases'
    }
    It 'Should save the release behaviour as the workflows spell it, and scaffold the releaseModule.yml for it' {
        $signPath = join-path $TestDrive -ChildPath 'signs'
        $null = New-Item -ItemType Directory -Path $signPath -Force
        New-MFProject -ModuleName 'Signs' -Description 'A test' -ModulePath $signPath -ReleaseBehaviour simplesign -SignPrereleases $true
        $saved = Import-Clixml -Path (join-path $signPath -ChildPath 'moduleForgeConfig.xml')
        $saved.releaseBehaviour | Should -BeExactly 'SimpleSign'
        $saved.signPrereleases | Should -BeTrue
        { New-MFProject -ModuleName 'Signs' -Description 'A test' -ModulePath $signPath -ReleaseBehaviour Other } | Should -Throw '*NoSign,SimpleSign*'
    }
    It 'Should start with the coverage runner on Linux, no other runners, and every check able to fail' {
        $saved = Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')
        $saved.pesterCoverageRunner | Should -Be 'Linux'
        #Counted, as an empty object where the list should be passes BeNullOrEmpty, and the workflows read one as a name
        @($saved.pesterAdditionalRunners).Count | Should -Be 0
        $saved.PSObject.Properties.Name | Should -Contain 'pesterAdditionalRunners'
        $saved.pesterCoverageTestsMustPass | Should -BeTrue
        $saved.pesterAdditionalMustPass | Should -BeTrue
        $saved.coverageTarget | Should -Be 75
        $saved.coverageMustPass | Should -BeTrue
        $saved.fileCoverageTarget | Should -Be 75
        $saved.fileCoverageMustPass | Should -BeTrue
        $saved.noFilesWithZeroCoverage | Should -BeFalse
        $saved.lintMustPass | Should -BeFalse
        #No value, rather than an empty list, until Project Rules are added, as nobody has chosen yet
        $saved.PSObject.Properties.Name | Should -Contain 'projectRulesMustPass'
        $saved.projectRulesMustPass | Should -BeNullOrEmpty
    }
    It 'Should let only main release by default, without a repository' {
        $saved = (Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')).limitReleasesToBranches
        $saved -is [Collections.IList] | Should -BeTrue
        @($saved) | Should -Be @('main')
    }
    It 'Should let only the repository''s default branch release, and any with @()' {
        Mock Get-MFDefaultBranch { 'trunk' }
        foreach($case in @{ Name = 'defaultBranch'; Splat = @{}; Expected = 'trunk' }, @{ Name = 'anyBranch'; Splat = @{ LimitReleasesToBranches = @() }; Expected = $null })
        {
            $path = Join-Path $TestDrive $case.Name
            $null = New-Item -ItemType Directory -Path $path -Force
            $splat = $case.Splat
            New-MFProject -ModuleName 'BranchModule' -Description 'Releases' -ModulePath $path @splat 6>$null
            (Import-Clixml -Path (Join-Path $path 'moduleForgeConfig.xml')).limitReleasesToBranches | Should -Be $case.Expected
        }
    }
    It 'Should have SecretsScan findings fail the check with -ProjectRules, and leave them advisory with @()' {
        foreach($case in @{ Name = 'secretsFail'; Splat = @{}; Expected = 'SecretsScan' }, @{ Name = 'secretsAdvice'; Splat = @{ ProjectRulesMustPass = @() }; Expected = $null }, @{ Name = 'secretsOther'; Splat = @{ ProjectRulesMustPass = 'Pitfalls' }; Expected = 'Pitfalls' })
        {
            $path = Join-Path $TestDrive $case.Name
            $null = New-Item -ItemType Directory -Path $path -Force
            $splat = $case.Splat
            New-MFProject -ModuleName 'RulesModule' -Description 'Rules' -ModulePath $path -ProjectRules @splat 6>$null 3>$null
            @((Import-Clixml -Path (Join-Path $path 'moduleForgeConfig.xml')).projectRulesMustPass | Where-Object { $_ }) | Should -Be @($case.Expected | Where-Object { $_ })
        }
    }
    It 'Should default changelogAttribution to off' {
        (Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')).changelogAttribution | Should -BeFalse
    }
    It 'Should default buildTestReleaseNotes to on' {
        (Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')).buildTestReleaseNotes | Should -BeTrue
    }
    It 'Should default the minimum PowerShell version to the current LTS' {
        (Import-Clixml -Path (join-path $testPath -ChildPath 'moduleForgeConfig.xml')).minimumPsVersion | Should -Be ([version]'7.6.0')
    }
    AfterAll{
        Set-Location $currentPath
        Remove-Item $testPath -Force -Recurse -ProgressAction SilentlyContinue
    }
}
