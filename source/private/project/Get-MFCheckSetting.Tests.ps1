[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name 'Read-MFProjectConfig.ps1'
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Get-MFCheckSetting'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A project with the config and files given
    $newProject = {
        param([string]$Name, [hashtable]$Config = @{}, [string[]]$Files = @())
        $root = Join-Path $TestDrive $Name
        $null = New-Item -ItemType Directory -Path $root
        $settings = @{ moduleName = 'TestSettingModule'; description = 'Test settings' }
        foreach($key in $Config.Keys){ $settings[$key] = $Config[$key] }
        [PSCustomObject]$settings | Export-Clixml (Join-Path $root 'moduleForgeConfig.xml')
        foreach($file in $Files){ $full = Join-Path $root $file; $null = New-Item -ItemType Directory -Path (Split-Path $full -Parent) -Force; $null = New-Item -ItemType File -Path $full }
        $root
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFCheckSetting' {
    It 'Should read the empty object ModuleForge 1.6.0 saved for an empty list as no names' {
        $settings = Get-MFCheckSetting -ModulePath (& $newProject 'emptyObject' -Config @{ pesterAdditionalRunners = [PSCustomObject]@{}; projectRulesMustPass = [PSCustomObject]@{} })
        @($settings.PesterAdditionalRunners).Count | Should -Be 0
        @($settings.ProjectRulesMustPass).Count | Should -Be 0
    }
    It 'Should give what the Pester templates did before the settings, for a config without them: Ubuntu only, with coverage advisory' {
        $settings = Get-MFCheckSetting -ModulePath (& $newProject 'github' -Files '.github/workflows/pesterTest.yml')
        $settings.PesterCoverageRunner | Should -Be 'Linux'
        $settings.PesterAdditionalRunners | Should -BeNullOrEmpty
        $settings.PesterCoverageTestsMustPass | Should -BeTrue
        $settings.PesterAdditionalMustPass | Should -BeTrue
        $settings.CoverageTarget | Should -Be 75
        $settings.CoverageMustPass | Should -BeFalse
        $settings.FileCoverageTarget | Should -Be 75
        $settings.FileCoverageMustPass | Should -BeFalse
        $settings.NoFilesWithZeroCoverage | Should -BeFalse
        $settings.Set | Should -BeFalse
    }

    It 'Should give the same, whichever pipelines the project has' {
        foreach($files in @(@('.azuredevops/pipelines/pesterTest.yml'), @('.github/workflows/pesterTest.yml','.azuredevops/pipelines/pesterTest.yml'), @()))
        {
            $settings = Get-MFCheckSetting -ModulePath (& $newProject "pipelines$($files.Count)$(@($files)[0] -replace '\W')" -Files $files)
            $settings.PesterAdditionalRunners | Should -BeNullOrEmpty
            $settings.CoverageMustPass | Should -BeFalse
        }
    }

    It 'Should read the settings the project has, including false, 0 and none' {
        $root = & $newProject 'set' -Config @{
            pesterCoverageRunner = 'Windows'; pesterAdditionalRunners = [string[]]@(); pesterCoverageTestsMustPass = $false
            pesterAdditionalMustPass = $false; coverageTarget = 0; coverageMustPass = $false; fileCoverageTarget = 60
            fileCoverageMustPass = $true; noFilesWithZeroCoverage = $true
        } -Files '.github/workflows/pesterTest.yml'
        $settings = Get-MFCheckSetting -ModulePath $root
        $settings.PesterCoverageRunner | Should -Be 'Windows'
        $settings.PesterAdditionalRunners | Should -BeNullOrEmpty
        $settings.PesterCoverageTestsMustPass | Should -BeFalse
        $settings.PesterAdditionalMustPass | Should -BeFalse
        $settings.CoverageTarget | Should -Be 0
        $settings.CoverageMustPass | Should -BeFalse
        $settings.FileCoverageTarget | Should -Be 60
        $settings.FileCoverageMustPass | Should -BeTrue
        $settings.NoFilesWithZeroCoverage | Should -BeTrue
        $settings.Set | Should -BeTrue
    }

    It 'Should give the defaults for the settings a partly set config hasn''t got' {
        $settings = Get-MFCheckSetting -ModulePath (& $newProject 'partly' -Config @{ coverageTarget = 85 })
        $settings.CoverageTarget | Should -Be 85
        $settings.FileCoverageTarget | Should -Be 75
        $settings.PesterAdditionalRunners | Should -BeNullOrEmpty
        $settings.Set | Should -BeTrue
    }

    It 'Should keep lint and Project Rules findings advisory when the config doesn''t say otherwise' {
        $settings = Get-MFCheckSetting -ModulePath (& $newProject 'findingsDefault')
        $settings.LintMustPass | Should -BeFalse
        $settings.ProjectRulesMustPass | Should -BeNullOrEmpty
    }

    It 'Should read which findings fail the check' {
        $settings = Get-MFCheckSetting -ModulePath (& $newProject 'findingsSet' -Config @{ lintMustPass = $true; projectRulesMustPass = [string[]]@('SecretsScan') })
        $settings.LintMustPass | Should -BeTrue
        @($settings.ProjectRulesMustPass) | Should -Be @('SecretsScan')
        $settings.Set | Should -BeTrue
    }

    It 'Should read a config saved from a hashtable' {
        $root = Join-Path $TestDrive 'hashtable'
        $null = New-Item -ItemType Directory -Path $root
        @{ moduleName = 'TestSettingModule'; fileCoverageMustPass = $true; coverageTarget = 90 } | Export-Clixml (Join-Path $root 'moduleForgeConfig.xml')
        $settings = Get-MFCheckSetting -ModulePath $root
        $settings.FileCoverageMustPass | Should -BeTrue
        $settings.CoverageTarget | Should -Be 90
        $settings.Set | Should -BeTrue
    }

    It 'Should give one additional runner as a list' {
        $settings = Get-MFCheckSetting -ModulePath (& $newProject 'one' -Config @{ pesterAdditionalRunners = [string[]]@('macOS') })
        @($settings.PesterAdditionalRunners).Count | Should -Be 1
        $settings.PesterAdditionalRunners | Should -Be 'macOS'
    }
}
