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

    $tempCopyLocation = join-path -Path $TestDrive -ChildPath 'TempCopy'

    $privatePath = join-path $sourcePath -ChildPath 'private'

    $mockPsScriptRoot = $sourcePath

    #Create a temp folder so we don't clobber anything
    $testPath = join-path -path ([System.IO.Path]::GetTempPath()) -childPath "mfTest_azdScaffoldTest_$(New-Guid)"
    if(!(test-path $testPath)){
        new-Item -ItemType Directory -Path $testPath
    }

    Set-Location $testPath
    #A project with no settings of its own, as one from before a setting existed has
    [pscustomobject]@{ moduleName = 'ScaffoldModule' } | Export-Clixml -Path 'moduleForgeConfig.xml'
    
    #Some references to make things easier
    $azdFolder = join-path -Path $testPath -ChildPath '.azuredevops'
    $prTemplateFile = join-path $azdFolder 'pull_request_template.md'
    $pipelinesFolder = join-path $azdFolder 'pipelines'
    $pesterTestFile = join-path $pipelinesFolder 'pesterTest.yml'
    $buildandreleaseFile = join-path $pipelinesFolder 'buildAndRelease.yml'
    $projectRulesExample = join-path $pipelinesFolder 'projectRules.yml.example'
    $projectRulesActive = join-path $pipelinesFolder 'projectRules.yml'
    $projectRulesScript = join-path (join-path $testPath 'scripts') 'Invoke-MFProjectRules.ps1'


     #Load This File
     $fileName = ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
     $functionName = 'Add-MFAzureDevOpsScaffold'
    . $fileName
    #The scaffold calls Add-MFProjectScripts, so load it for the call to resolve
    . $PSCommandPath.Replace('Add-MFAzureDevOpsScaffold.Tests.ps1','Add-MFProjectScripts.ps1')
    #To tell an existing file that's ModuleForge's template from a changed one, and to keep CONVENTIONS.md up to date
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Read-MFProjectConfig.ps1'
        'Get-MFTemplateHash.ps1'
        'Get-MFTemplateStatus.ps1'
        'Get-MFTemplateUnreadSetting.ps1'
        'Update-MFConventionsBlock.ps1'
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
    )
    $dependencies.ForEach{ . $_ }


    
}

Describe 'Check Clean Environment' {
    BeforeAll {
        write-warning "PSCommandPath: $psCommandPath; scriptToLoad: $(($PSCommandPath -replace '\.tests\.ps1$','.ps1'))"
    }
    It 'Should have loaded the script directly, not from the module' {
        ($PSCommandPath -replace '\.tests\.ps1$','.ps1')|should -be $fileName
        (get-command $functionName).source |should -BeNullOrEmpty
    }
}

Describe 'Add-MFAzureDevOpsScaffold should Copy Files' {
    BeforeAll{
        Add-MFAzureDevOpsScaffold
    }
    
    It 'Should have created the .azuredevops folder' {
        get-Item $azdFolder -Force|Should -Not -BeNullOrEmpty
    }
    It 'Should have created the  PR Template' {
        get-Item $prTemplateFile|Should -Not -BeNullOrEmpty
        get-content $prTemplateFile|should -Not -BeNullOrEmpty
    }
    It 'Should add the short PR template, and not the detailed one, which Add-MFProjectWorkflow turns on' {
        ($prTemplateFile + '.example')|Should -Not -Exist
        get-content $prTemplateFile -Raw|should -Match '## Type of change'
    }
    It 'Should have created the pipelines folder '  {
        get-Item $pipelinesFolder|Should -Not -BeNullOrEmpty
    }
    It 'Should have created the pesterTest file '  {
        get-Item $pesterTestFile|Should -Not -BeNullOrEmpty
        get-content $pesterTestFile|should -Not -BeNullOrEmpty
    }
    It 'Should have created the buildandrelease file '  {
        get-Item $buildandreleaseFile|Should -Not -BeNullOrEmpty
        get-content $buildandreleaseFile|should -Not -BeNullOrEmpty
    }
    It 'Should not add the optional project rules pipeline, or its .example' {
        $projectRulesExample|Should -Not -Exist
        $projectRulesActive|Should -Not -Exist
    }
    It 'Should have added the script the project rules pipeline calls' {
        $projectRulesScript|Should -Exist
    }

}

Describe 'Add-MFAzureDevOpsScaffold adds the build test' {
    It 'Should not add the optional buildTest pipeline, or its .example' {
        (join-path $pipelinesFolder 'buildTest.yml.example')|Should -Not -Exist
        (join-path $pipelinesFolder 'buildTest.yml')|Should -Not -Exist
    }
    It 'Should have added the generic build test' {
        (join-path $testPath 'buildTest' -AdditionalChildPath 'Module.Build.Tests.ps1')|Should -Exist
    }
    It 'Should keep an edited build test when run again' {
        $buildTestFile = join-path $testPath 'buildTest' -AdditionalChildPath 'Module.Build.Tests.ps1'
        '#my own changes'|Out-File $buildTestFile -Append
        Add-MFAzureDevOpsScaffold
        get-content $buildTestFile|Should -Contain '#my own changes'
    }
}
Describe 'Add-MFAzureDevOpsScaffold Pester pipeline' {
    It 'Should not fail the test run when coverage cannot be published' {
        #Publishing coverage fails when a project's Test Plans service is off, which must not block a pull request
        $text = Get-Content -Path $pesterTestFile -Raw
        $text | Should -Match '(?s)- task: PublishCodeCoverageResults@\d+.*?continueOnError: true.*?displayName:'
    }
}

Describe 'Add-MFAzureDevOpsScaffold Azure Artifacts feeds' {
    It 'Should publish to the feed the pipeline found, so project and organization feeds both work' {
        $text = Get-Content -Path $buildandreleaseFile -Raw
        $text | Should -Match 'variable=publishFeed'
        #The release itself is in a file of its own, which the scaffold adds with it
        Get-Content -Path (join-path $pipelinesFolder 'finaliseRelease.yml') -Raw | Should -Match "publishVstsFeed: '\$\(publishFeed\)'"
    }
}

Describe 'Build and Release form matches GitHub' {
    BeforeAll {
        #The release choices, including the commented-out Stable Release ones, in the order they appear
        $optionPattern = "(?m)^\s*#?\s*- '((?:Next Prerelease|New Prerelease Series|Promote to Stable|Stable Release)[^']*)'"
        $azdText = Get-Content -Path (join-path $sourcePath 'resource' -AdditionalChildPath 'azureDevOps','pipelines','buildAndRelease.yml') -Raw
        $ghText = Get-Content -Path (join-path $sourcePath 'resource' -AdditionalChildPath 'github','workflows','buildandrelease.yml') -Raw
        $azdOptions = [regex]::Matches($azdText, $optionPattern).ForEach{ $_.Groups[1].Value }
        $ghOptions = [regex]::Matches($ghText, $optionPattern).ForEach{ $_.Groups[1].Value }
    }
    It 'Should offer the same release choices, in the same order' {
        $azdOptions.Count | Should -Be 7
        $azdOptions | Should -Be $ghOptions
    }
    It 'Should default to the same release choice' {
        $azdDefault = [regex]::Match($azdText, "(?m)^\s+default: '(Next Prerelease[^']*)'").Groups[1].Value
        $ghDefault = [regex]::Match($ghText, "(?m)^\s+default: '(Next Prerelease[^']*)'").Groups[1].Value
        $azdDefault | Should -Not -BeNullOrEmpty
        $azdDefault | Should -Be $ghDefault
        $azdOptions | Should -Contain $azdDefault
    }
    It 'Should leave the Stable Release choices commented out' {
        $azdText | Should -Not -Match "(?m)^\s*- 'Stable Release"
        $ghText | Should -Not -Match "(?m)^\s*- 'Stable Release"
    }
    It 'Should work out <Expected> from <Prefix>' -ForEach @(
        @{ Prefix = 'Next Prerelease';              Expected = 'prerelease/none' }
        @{ Prefix = 'New Prerelease Series: minor'; Expected = 'prerelease/minor' }
        @{ Prefix = 'New Prerelease Series: major'; Expected = 'prerelease/major' }
        @{ Prefix = 'Promote to Stable';            Expected = 'stable/none' }
        @{ Prefix = 'Stable Release: patch';        Expected = 'stable/patch' }
        @{ Prefix = 'Stable Release: minor';        Expected = 'stable/minor' }
        @{ Prefix = 'Stable Release: major';        Expected = 'stable/major' }
    ) {
        #The same parsing the version step does, on the option as written in the pipeline
        $option = $azdOptions | Where-Object { $_.StartsWith($Prefix) }
        $option | Should -HaveCount 1
        $choice = ($option -split '\(')[0].Trim()
        $releaseType = if($choice -match '^(Promote to Stable|Stable Release)'){ 'stable' }else{ 'prerelease' }
        $versionType = if($choice -match '\b(major|minor|patch)\b'){ $Matches[1].ToLower() }else{ 'none' }
        "$releaseType/$versionType" | Should -Be $Expected
    }
    It 'Should parse the release choice the same way on both platforms' {
        $parseLine = '$versionType = if($choice -match ''\b(major|minor|patch)\b''){ $Matches[1].ToLower() }else{ ''none'' }'
        $azdText | Should -BeLike "*$([WildcardPattern]::Escape($parseLine))*"
        $ghText | Should -BeLike "*$([WildcardPattern]::Escape($parseLine))*"
    }
    It 'Should not tag or publish on a dry run' {
        #releaseModule.yml is told it's a dry run, as SimpleSign tries out the signing in one. Its release job is what's left out
        $azdText | Should -Match '- template: releaseModule\.yml[^\n]*\r?\n  parameters:\r?\n(?:    [^\n]*\n)*    dry_run: \$\{\{ parameters\.dry_run \}\}\s*$'
        [regex]::Matches($azdText, 'template: ') | Should -HaveCount 1
        $azdText | Should -Not -Match 'Apply Version Tag|DotNetCoreCLI'
    }
}

Describe 'Add-MFAzureDevOpsScaffold run again' {
    It 'Should only warn about the files that were changed, not ones that are still ModuleForge''s templates' {
        $again = Join-Path $TestDrive 'runAgainAzureDevOps'
        $null = New-Item -ItemType Directory -Path $again
        [pscustomobject]@{ moduleName = 'ScaffoldModule' } | Export-Clixml -Path (Join-Path $again 'moduleForgeConfig.xml')
        Add-MFAzureDevOpsScaffold -ModulePath $again
        $unchanged = Add-MFAzureDevOpsScaffold -ModulePath $again -WarningAction Continue 3>&1 | Where-Object { $_ -is [Management.Automation.WarningRecord] }
        #The warning stream, as -WarningVariable misses warnings written inside a .foreach{} block. Not BuildDependencies.psd1, whose pin differs from the template on purpose, and whose warning users never see, as it's silenced
        $skipped = { param($Warnings) @($Warnings | Where-Object { "$_" -like 'Skipping*' -and "$_" -notlike '*BuildDependencies.psd1*' }) }
        (& $skipped $unchanged).Count | Should -Be 0
        '#changed' | Out-File (Join-Path $again '.azuredevops/pull_request_template.md') -Append
        $changed = Add-MFAzureDevOpsScaffold -ModulePath $again -WarningAction Continue 3>&1 | Where-Object { $_ -is [Management.Automation.WarningRecord] }
        (& $skipped $changed).Count | Should -Be 1
        "$changed" | Should -BeLike '*pull_request_template.md*'
    }
}
Describe 'Add-MFAzureDevOpsScaffold should NOT copy if files exist' {
    BeforeAll{
        $endOfFileString = "`n#### End of File Change"
        $endOfFileString|Out-File $prTemplateFile -Append
        Add-MFAzureDevOpsScaffold
    }
    
    It 'Rerunning should not remove our end of file message in the PR Template'  {
        get-Item $prTemplateFile|Should -Not -BeNullOrEmpty
        get-content $prTemplateFile|should -Not -BeNullOrEmpty
        get-content $prTemplateFile|should -Contain '#### End of File Change'
    }

}

Describe 'Add-MFAzureDevOpsScaffold should copy if files exist and -force is used' {

    BeforeAll{
        Add-MFAzureDevOpsScaffold -force
    }
    
    It 'Rerunning should not remove our end of file message in the PR Template'  {
        get-Item $prTemplateFile|Should -Not -BeNullOrEmpty
        get-content $prTemplateFile|should -Not -BeNullOrEmpty
        get-content $prTemplateFile|should -Not  -Contain '#### End of File Change'
    }

}

Describe 'Add-MFAzureDevOpsScaffold adds the Release Handover' {
    BeforeAll{
        #A project of its own for each test, with the config the scaffold reads
        $newHandoverProject = {
            param([string]$Name)
            $path = Join-Path $TestDrive $Name
            $null = New-Item -ItemType Directory -Path (Join-Path $path '.azuredevops' -AdditionalChildPath 'pipelines') -Force
            [pscustomobject]@{ moduleName = 'ScaffoldModule' } | Export-Clixml -Path (Join-Path $path 'moduleForgeConfig.xml')
            $path
        }
        $handoverTemplate = Join-Path $sourcePath 'resource' -AdditionalChildPath 'azureDevOps','pipelines','releaseHandover.yml.example'
    }
    It 'Should add it in a project''s first scaffold, as ModuleForge''s template, and say what it still needs' {
        $path = & $newHandoverProject 'handoverFirst'
        Add-MFAzureDevOpsScaffold -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        $handover = Join-Path $path '.azuredevops' -AdditionalChildPath 'pipelines','releaseHandover.yml'
        $handover | Should -Exist
        "$handover.example" | Should -Not -Exist
        Get-MFTemplateHash -Path $handover | Should -Be (Get-MFTemplateHash -Path $handoverTemplate)
        @($warned).Where({ "$_".Contains('The Release Handover pipeline, releaseHandover.yml, is there too') -and "$_".Contains('It does nothing until it has a pipeline') }) | Should -HaveCount 1
    }
    It 'Should leave a project that has Build and Release as it is, so one that went without it isn''t given it again' {
        $path = & $newHandoverProject 'handoverAgain'
        Add-MFAzureDevOpsScaffold -ModulePath $path
        $handover = Join-Path $path '.azuredevops' -AdditionalChildPath 'pipelines','releaseHandover.yml'
        Remove-Item -LiteralPath $handover
        Add-MFAzureDevOpsScaffold -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        $handover | Should -Not -Exist
        @($warned).Where({ "$_".Contains('Release Handover') }) | Should -BeNullOrEmpty
        Add-MFAzureDevOpsScaffold -ModulePath $path -Force -WarningAction SilentlyContinue
        $handover | Should -Not -Exist
    }
    It 'Should keep a releaseHandover.yml the project already has, and not say it added one' {
        $path = & $newHandoverProject 'handoverOwn'
        $handover = Join-Path $path '.azuredevops' -AdditionalChildPath 'pipelines','releaseHandover.yml'
        Set-Content -LiteralPath $handover -Value 'trigger: none'
        Add-MFAzureDevOpsScaffold -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        Get-Content -LiteralPath $handover | Should -Be 'trigger: none'
        @($warned).Where({ "$_".Contains('The Release Handover pipeline') }) | Should -BeNullOrEmpty
    }
}

AfterAll{
    Remove-Variable mockPsScriptRoot -ErrorAction Ignore
    Set-Location $currentPath
    remove-Item $testPath -Force -Recurse -ProgressAction SilentlyContinue
}

Describe 'Add-MFAzureDevOpsScaffold for a project that signs its releases' {
    BeforeEach{
        $signPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $signPath
        [pscustomobject]@{ moduleName = 'SignModule'; releaseBehaviour = 'SimpleSign' } | Export-Clixml -Path (Join-Path $signPath 'moduleForgeConfig.xml')
        $release = Join-Path $signPath '.azuredevops/pipelines/releaseModule.yml'
        $template = Join-Path $sourcePath 'resource/azureDevOps/pipelines/releaseModule.simpleSign.yml.example'
    }

    It 'Should add the releaseModule.yml for SimpleSign, with the scripts it runs, and say the certificate is needed' {
        #The warning stream, as -WarningVariable misses warnings written inside a .foreach{} block
        $warned = Add-MFAzureDevOpsScaffold -modulePath $signPath -WarningAction Continue 3>&1
        Get-MFTemplateHash -Path $release | Should -Be (Get-MFTemplateHash -Path $template)
        @(Get-ChildItem -Path (Split-Path $release -Parent) -Filter 'releaseModule*') | Should -HaveCount 1
        Join-Path $signPath 'scripts/signing/Invoke-MFPackageSigning.ps1' | Should -Exist
        "$warned" | Should -BeLike '*needs the signing certificate before*'
    }

    It 'Should keep a changed one, and replace it with -Force' {
        $null = New-Item -ItemType Directory -Path (Split-Path $release -Parent) -Force
        Set-Content -LiteralPath $release -Value '#ours'
        Add-MFAzureDevOpsScaffold -modulePath $signPath -WarningAction SilentlyContinue
        Get-Content -LiteralPath $release | Should -Be '#ours'
        Add-MFAzureDevOpsScaffold -modulePath $signPath -force -WarningAction SilentlyContinue
        Get-MFTemplateHash -Path $release | Should -Be (Get-MFTemplateHash -Path $template)
    }

    It 'Should add the plain one, and no signing scripts, for any other project' {
        [pscustomobject]@{ moduleName = 'SignModule' } | Export-Clixml -Path (Join-Path $signPath 'moduleForgeConfig.xml')
        $warned = Add-MFAzureDevOpsScaffold -modulePath $signPath -WarningAction Continue 3>&1
        Get-Content -LiteralPath $release | Should -Contain '# ReleaseBehaviour: NoSign'
        Join-Path $signPath 'scripts/signing' | Should -Not -Exist
        "$warned" | Should -Not -BeLike '*certificate*'
    }
}
