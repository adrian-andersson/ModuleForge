[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'ConvertTo-MFTemplateProjectPath'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'ConvertTo-MFTemplateProjectPath' {
    It 'Should map <ResourcePath> to <ProjectPath>' -ForEach @(
        @{ ResourcePath = 'github/workflows/pesterTest.yml'; ProjectPath = '.github/workflows/pesterTest.yml'; Optional = $false }
        @{ ResourcePath = 'github/workflows/buildTest.yml.example'; ProjectPath = '.github/workflows/buildTest.yml'; Optional = $true }
        @{ ResourcePath = 'github/PULL_REQUEST_TEMPLATE.md'; ProjectPath = '.github/PULL_REQUEST_TEMPLATE.md'; Optional = $false }
        @{ ResourcePath = 'azureDevOps/pipelines/buildAndRelease.yml'; ProjectPath = '.azuredevops/pipelines/buildAndRelease.yml'; Optional = $false }
        @{ ResourcePath = 'scripts/Invoke-MFPester.ps1'; ProjectPath = 'scripts/Invoke-MFPester.ps1'; Optional = $false }
        @{ ResourcePath = 'buildTest/Module.Build.Tests.ps1.template'; ProjectPath = 'buildTest/Module.Build.Tests.ps1'; Optional = $false }
        @{ ResourcePath = 'projectRules/rules/SecretsScan/SecretsScan.psm1'; ProjectPath = 'PSScriptAnalyzer/rules/SecretsScan/SecretsScan.psm1'; Optional = $false }
        @{ ResourcePath = 'projectRules\clm.psd1'; ProjectPath = 'PSScriptAnalyzer/clm.psd1'; Optional = $false }
    ) {
        $result = ConvertTo-MFTemplateProjectPath -ResourcePath $ResourcePath
        $result.ProjectPath | Should -BeExactly $ProjectPath
        $result.Optional | Should -Be $Optional
    }

    It 'Should map <ResourcePath> to releaseModule.yml, for the behaviour <Variant>' -ForEach @(
        @{ ResourcePath = 'github/workflows/releaseModule.yml'; ProjectPath = '.github/workflows/releaseModule.yml'; Variant = $null; Optional = $false }
        @{ ResourcePath = 'github/workflows/releaseModule.simpleSign.yml.example'; ProjectPath = '.github/workflows/releaseModule.yml'; Variant = 'SimpleSign'; Optional = $true }
        @{ ResourcePath = 'azureDevOps/pipelines/releaseModule.simpleSign.yml.example'; ProjectPath = '.azuredevops/pipelines/releaseModule.yml'; Variant = 'SimpleSign'; Optional = $true }
    ) {
        $result = ConvertTo-MFTemplateProjectPath -ResourcePath $ResourcePath
        $result.ProjectPath | Should -BeExactly $ProjectPath
        $result.Variant | Should -BeExactly $Variant
        $result.Optional | Should -Be $Optional
    }

    It 'Should give nothing for a resource that isn''t copied into projects, <_>' -ForEach @(
        'newFunction/Function.ps1.txt'
        'projectRoot/BuildDependencies.psd1'
        'scriptBlocks/Get-MFFolderItemDetails.scriptblock.ps1'
        'templateHistory.psd1'
        'GitHub/workflows/pesterTest.yml'
    ) {
        ConvertTo-MFTemplateProjectPath -ResourcePath $_ | Should -BeNullOrEmpty
    }

    It 'Should give the same path for a template that was renamed to .example, so its history carries on' {
        (ConvertTo-MFTemplateProjectPath -ResourcePath 'github/workflows/buildTest.yml').ProjectPath |
            Should -Be (ConvertTo-MFTemplateProjectPath -ResourcePath 'github/workflows/buildTest.yml.example').ProjectPath
    }
}
