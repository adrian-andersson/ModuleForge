[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $mockPsScriptRoot = $sourcePath

    #Load This File
    $fileName = ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $functionName = 'Remove-MFProjectRules'
    . $fileName
    #Add-MFProjectRules makes each test project's rule sets, and Update-MFProject changes projectRulesMustPass
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Read-MFProjectConfig.ps1'
        'Save-MFProjectConfig.ps1'
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateHash.ps1'
        'Get-MFTemplateStatus.ps1'
        'Get-MFTemplateUnreadSetting.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFProjectPlatform.ps1'
        'Get-MFIgnoredOutput.ps1'
        'Get-MFProjectTemplate.ps1'
        'Get-MFCheckSetting.ps1'
        'Update-MFConventionsBlock.ps1'
        'Add-MFProjectScripts.ps1'
        'Add-MFBuildDependency.ps1'
        'Add-MFProjectWorkflow.ps1'
        'Add-MFProjectRules.ps1'
        'ConvertTo-MFStartVersion.ps1'
        'ConvertTo-MFSafeUri.ps1'
        'Test-MFModuleName.ps1'
        'Get-MFLicenseUri.ps1'
        'Update-MFProject.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
        'Get-MFMovedScript.ps1'
        'Get-MFOwnScript.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #A project with a config and the rule sets named, as Add-MFProjectRules adds them
    $newRulesProject = {
        param([string[]]$RuleSet, [string[]]$MustPass = @())
        $path = Join-Path $TestDrive ([guid]::NewGuid().Guid.Substring(0,8))
        $null = New-Item -ItemType Directory -Path $path
        [PSCustomObject]@{ moduleName = 'RulesTest'; projectRulesMustPass = $MustPass } | Export-Clixml -Path (Join-Path $path 'moduleForgeConfig.xml')
        Add-MFProjectRules -ModulePath $path -RuleSet $RuleSet
        $path
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the script directly, not from the module' {
        ($PSCommandPath -replace '\.tests\.ps1$','.ps1')|should -be $fileName
        (get-command $functionName).source |should -BeNullOrEmpty
    }
}

Describe 'Remove-MFProjectRules' {
    It 'Should remove an unchanged rule set''s folder, and leave the others' {
        $path = & $newRulesProject -RuleSet Modernize, DynamicCode, Verbosity
        $result = Remove-MFProjectRules -ModulePath $path -RuleSet Modernize, DynamicCode
        $result.RuleSet | Should -Be @('Modernize', 'DynamicCode')
        $result.Removed | Should -Be @($true, $true)
        $result[0].Paths | Should -Be 'PSScriptAnalyzer/rules/Modernize'
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Modernize') | Should -BeFalse
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/DynamicCode') | Should -BeFalse
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Verbosity/Verbosity.psm1') | Should -BeTrue
    }

    It 'Should remove a settings file set, and a set from testRules, by name in any case' {
        $path = & $newRulesProject -RuleSet CLM, PesterIntegrity, Verbosity
        $result = Remove-MFProjectRules -ModulePath $path -RuleSet clm, pesterintegrity
        $result.Paths | Should -Be @('PSScriptAnalyzer/clm.psd1', 'PSScriptAnalyzer/testRules/PesterIntegrity')
        Test-Path (Join-Path $path 'PSScriptAnalyzer/clm.psd1') | Should -BeFalse
        Test-Path (Join-Path $path 'PSScriptAnalyzer/testRules/PesterIntegrity') | Should -BeFalse
    }

    It 'Should remove nothing with -WhatIf' {
        $path = & $newRulesProject -RuleSet Modernize, Verbosity
        $result = Remove-MFProjectRules -ModulePath $path -RuleSet Modernize -WhatIf
        $result | Should -BeNullOrEmpty
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Modernize/Modernize.psm1') | Should -BeTrue
    }

    It 'Should leave alone a set whose file has been changed, saying why, unless -Force' {
        $path = & $newRulesProject -RuleSet Modernize, Verbosity
        Add-Content -LiteralPath (Join-Path $path 'PSScriptAnalyzer/rules/Modernize/Modernize.psm1') -Value '#A local change'
        $result = Remove-MFProjectRules -ModulePath $path -RuleSet Modernize -WarningVariable warnings
        $result.Removed | Should -BeFalse
        $result.Reason | Should -BeLike '*PSScriptAnalyzer/rules/Modernize/Modernize.psm1, which has been changed*'
        $warnings | Should -HaveCount 1
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Modernize/Modernize.psm1') | Should -BeTrue

        (Remove-MFProjectRules -ModulePath $path -RuleSet Modernize -Force).Removed | Should -BeTrue
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Modernize') | Should -BeFalse
    }

    It 'Should leave alone a set whose folder holds a file ModuleForge didn''t put there' {
        $path = & $newRulesProject -RuleSet Modernize, Verbosity
        Set-Content -LiteralPath (Join-Path $path 'PSScriptAnalyzer/rules/Modernize/Extra.psm1') -Value 'function Measure-Extra {}'
        $result = Remove-MFProjectRules -ModulePath $path -RuleSet Modernize
        $result.Removed | Should -BeFalse
        $result.Reason | Should -BeLike "*PSScriptAnalyzer/rules/Modernize/Extra.psm1, which ModuleForge didn't put there*"
    }

    It 'Should take a copy from an earlier ModuleForge release as ModuleForge''s' {
        $path = & $newRulesProject -RuleSet Modernize, Verbosity
        Add-Content -LiteralPath (Join-Path $path 'PSScriptAnalyzer/rules/Modernize/Modernize.psm1') -Value '#As an earlier release wrote it'
        $realTemplates = Get-Command Get-MFProjectTemplate -CommandType Function
        Mock Get-MFProjectTemplate {
            & $realTemplates -ModulePath $ModulePath -ConfigFile $ConfigFile | ForEach-Object { if($_.Path -like '*Modernize*'){ $_.Status = 'Outdated' }; $_ }
        }
        (Remove-MFProjectRules -ModulePath $path -RuleSet Modernize).Removed | Should -BeTrue
    }

    It 'Should leave alone a set ModuleForge doesn''t ship, unless -Force' {
        $path = & $newRulesProject -RuleSet Verbosity
        $custom = Join-Path $path 'PSScriptAnalyzer/rules/HouseStyle'
        $null = New-Item -ItemType Directory -Path $custom
        Set-Content -LiteralPath (Join-Path $custom 'HouseStyle.psm1') -Value 'function Measure-HouseStyle {}'
        $result = Remove-MFProjectRules -ModulePath $path -RuleSet HouseStyle
        $result.Removed | Should -BeFalse
        $result.Reason | Should -BeLike "HouseStyle isn't one of ModuleForge's rule sets*"
        (Remove-MFProjectRules -ModulePath $path -RuleSet HouseStyle -Force).Removed | Should -BeTrue
        Test-Path $custom | Should -BeFalse
    }

    It 'Should say when there''s no set by that name' {
        $path = & $newRulesProject -RuleSet Verbosity
        $result = Remove-MFProjectRules -ModulePath $path -RuleSet HouseStyle
        $result.Removed | Should -BeFalse
        $result.Reason | Should -Be "There's no rule set named HouseStyle in PSScriptAnalyzer, so there's nothing to remove"
        (Import-Clixml (Join-Path $path 'moduleForgeConfig.xml')).removedProjectRules | Should -BeNullOrEmpty
    }

    It 'Should record each of ModuleForge''s sets it removes, so Add-MFProjectRules leaves them out and says so' {
        $path = & $newRulesProject -RuleSet Modernize, DynamicCode, Verbosity
        $null = Remove-MFProjectRules -ModulePath $path -RuleSet verbosity
        $null = Remove-MFProjectRules -ModulePath $path -RuleSet Modernize
        (Import-Clixml (Join-Path $path 'moduleForgeConfig.xml')).removedProjectRules | Should -Be @('Modernize', 'Verbosity')

        Add-MFProjectRules -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        @($warned).Where({ "$_" -like 'Left out*' }) | Should -Be 'Left out Modernize, Verbosity, as Remove-MFProjectRules took them out of this project. Add-MFProjectRules -RuleSet Modernize adds one back'
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Modernize') | Should -BeFalse
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Verbosity') | Should -BeFalse
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Complexity/Complexity.psm1') | Should -BeTrue
    }

    It 'Should keep the settings it has when it records a set, and record a set once' {
        $path = & $newRulesProject -RuleSet SecretsScan, Verbosity -MustPass SecretsScan
        $null = Remove-MFProjectRules -ModulePath $path -RuleSet Verbosity
        $null = Remove-MFProjectRules -ModulePath $path -RuleSet Verbosity -WarningAction SilentlyContinue
        $config = Import-Clixml (Join-Path $path 'moduleForgeConfig.xml')
        $config.removedProjectRules | Should -Be @('Verbosity')
        $config.moduleName | Should -Be 'RulesTest'
        $config.projectRulesMustPass | Should -Be @('SecretsScan')
    }

    It 'Should take a set off the record when Add-MFProjectRules is asked for it by name' {
        $path = & $newRulesProject -RuleSet Modernize, Verbosity
        $null = Remove-MFProjectRules -ModulePath $path -RuleSet Modernize, Verbosity
        Add-MFProjectRules -ModulePath $path -RuleSet Verbosity -WarningVariable warned -WarningAction SilentlyContinue
        @($warned).Where({ "$_" -like 'Left out*' }) | Should -BeNullOrEmpty
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Verbosity/Verbosity.psm1') | Should -BeTrue
        (Import-Clixml (Join-Path $path 'moduleForgeConfig.xml')).removedProjectRules | Should -Be @('Modernize')
    }

    It 'Should record one of ModuleForge''s sets that isn''t there, so one deleted by hand stays out' {
        $path = & $newRulesProject -RuleSet Verbosity, Complexity
        Remove-Item -LiteralPath (Join-Path $path 'PSScriptAnalyzer/rules/Complexity') -Recurse
        $result = Remove-MFProjectRules -ModulePath $path -RuleSet complexity -WarningVariable warned -WarningAction SilentlyContinue
        $result.Removed | Should -BeFalse
        $result.Reason | Should -Be "There's no rule set named complexity in PSScriptAnalyzer, so there's nothing to remove. It's recorded as removed, so Add-MFProjectRules leaves it out unless it's named"
        "$warned" | Should -Be $result.Reason
        (Import-Clixml (Join-Path $path 'moduleForgeConfig.xml')).removedProjectRules | Should -Be @('Complexity')
    }

    It 'Should record nothing with -WhatIf, for a set left alone, or for a set ModuleForge doesn''t ship' {
        $path = & $newRulesProject -RuleSet Modernize, Verbosity
        $null = Remove-MFProjectRules -ModulePath $path -RuleSet Modernize, Complexity -WhatIf
        Add-Content -LiteralPath (Join-Path $path 'PSScriptAnalyzer/rules/Verbosity/Verbosity.psm1') -Value '#A local change'
        $null = Remove-MFProjectRules -ModulePath $path -RuleSet Verbosity -WarningAction SilentlyContinue
        $custom = Join-Path $path 'PSScriptAnalyzer/rules/HouseStyle'
        $null = New-Item -ItemType Directory -Path $custom
        Set-Content -LiteralPath (Join-Path $custom 'HouseStyle.psm1') -Value 'function Measure-HouseStyle {}'
        $null = Remove-MFProjectRules -ModulePath $path -RuleSet HouseStyle -Force
        (Import-Clixml (Join-Path $path 'moduleForgeConfig.xml')).removedProjectRules | Should -BeNullOrEmpty
    }

    It 'Should refuse a set projectRulesMustPass names, unless -Force, which also takes it out of the setting' {
        $path = & $newRulesProject -RuleSet SecretsScan, CrossPlatform, Verbosity -MustPass SecretsScan, CrossPlatform
        $refused = Remove-MFProjectRules -ModulePath $path -RuleSet SecretsScan
        $refused.Removed | Should -BeFalse
        $refused.Reason | Should -BeLike 'projectRulesMustPass names SecretsScan*'
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/SecretsScan') | Should -BeTrue

        $forced = Remove-MFProjectRules -ModulePath $path -RuleSet SecretsScan -Force
        $forced.Removed | Should -BeTrue
        $forced.Reason | Should -Be 'Also taken out of projectRulesMustPass'
        (Get-MFCheckSetting -ModulePath $path).ProjectRulesMustPass | Should -Be @('CrossPlatform')
    }

    It 'Should say when the last set is gone, as the workflow then has nothing to run' {
        $path = & $newRulesProject -RuleSet Modernize, CLM
        $null = Remove-MFProjectRules -ModulePath $path -RuleSet Modernize -WarningVariable some
        @($some).Where({ "$_" -like 'No rule sets are left*' }) | Should -BeNullOrEmpty
        $null = Remove-MFProjectRules -ModulePath $path -RuleSet CLM -WarningVariable last
        @($last).Where({ "$_" -like 'No rule sets are left*' }) | Should -HaveCount 1
    }

    It 'Should throw when the path has no ModuleForge config' {
        { Remove-MFProjectRules -ModulePath $TestDrive -RuleSet CLM } | Should -Throw '*No Moduleforge Config File found*'
    }
}
