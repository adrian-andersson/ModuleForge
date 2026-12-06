[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFProjectPlatform'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $catalog = @(
        [PSCustomObject]@{ ProjectPath = '.github/workflows/pesterTest.yml'; Platform = 'GitHub' }
        [PSCustomObject]@{ ProjectPath = '.github/PULL_REQUEST_TEMPLATE.md'; Platform = 'GitHub' }
        [PSCustomObject]@{ ProjectPath = '.azuredevops/pull_request_template.md'; Platform = 'AzureDevOps' }
        [PSCustomObject]@{ ProjectPath = 'scripts/Invoke-MFPester.ps1'; Platform = 'Any' }
    )
    $newProject = {
        param([string]$Name, [string[]]$Files, [string[]]$Folders)
        $path = Join-Path $TestDrive $Name
        $null = New-Item -ItemType Directory -Path $path
        foreach($file in $Files){ $full = Join-Path $path $file; $null = New-Item -ItemType Directory -Path (Split-Path $full -Parent) -Force; $null = New-Item -ItemType File -Path $full }
        foreach($folder in $Folders){ $null = New-Item -ItemType Directory -Path (Join-Path $path $folder) -Force }
        $path
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFProjectPlatform' {
    It 'Should find a platform by one of its templates' {
        Get-MFProjectPlatform -ModulePath (& $newProject 'template' -Files '.github/PULL_REQUEST_TEMPLATE.md') -Catalog $catalog | Should -Be 'GitHub'
    }

    It 'Should find a platform by the .example of one of its templates' {
        Get-MFProjectPlatform -ModulePath (& $newProject 'example' -Files '.azuredevops/pull_request_template.md.example') -Catalog $catalog | Should -Be 'AzureDevOps'
    }

    It 'Should find a platform by its workflows folder' {
        Get-MFProjectPlatform -ModulePath (& $newProject 'folders' -Folders '.github/workflows','.azuredevops/pipelines') -Catalog $catalog | Should -Be @('GitHub','AzureDevOps')
    }

    It 'Should not take a .github folder with something else in it as GitHub' {
        Get-MFProjectPlatform -ModulePath (& $newProject 'scriptsOnly' -Files '.github/scripts/Send-Status.ps1') -Catalog $catalog | Should -BeNullOrEmpty
    }

    It 'Should give nothing for a project with no CI' {
        Get-MFProjectPlatform -ModulePath (& $newProject 'none' -Files 'scripts/Invoke-MFPester.ps1') -Catalog $catalog | Should -BeNullOrEmpty
    }
}
