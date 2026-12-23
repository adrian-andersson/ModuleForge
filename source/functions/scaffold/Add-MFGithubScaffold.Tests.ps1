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
    $testPath = join-path -path ([System.IO.Path]::GetTempPath()) -childPath "mfTest_gitScaffoldTest_$(New-Guid)"
    if(!(test-path $testPath)){
        new-Item -ItemType Directory -Path $testPath
    }

    Set-Location $testPath
    #Our function checks for a moduleForgeConfig, but doesn't check the contents
    #Creating an empty file should suffice
    new-Item -ItemType File -Name 'moduleForgeConfig.xml'
    
    #Some references to make things easier
    $githubFolder = join-path -Path $testPath -ChildPath '.github'
    $prTemplateFile = join-path $githubFolder 'PULL_REQUEST_TEMPLATE.md'
    $workflowsFolder = join-path $githubFolder 'workflows'
    $pesterTestFile = join-path $workflowsFolder 'pesterTest.yml'
    $buildandreleaseFile = join-path $workflowsFolder 'buildandrelease.yml'
    $projectRulesExample = join-path $workflowsFolder 'projectRules.yml.example'
    $projectRulesActive = join-path $workflowsFolder 'projectRules.yml'
    $projectRulesScript = join-path (join-path $testPath 'scripts') 'Invoke-MFProjectRules.ps1'


     #Load This File
     $fileName = ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
     $functionName = 'Add-MFGithubScaffold'
    . $fileName
    #The scaffold calls Add-MFProjectScripts, so load it for the call to resolve
    . $PSCommandPath.Replace('Add-MFGithubScaffold.Tests.ps1','Add-MFProjectScripts.ps1')
    #To tell an existing file that's ModuleForge's template from a changed one, and to keep CONVENTIONS.md up to date
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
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

Describe 'Add-MFGithubScaffold should Copy Files' {
    BeforeAll{
        Add-MFGithubScaffold
    }
    It 'Should have created the .github folder' {
        get-Item $githubFolder -force|Should -Not -BeNullOrEmpty
    }
    It 'Should have created the  PR Template' {
        get-Item $prTemplateFile|Should -Not -BeNullOrEmpty
        get-content $prTemplateFile|should -Not -BeNullOrEmpty
    }
    It 'Should add the short PR template, and not the detailed one, which Add-MFProjectWorkflow turns on' {
        ($prTemplateFile + '.example')|Should -Not -Exist
        get-content $prTemplateFile -Raw|should -Match '## Type of change'
    }
    It 'Should have created the workflows folder '  {
        get-Item $workflowsFolder|Should -Not -BeNullOrEmpty
    }
    It 'Should have created the pesterTest file '  {
        get-Item $pesterTestFile|Should -Not -BeNullOrEmpty
        get-content $pesterTestFile|should -Not -BeNullOrEmpty
    }
    It 'Should have created the buildandrelease file '  {
        get-Item $buildandreleaseFile|Should -Not -BeNullOrEmpty
        get-content $buildandreleaseFile|should -Not -BeNullOrEmpty
    }
    It 'Should not add the optional project rules workflow, or its .example' {
        $projectRulesExample|Should -Not -Exist
        $projectRulesActive|Should -Not -Exist
    }
    It 'Should have added the script the project rules workflow calls' {
        $projectRulesScript|Should -Exist
    }

}

Describe 'Add-MFGithubScaffold adds the build test' {
    It 'Should not add the optional buildTest workflow, or its .example' {
        (join-path $workflowsFolder 'buildTest.yml.example')|Should -Not -Exist
        (join-path $workflowsFolder 'buildTest.yml')|Should -Not -Exist
    }
    It 'Should have added the generic build test' {
        (join-path $testPath 'buildTest' -AdditionalChildPath 'Module.Build.Tests.ps1')|Should -Exist
    }
    It 'Should keep an edited build test when run again' {
        $buildTestFile = join-path $testPath 'buildTest' -AdditionalChildPath 'Module.Build.Tests.ps1'
        '#my own changes'|Out-File $buildTestFile -Append
        Add-MFGithubScaffold
        get-content $buildTestFile|Should -Contain '#my own changes'
    }
}
Describe 'Add-MFGithubScaffold run again' {
    It 'Should only warn about the files that were changed, not ones that are still ModuleForge''s templates' {
        $again = Join-Path $TestDrive 'runAgainGithub'
        $null = New-Item -ItemType Directory -Path $again
        $null = New-Item -ItemType File -Path (Join-Path $again 'moduleForgeConfig.xml')
        Add-MFGithubScaffold -ModulePath $again
        $unchanged = Add-MFGithubScaffold -ModulePath $again -WarningAction Continue 3>&1 | Where-Object { $_ -is [Management.Automation.WarningRecord] }
        #The welcome points to protecting the main branch, and no longer to secrets, which the core workflows don't need
        "$unchanged".Contains('#protect-the-main-branch') | Should -BeTrue
        "$unchanged".Contains('secrets') | Should -BeFalse
        #The warning stream, as -WarningVariable misses warnings written inside a .foreach{} block. Not BuildDependencies.psd1, whose pin differs from the template on purpose, and whose warning users never see, as it's silenced
        $skipped = { param($Warnings) @($Warnings | Where-Object { "$_" -like 'Skipping*' -and "$_" -notlike '*BuildDependencies.psd1*' }) }
        (& $skipped $unchanged).Count | Should -Be 0
        '#changed' | Out-File (Join-Path $again '.github/PULL_REQUEST_TEMPLATE.md') -Append
        $changed = Add-MFGithubScaffold -ModulePath $again -WarningAction Continue 3>&1 | Where-Object { $_ -is [Management.Automation.WarningRecord] }
        (& $skipped $changed).Count | Should -Be 1
        "$changed" | Should -BeLike '*PULL_REQUEST_TEMPLATE.md*'
    }
}
Describe 'Add-MFGithubScaffold should NOT copy if files exist' {
    BeforeAll{
        $endOfFileString = "`n#### End of File Change"
        $endOfFileString|Out-File $prTemplateFile -Append
        Add-MFGithubScaffold
    }
    
    It 'Rerunning should not remove our end of file message in the PR Template'  {
        get-Item $prTemplateFile|Should -Not -BeNullOrEmpty
        get-content $prTemplateFile|should -Not -BeNullOrEmpty
        get-content $prTemplateFile|should -Contain '#### End of File Change'
    }

}

Describe 'Add-MFGithubScaffold should copy if files exist and -force is used' {

    BeforeAll{
        Add-MFGithubScaffold -force
    }
    
    It 'Rerunning should not remove our end of file message in the PR Template'  {
        get-Item $prTemplateFile|Should -Not -BeNullOrEmpty
        get-content $prTemplateFile|should -Not -BeNullOrEmpty
        get-content $prTemplateFile|should -Not  -Contain '#### End of File Change'
    }

}

Describe 'Add-MFGithubScaffold turns on the Release Handover' {
    BeforeAll{
        #A project of its own for each test, with the empty config the scaffold checks for
        $newHandoverProject = {
            param([string]$Name)
            $path = Join-Path $TestDrive $Name
            $null = New-Item -ItemType Directory -Path (Join-Path $path '.github' -AdditionalChildPath 'workflows') -Force
            $null = New-Item -ItemType File -Path (Join-Path $path 'moduleForgeConfig.xml')
            $path
        }
        $handoverTemplate = Join-Path $sourcePath 'resource' -AdditionalChildPath 'github','workflows','releaseHandover.yml.example'
    }
    It 'Should turn it on in a project''s first scaffold, as ModuleForge''s template, and say so' {
        $path = & $newHandoverProject 'handoverFirst'
        Add-MFGithubScaffold -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        $handover = Join-Path $path '.github' -AdditionalChildPath 'workflows','releaseHandover.yml'
        $handover | Should -Exist
        "$handover.example" | Should -Not -Exist
        Get-MFTemplateHash -Path $handover | Should -Be (Get-MFTemplateHash -Path $handoverTemplate)
        @($warned).Where({ "$_".Contains('The Release Handover is turned on') -and "$_".Contains('delete .github/workflows/releaseHandover.yml') }) | Should -HaveCount 1
    }
    It 'Should leave a project that has Build and Release as it is, so one that went without it isn''t given it again' {
        $path = & $newHandoverProject 'handoverAgain'
        Add-MFGithubScaffold -ModulePath $path
        $handover = Join-Path $path '.github' -AdditionalChildPath 'workflows','releaseHandover.yml'
        Remove-Item -LiteralPath $handover
        Add-MFGithubScaffold -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        $handover | Should -Not -Exist
        @($warned).Where({ "$_".Contains('Release Handover') }) | Should -BeNullOrEmpty
        Add-MFGithubScaffold -ModulePath $path -Force -WarningAction SilentlyContinue
        $handover | Should -Not -Exist
    }
    It 'Should keep a releaseHandover.yml the project already has, and not say it turned one on' {
        $path = & $newHandoverProject 'handoverOwn'
        $handover = Join-Path $path '.github' -AdditionalChildPath 'workflows','releaseHandover.yml'
        Set-Content -LiteralPath $handover -Value 'name: Our own handover'
        Add-MFGithubScaffold -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        Get-Content -LiteralPath $handover | Should -Be 'name: Our own handover'
        @($warned).Where({ "$_".Contains('The Release Handover is turned on') }) | Should -BeNullOrEmpty
    }
}

AfterAll{
    Remove-Variable mockPsScriptRoot -ErrorAction Ignore
    Set-Location $currentPath
    remove-Item $testPath -Force -Recurse -ProgressAction SilentlyContinue
}
