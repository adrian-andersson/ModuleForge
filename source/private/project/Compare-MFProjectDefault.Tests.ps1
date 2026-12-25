[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Read-MFProjectConfig.ps1'
        'ConvertTo-MFStartVersion.ps1'
        'New-MFProject.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Compare-MFProjectDefault'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #The facts of a project with a new project's settings, changed by the test
    $newFacts = {
        param([hashtable]$Change = @{})
        $facts = [ordered]@{
            PesterCoverageRunner = 'Linux'; PesterCoverageTestsMustPass = $true; PesterAdditionalMustPass = $true
            CoverageTarget = 75; CoverageMustPass = $true; FileCoverageTarget = 75; FileCoverageMustPass = $true
            NoFilesWithZeroCoverage = $false; LintMustPass = $false
            RuleSets = @('SecretsScan'); ProjectRulesMustPass = @('SecretsScan'); LimitReleasesToBranches = @('main')
        }
        foreach($key in $Change.Keys){ $facts[$key] = $Change[$key] }
        [PSCustomObject]$facts
    }
    $configPath = Join-Path -Path $TestDrive -ChildPath 'moduleForgeConfig.xml'
    [PSCustomObject]@{ moduleName = 'Thing'; coverageMustPass = $false; coverageTarget = $null } | Export-Clixml -LiteralPath $configPath
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Compare-MFProjectDefault' {
    It 'Should list nothing for a new project''s settings' {
        Compare-MFProjectDefault -Facts (& $newFacts) -ConfigPath $configPath | Should -BeNullOrEmpty
    }

    It 'Should list <Setting> at <Value>, with the command that changes it' -ForEach @(
        @{ Setting = 'PesterCoverageRunner'; Value = 'None'; Change = 'Update-MFProject -PesterCoverageRunner Linux' }
        @{ Setting = 'PesterCoverageTestsMustPass'; Value = $false; Change = 'Update-MFProject -PesterCoverageTestsMustPass $true' }
        @{ Setting = 'PesterAdditionalMustPass'; Value = $false; Change = 'Update-MFProject -PesterAdditionalMustPass $true' }
        @{ Setting = 'CoverageTarget'; Value = 60; Change = 'Update-MFProject -CoverageTarget 75' }
        @{ Setting = 'CoverageMustPass'; Value = $false; Change = 'Update-MFProject -CoverageMustPass $true' }
        @{ Setting = 'FileCoverageTarget'; Value = 0; Change = 'Update-MFProject -FileCoverageTarget 75' }
        @{ Setting = 'FileCoverageMustPass'; Value = $false; Change = 'Update-MFProject -FileCoverageMustPass $true' }
        @{ Setting = 'ProjectRulesMustPass'; Value = @('Pitfalls'); Change = 'Update-MFProject -ProjectRulesMustPass Pitfalls,SecretsScan' }
        @{ Setting = 'LimitReleasesToBranches'; Value = @(); Change = 'Update-MFProject -LimitReleasesToBranches trunk' }
    ) {
        $found = @(Compare-MFProjectDefault -Facts (& $newFacts @{ $Setting = $Value }) -ConfigPath $configPath -DefaultBranch 'trunk')
        $found.Setting | Should -Be $Setting
        $found[0].Value | Should -Be $Value
        $found[0].Change | Should -Be $Change
    }

    It 'Should leave out <Setting> at <Value>, which checks as much or more' -ForEach @(
        @{ Setting = 'CoverageTarget'; Value = 90 }
        @{ Setting = 'LintMustPass'; Value = $true }
        @{ Setting = 'NoFilesWithZeroCoverage'; Value = $true }
        @{ Setting = 'PesterCoverageRunner'; Value = 'Windows' }
        @{ Setting = 'LimitReleasesToBranches'; Value = @('release/*') }
    ) {
        Compare-MFProjectDefault -Facts (& $newFacts @{ $Setting = $Value }) -ConfigPath $configPath | Should -BeNullOrEmpty
    }

    It 'Should leave out SecretsScan for a project that doesn''t have it' {
        Compare-MFProjectDefault -Facts (& $newFacts @{ RuleSets = @('Pitfalls'); ProjectRulesMustPass = @() }) -ConfigPath $configPath | Should -BeNullOrEmpty
    }

    It 'Should name main when the repository''s default branch isn''t known' {
        (Compare-MFProjectDefault -Facts (& $newFacts @{ LimitReleasesToBranches = @() }) -ConfigPath $configPath).NewProjectDefault | Should -Be 'main'
    }

    It 'Should say whether the project has saved the setting, counting an empty one as not' {
        $found = Compare-MFProjectDefault -Facts (& $newFacts @{ CoverageMustPass = $false; CoverageTarget = 10; FileCoverageMustPass = $false }) -ConfigPath $configPath
        $found.Where({ $_.Chosen }).Setting | Should -Be 'CoverageMustPass'
        $found.Where({ !$_.Chosen }).Setting | Should -Be @('CoverageTarget', 'FileCoverageMustPass')
    }
}
