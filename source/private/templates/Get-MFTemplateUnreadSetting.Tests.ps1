[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFTemplateUnreadSetting'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    $writeFile = {
        param([string]$Name, [string]$Text)
        $path = Join-Path $TestDrive $Name
        [IO.File]::WriteAllText($path, $Text)
        $path
    }
    $template = & $writeFile 'template.yml' "run: |`n  `$config.coverageMustPass`n  `$config.fileCoverageTarget`n  & `$flag 'lintMustPass'`n"
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFTemplateUnreadSetting' {
    It 'Should name a setting the template reads and the project''s file doesn''t' {
        $own = & $writeFile 'old.yml' "run: |`n  `$config.fileCoverageTarget`n"
        Get-MFTemplateUnreadSetting -Path $own -Source $template -Setting coverageMustPass, fileCoverageTarget, lintMustPass | Should -Be @('coverageMustPass', 'lintMustPass')
    }

    It 'Should return nothing when the project''s file names every one' {
        $own = & $writeFile 'merged.yml' "#my own steps`nrun: |`n  `$config.coverageMustPass; `$config.fileCoverageTarget; 'lintMustPass'`n"
        Get-MFTemplateUnreadSetting -Path $own -Source $template -Setting coverageMustPass, fileCoverageTarget, lintMustPass | Should -BeNullOrEmpty
    }

    It 'Should leave out a setting the template doesn''t read either' {
        $own = & $writeFile 'other.yml' "run: nothing`n"
        Get-MFTemplateUnreadSetting -Path $own -Source $template -Setting projectRulesMustPass | Should -BeNullOrEmpty
    }

    It 'Should only check the settings given, so one the project hasn''t set isn''t named' {
        $own = & $writeFile 'unset.yml' "run: nothing`n"
        Get-MFTemplateUnreadSetting -Path $own -Source $template -Setting lintMustPass | Should -Be 'lintMustPass'
        Get-MFTemplateUnreadSetting -Path $own -Source $template -Setting @() | Should -BeNullOrEmpty
    }

    It 'Should not take a longer name for a shorter one' {
        #fileCoverageTarget holds coverageTarget, with a capital
        $longOnly = & $writeFile 'long.yml' "run: `$config.fileCoverageTarget and `$config.coverageTarget`n"
        $own = & $writeFile 'short.yml' "run: `$config.fileCoverageTarget`n"
        Get-MFTemplateUnreadSetting -Path $own -Source $longOnly -Setting coverageTarget | Should -Be 'coverageTarget'
    }

    It 'Should leave out a name that isn''t a workflow setting, such as the module''s name' {
        $named = & $writeFile 'named.yml' "run: `$config.moduleName`n"
        $own = & $writeFile 'unnamed.yml' "run: nothing`n"
        Get-MFTemplateUnreadSetting -Path $own -Source $named -Setting moduleName | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFTemplateUnreadSetting and ModuleForge''s own templates' {
    BeforeAll{
        . (join-path -path $sourcePath -childPath 'private/project/Read-MFProjectConfig.ps1')
        . (join-path -path $sourcePath -childPath 'private/project/Get-MFCheckSetting.ps1')
        $empty = & $writeFile 'empty.yml' "name: empty`n"
        $templates = @(Get-ChildItem -LiteralPath (join-path $sourcePath 'resource/github/workflows'), (join-path $sourcePath 'resource/azureDevOps/pipelines') -File)
        #Every setting it knows, read from the function's own list
        $known = @([regex]::Matches(([regex]::Match((Get-Content -Raw -LiteralPath ($PSCommandPath -replace '\.tests\.ps1$','.ps1')), '(?s)\$workflowSettings = @\((.*?)\n\s*\)')).Groups[1].Value, "'([A-Za-z]+)'").ForEach({ $_.Groups[1].Value }))
        $read = @($templates | ForEach-Object { Get-MFTemplateUnreadSetting -Path $empty -Source $_.FullName -Setting $known } | Sort-Object -Unique)
    }

    It 'Should know only settings that a template reads' {
        $known.Count | Should -BeGreaterThan 10
        $known | Where-Object { $_ -notin $read } | Should -BeNullOrEmpty
    }

    It 'Should know every check setting Get-MFProject reports' {
        $config = Join-Path $TestDrive 'moduleForgeConfig.xml'
        @{ moduleName = 'x' } | Export-Clixml -LiteralPath $config
        $checkSettings = @((Get-MFCheckSetting -ModulePath $TestDrive).PSObject.Properties.Name | Where-Object { $_ -ne 'Set' } | ForEach-Object { $_.Substring(0,1).ToLower() + $_.Substring(1) })
        $checkSettings.Count | Should -BeGreaterThan 10
        $checkSettings | Where-Object { $_ -notin $known } | Should -BeNullOrEmpty
    }
}
