[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'

    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Read-MFProjectConfig.ps1'
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateHash.ps1'
        'Get-MFTemplateStatus.ps1'
        'Get-MFTemplateUnreadSetting.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFProjectPlatform.ps1'
        'Get-MFIgnoredOutput.ps1'
        'Get-MFProjectTemplate.ps1'
        'Get-MFChangeLogPrefix.ps1'
        'Get-MFProjectFacts.ps1'
        'Get-MFCheckSetting.ps1'
        'ConvertTo-MFConventionsBlock.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
        'Get-MFMovedScript.ps1'
        'Get-MFOwnScript.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Update-MFReleaseModule'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #ModuleForge's own templates, so this is what a project gets
    $mockPsScriptRoot = $sourcePath
    $workflows = @{ GitHub = @{ Source = 'github/workflows'; Project = '.github/workflows' }; AzureDevOps = @{ Source = 'azureDevOps/pipelines'; Project = '.azuredevops/pipelines' } }

    #A project with each platform's workflows as ModuleForge has them, then its setting changed, as Update-MFProject does
    #before it calls this
    $newProject = {
        param([string]$Behaviour, [string[]]$Platform = 'GitHub')
        $path = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        foreach($name in $Platform)
        {
            $folder = Join-Path $path $workflows[$name].Project
            $null = New-Item -ItemType Directory -Path $folder -Force
            Copy-Item -Path (Join-Path $sourcePath "resource/$($workflows[$name].Source)/*.yml") -Destination $folder
        }
        if(!$Platform){ $null = New-Item -ItemType Directory -Path $path }
        [PSCustomObject]@{ moduleName = 'SignModule'; releaseBehaviour = $Behaviour } | Export-Clixml -Path (Join-Path $path 'moduleForgeConfig.xml')
        $path
    }
    $releaseOf = { param([string]$Path, [string]$Platform = 'GitHub') Join-Path $Path "$($workflows[$Platform].Project)/releaseModule.yml" }
    $behaviourOf = { param([string]$File) (Select-String -LiteralPath $File -Pattern '^# ReleaseBehaviour: (\w+)$').Matches[0].Groups[1].Value }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Update-MFReleaseModule' {
    It 'Puts the one for SimpleSign in place for each platform, with the scripts it runs, and asks for the certificate' {
        $path = & $newProject SimpleSign 'GitHub', 'AzureDevOps'
        Update-MFReleaseModule -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        foreach($platform in 'GitHub', 'AzureDevOps'){ & $behaviourOf (& $releaseOf $path $platform) | Should -BeExactly 'SimpleSign' }
        foreach($name in 'Initialize-MFPackageSigning', 'Invoke-MFPackageSigning', 'Test-MFPackageSignature', 'Get-MFSigningFile'){ Join-Path $path "scripts/signing/$name.ps1" | Should -Exist }
        @("$warned" | Select-String -Pattern 'needs the signing certificate as secrets' -AllMatches).Matches | Should -HaveCount 2
        "$warned" | Should -Not -BeLike '*may not be signed*' -Because 'this project''s Build and Release reads the setting'
    }

    It 'Goes back to the one for NoSign, and leaves the signing scripts for the project to remove' {
        $path = & $newProject SimpleSign
        Update-MFReleaseModule -ModulePath $path -WarningAction SilentlyContinue
        [PSCustomObject]@{ moduleName = 'SignModule'; releaseBehaviour = 'NoSign' } | Export-Clixml -Path (Join-Path $path 'moduleForgeConfig.xml')
        Update-MFReleaseModule -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        & $behaviourOf (& $releaseOf $path) | Should -BeExactly 'NoSign'
        Join-Path $path 'scripts/signing/Invoke-MFPackageSigning.ps1' | Should -Exist
        "$warned" | Should -BeNullOrEmpty
    }

    It 'Adds one that isn''t there' {
        $path = & $newProject SimpleSign
        Remove-Item -LiteralPath (& $releaseOf $path)
        Update-MFReleaseModule -ModulePath $path -WarningAction SilentlyContinue
        & $behaviourOf (& $releaseOf $path) | Should -BeExactly 'SimpleSign'
    }

    It 'Keeps one the project changed, and warns that Build and Release will stop' {
        $path = & $newProject SimpleSign
        Add-Content -LiteralPath (& $releaseOf $path) -Value '#ours'
        Update-MFReleaseModule -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        Get-Content -LiteralPath (& $releaseOf $path) | Should -Contain '#ours'
        & $behaviourOf (& $releaseOf $path) | Should -BeExactly 'NoSign'
        "$warned" | Should -BeLike '*releaseModule.yml: This is the one for NoSign*so it''s kept*'
    }

    It 'Says nothing about a changed one that''s right for the setting' {
        $path = & $newProject NoSign
        Add-Content -LiteralPath (& $releaseOf $path) -Value '#ours'
        Update-MFReleaseModule -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        "$warned" | Should -BeNullOrEmpty
    }

    It 'Warns when <File> is too old, or changed too much, to read the setting' -ForEach @(@{ File = 'buildandrelease.yml' }, @{ File = 'finaliseRelease.yml' }) {
        $path = & $newProject SimpleSign
        #As one from ModuleForge 1.6, with the project's own change, reads no such setting
        Set-Content -LiteralPath (Join-Path $path ".github/workflows/$File") -Value 'name: ours'
        Update-MFReleaseModule -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        if($File -eq 'buildandrelease.yml'){ "$warned" | Should -BeLike "*$File has your changes, and may not read ReleaseBehaviour*may not be signed*" }
        Remove-Item -LiteralPath (Join-Path $path ".github/workflows/$File")
        Update-MFReleaseModule -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        "$warned" | Should -BeLike "*$File is missing. Run Update-MFProjectTemplate too*may not be signed*"
    }

    It 'Writes nothing with -WhatIf, or in a project with no workflows' {
        $path = & $newProject SimpleSign
        Update-MFReleaseModule -ModulePath $path -WhatIf -WarningAction SilentlyContinue
        & $behaviourOf (& $releaseOf $path) | Should -BeExactly 'NoSign'
        Join-Path $path 'scripts' | Should -Not -Exist
        $path = & $newProject SimpleSign -Platform @()
        Update-MFReleaseModule -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        (Get-ChildItem -LiteralPath $path).Name | Should -Be 'moduleForgeConfig.xml'
        "$warned" | Should -BeNullOrEmpty
    }
}
