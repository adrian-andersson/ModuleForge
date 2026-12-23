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
        'Get-MFProjectTemplate.ps1'
    )
    $dependencies.ForEach{ . $_ }
    $context = @{
        Root = $TestDrive; ConfigFile = 'moduleForgeConfig.xml'
        NewResult = { param($Step, $Status, $Summary, $Detail) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail } }
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFPreFlightTemplateResult' {
    It 'Should pass when every template is current or changed by the project' {
        Mock Get-MFProjectTemplate { [PSCustomObject]@{ Path = 'a.yml'; Status = 'Current' }; [PSCustomObject]@{ Path = 'b.yml'; Status = 'Customised' } }
        $result = Get-MFPreFlightTemplateResult -Context $context
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -Be '1 current, 1 changed by you'
        $result.Detail | Should -Be 'b.yml: Customised'
    }

    It 'Should warn about outdated and missing templates, naming the command that updates them' {
        Mock Get-MFProjectTemplate { [PSCustomObject]@{ Path = 'a.yml'; Status = 'Outdated'; Version = '1.5.0' }; [PSCustomObject]@{ Path = 'b.yml'; Status = 'Missing' } }
        $result = Get-MFPreFlightTemplateResult -Context $context
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -Be '1 outdated, 1 missing, 0 changed by you. Update-MFProjectTemplate updates them'
        $result.Detail | Should -Be @('a.yml: Outdated (1.5.0)', 'b.yml: Missing')
    }

    It 'Should warn about a leftover .example, and say the Detail has what to do' {
        Mock Get-MFProjectTemplate { [PSCustomObject]@{ Path = 'a.yml.example'; Status = 'Leftover'; Note = 'Remove it' } }
        $result = Get-MFPreFlightTemplateResult -Context $context
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -BeLike '*1 .example left from an earlier ModuleForge. The Detail says*'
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
    }

    It 'Should fail the check, not the run, when the templates cannot be read' {
        Mock Get-MFProjectTemplate { throw 'no config' }
        $result = Get-MFPreFlightTemplateResult -Context $context
        $result.Status | Should -Be 'Failed'
        $result.Summary | Should -Be "Couldn't check the templates: no config"
    }
}
