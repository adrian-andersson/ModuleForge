[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightTemplateResult'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls, which the tests mock
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFIgnoredOutput.ps1'
        'Get-MFProjectTemplate.ps1'
        'Read-MFProjectConfig.ps1'
        'Get-MFDefaultBranch.ps1'
        'Get-MFProjectFacts.ps1'
        'New-MFProject.ps1'
        'Compare-MFProjectDefault.ps1'
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
        'Get-MFMovedScript.ps1'
        'Get-MFOwnScript.ps1'
    )
    $dependencies.ForEach{ . $_ }
    $context = @{
        Root = $TestDrive; ConfigFile = 'moduleForgeConfig.xml'
        NewResult = { param($Step, $Status, $Summary, $Detail, $Suggestion) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail; Suggestion = $Suggestion } }
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFPreFlightTemplateResult' {
    BeforeAll{
        Mock Get-MFTemplateCatalog { [PSCustomObject]@{ ProjectPath = 'scripts/A.ps1' } }
        Mock Get-MFWorkflowScript { [PSCustomObject]@{ Path = 'scripts/A.ps1'; UsedBy = 'a.yml'; Exists = $true } }
        Mock Get-MFProjectFacts { [PSCustomObject]@{ ModuleName = 'Thing' } }
        Mock Get-MFDefaultBranch { 'main' }
        Mock Compare-MFProjectDefault {}
    }

    It 'Should name the settings nobody has set that check less than in a new project, leaving the status and the ones that are set alone' {
        Mock Get-MFProjectTemplate { [PSCustomObject]@{ Path = 'a.yml'; Status = 'Current' } }
        Mock Compare-MFProjectDefault { [PSCustomObject]@{ Setting = 'CoverageMustPass'; Chosen = $false }; [PSCustomObject]@{ Setting = 'FileCoverageMustPass'; Chosen = $false }; [PSCustomObject]@{ Setting = 'CoverageTarget'; Chosen = $true } }
        $result = Get-MFPreFlightTemplateResult -Context $context
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -Be '1 current, 0 changed by you. 2 settings not set here check less than in a new project: CoverageMustPass, FileCoverageMustPass. (Get-MFProject).DefaultDifferences has what each would change to'
    }

    It 'Should warn about a script a workflow calls that isn''t there, naming both' {
        Mock Get-MFProjectTemplate { [PSCustomObject]@{ Path = 'a.yml'; Status = 'Current' } }
        Mock Get-MFWorkflowScript { [PSCustomObject]@{ Path = 'scripts/Own.ps1'; UsedBy = '.github/workflows/a.yml'; Exists = $false } }
        $result = Get-MFPreFlightTemplateResult -Context $context
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -Be '1 current, 0 changed by you. 1 script a workflow calls isn''t there. The Detail names each'
        $result.Detail | Should -Be 'scripts/Own.ps1: not there, and .github/workflows/a.yml calls it'
    }

    It 'Should count one of ModuleForge''s own once, as missing, and say what calls it' {
        Mock Get-MFProjectTemplate { [PSCustomObject]@{ Path = 'scripts/A.ps1'; Status = 'Missing' }; [PSCustomObject]@{ Path = 'scripts/B.ps1'; Status = 'Missing' } }
        Mock Get-MFWorkflowScript { [PSCustomObject]@{ Path = 'scripts/A.ps1'; UsedBy = '.github/workflows/a.yml'; Exists = $false } }
        $result = Get-MFPreFlightTemplateResult -Context $context
        $result.Summary | Should -Be '0 outdated, 2 missing (1 called by a workflow), 0 changed by you. Update-MFProjectTemplate updates them'
        $result.Detail | Should -Be @('scripts/A.ps1: Missing. .github/workflows/a.yml calls it', 'scripts/B.ps1: Missing')
    }

    It 'Should pass when every template is current or changed by the project' {
        Mock Get-MFProjectTemplate { [PSCustomObject]@{ Path = 'a.yml'; Status = 'Current' }; [PSCustomObject]@{ Path = 'b.yml'; Status = 'Customised' } }
        $result = Get-MFPreFlightTemplateResult -Context $context
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -Be '1 current, 1 changed by you'
        $result.Detail | Should -Be 'b.yml: Customised'
        $result.Suggestion | Should -BeNullOrEmpty
    }

    It 'Should warn about a .new file still there, and say the Detail has what to do' {
        Mock Get-MFProjectTemplate { [PSCustomObject]@{ Path = 'a.yml'; Status = 'Customised' }; [PSCustomObject]@{ Path = 'a.yml.new'; Status = 'Merge'; Note = 'Bring across what you need to a.yml, then delete it' } }
        $result = Get-MFPreFlightTemplateResult -Context $context
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -Be '0 current, 1 changed by you, 1 .new to bring across and delete. The Detail says what to do with each'
        $result.Detail | Should -Contain 'a.yml.new: Merge. Bring across what you need to a.yml, then delete it'
    }

    It 'Should warn about outdated and missing templates, naming the command that updates them' {
        Mock Get-MFProjectTemplate { [PSCustomObject]@{ Path = 'a.yml'; Status = 'Outdated'; Version = '1.5.0' }; [PSCustomObject]@{ Path = 'b.yml'; Status = 'Missing' } }
        $result = Get-MFPreFlightTemplateResult -Context $context
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -Be '1 outdated, 1 missing, 0 changed by you. Update-MFProjectTemplate updates them'
        $result.Detail | Should -Be @('a.yml: Outdated (1.5.0)', 'b.yml: Missing')
        $result.Suggestion | Should -Be 'Update-MFProjectTemplate'
    }

    It 'Should warn about a leftover .example, and say the Detail has what to do' {
        Mock Get-MFProjectTemplate { [PSCustomObject]@{ Path = 'a.yml.example'; Status = 'Leftover'; Note = 'Remove it' } }
        $result = Get-MFPreFlightTemplateResult -Context $context
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -BeLike '*1 left from an earlier ModuleForge. The Detail says*'
    }

    It 'Should warn when a workflow the project changed doesn''t read a setting it sets' {
        Mock Get-MFProjectTemplate {
            [PSCustomObject]@{ Path = 'a.yml'; Status = 'Current'; Note = $null }
            [PSCustomObject]@{ Path = 'b.yml'; Status = 'Customised'; Note = "Doesn't read coverageMustPass" }
            [PSCustomObject]@{ Path = 'c.yml'; Status = 'Customised'; Note = $null }
        }
        $result = Get-MFPreFlightTemplateResult -Context $context
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -Be '1 current, 2 changed by you, 1 of them not reading a setting this project sets. The Detail names each'
        $result.Detail | Should -Be @("b.yml: Customised. Doesn't read coverageMustPass", 'c.yml: Customised')
        $result.Suggestion | Should -Be 'Update-MFProjectTemplate -WriteNew'
    }

    It 'Should fail the check, not the run, when the templates cannot be read' {
        Mock Get-MFProjectTemplate { throw 'no config' }
        $result = Get-MFPreFlightTemplateResult -Context $context
        $result.Status | Should -Be 'Failed'
        $result.Summary | Should -Be "Couldn't check the templates: no config"
    }
}
