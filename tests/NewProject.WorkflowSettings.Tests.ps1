# NOTE: This lives in the dedicated /tests folder as what it checks is the handover between New-MFProject and the
# workflows: that the settings it saves are ones the workflows it writes can read. The other tests check each half with
# settings written by hand, which is how 1.6.0 shipped a project whose Pester workflow stopped on its own settings.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    $platforms = @(
        @{ Name = 'GitHub'; Folder = '.github/workflows' }
        @{ Name = 'Azure DevOps'; Folder = '.azuredevops/pipelines' }
    )
}

BeforeAll{
    $WarningPreference = 'SilentlyContinue'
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
        'Update-MFConventionsBlock.ps1'
        'New-MFProject.ps1'
        'Compare-MFProjectDefault.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
        'Get-MFMovedScript.ps1'
        'Get-MFOwnScript.ps1'
    )
    $dependencies.ForEach{ . $_ }
    #The scaffold commands read their templates from source/resource when not running from the module
    $mockPsScriptRoot = $sourcePath

    #A project as a new user makes one, with every setting left at its default. Its settings aren't touched after this
    $project = Join-Path $TestDrive 'Handover'
    $null = New-Item -ItemType Directory -Path $project
    New-MFProject -ModuleName 'Handover' -Description 'A project with the default settings' -ModulePath $project -Scaffold GitHub,AzureDevOps -ProjectRules 6>$null

    #What a workflow in the project makes of its settings: its lines between #BEGIN Name and #END Name, run from the
    #project's folder as the step does, giving the variable they set
    $readSettings = {
        param([string]$Workflow, [string]$Name, [string]$Variable)
        $path = Join-Path $project $Workflow
        $lines = @(Get-Content -LiteralPath $path -ErrorAction Stop)
        $start = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq "#BEGIN $Name" })
        $end = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq "#END $Name" })
        if($start -lt 0 -or $end -lt $start){ throw "No #BEGIN $Name and #END $Name in $path" }
        Push-Location -LiteralPath $project
        try{ . ([scriptblock]::Create($lines[$start..$end] -join "`n")); Get-Variable -Name $Variable -ValueOnly }finally{ Pop-Location }
    }
}

Describe 'The <Name> workflows of a new project, reading the settings it was made with' -ForEach $platforms {
    It 'Should run the tests on Linux alone, with coverage that must reach 75%' {
        $settings = & $readSettings "$Folder/pesterTest.yml" 'test settings' 'settings'
        $settings.runners | Should -Be 'Linux'
        $settings.coverageOS | Should -Be 'Linux'
        $settings.additionalOS | Should -BeExactly ''
        $settings.coverageTarget | Should -Be 75
        $settings.coverageMustPass | Should -Be 'true'
    }

    It 'Should leave lint findings advisory' {
        & $readSettings "$Folder/scriptAnalyzerLintReport.yml" 'lint setting' 'lintMustPass' | Should -Be 'false'
    }

    It 'Should have SecretsScan''s findings fail the check, and no other set''s' {
        & $readSettings "$Folder/projectRules.yml" 'project rules setting' 'mustPass' | Should -BeExactly 'SecretsScan'
    }
}

Describe 'A new project''s settings, compared with a new project''s defaults' {
    It 'Should show no differences' {
        $facts = Get-MFProjectFacts -ModulePath $project -Catalog @(Get-MFTemplateCatalog -ResourceFolder (Join-Path $sourcePath 'resource'))
        Compare-MFProjectDefault -Facts $facts -ConfigPath (Join-Path $project 'moduleForgeConfig.xml') -DefaultBranch 'main' | Should -BeNullOrEmpty
    }
}
