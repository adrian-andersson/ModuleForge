[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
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
        'Update-MFConventionsBlock.ps1'
        'Add-MFBuildDependency.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
        'Get-MFMovedScript.ps1'
        'Get-MFOwnScript.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Add-MFProjectWorkflow'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #Stand-in templates, with a known history, read through $mockPsScriptRoot
    . (Join-Path $projectRoot 'tests/fixtures/TemplateFixture.ps1')
    $mockPsScriptRoot = New-MFTemplateFixture -Root (Join-Path $TestDrive 'mf')

    $textOf = { param($Project, $Path) ([IO.File]::ReadAllText((Join-Path $Project $Path))).TrimEnd() }
    $gitHubProject = @{ '.github/workflows/pesterTest.yml' = 'name: pester v2'; '.github/PULL_REQUEST_TEMPLATE.md' = 'short template v2' }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Add-MFProjectWorkflow' {
    It 'Should add an optional workflow, for the platform the project uses' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'add' -Files $gitHubProject
        $result = Add-MFProjectWorkflow -Name BuildTest -ModulePath $project
        & $textOf $project '.github/workflows/buildTest.yml' | Should -Be 'name: buildtest v2'
        Test-Path (Join-Path $project '.azuredevops') | Should -BeFalse
        $result.Action | Should -Be 'Added'
    }

    It 'Should add one for each platform the project uses' {
        $files = $gitHubProject.Clone()
        $files['.azuredevops/pipelines/pesterTest.yml'] = 'name: azd pester v2'
        $project = New-MFTemplateProject -Root $TestDrive -Name 'both' -Files $files
        $null = Add-MFProjectWorkflow -Name BuildTest -ModulePath $project
        Test-Path (Join-Path $project '.github/workflows/buildTest.yml') | Should -BeTrue
        Test-Path (Join-Path $project '.azuredevops/pipelines/buildTest.yml') | Should -BeTrue
    }

    It 'Should add only for -Platform when given' {
        $files = $gitHubProject.Clone()
        $files['.azuredevops/pipelines/pesterTest.yml'] = 'name: azd pester v2'
        $project = New-MFTemplateProject -Root $TestDrive -Name 'onePlatform' -Files $files
        $null = Add-MFProjectWorkflow -Name BuildTest -Platform AzureDevOps -ModulePath $project
        Test-Path (Join-Path $project '.github/workflows/buildTest.yml') | Should -BeFalse
        Test-Path (Join-Path $project '.azuredevops/pipelines/buildTest.yml') | Should -BeTrue
    }

    It 'Should add the Azure DevOps release handover, and say what to set up in Azure DevOps' {
        $files = $gitHubProject.Clone()
        $files['.azuredevops/pipelines/pesterTest.yml'] = 'name: azd pester v2'
        $project = New-MFTemplateProject -Root $TestDrive -Name 'azdHandover' -Files $files
        $null = Add-MFProjectWorkflow -Name ReleaseHandover -Platform AzureDevOps -ModulePath $project -WarningVariable warned
        Test-Path (Join-Path $project '.azuredevops/pipelines/releaseHandover.yml') | Should -BeTrue
        "$warned" | Should -BeLike '*build validation*'
        "$warned" | Should -BeLike '*Queue builds and Edit queue build configuration*'
    }

    It 'Should add Simple Signing on Azure DevOps, and say what to set up in Azure DevOps' {
        $files = $gitHubProject.Clone()
        $files['.azuredevops/pipelines/pesterTest.yml'] = 'name: azd pester v2'
        $project = New-MFTemplateProject -Root $TestDrive -Name 'azdSigning' -Files $files
        $null = Add-MFProjectWorkflow -Name SimpleSigning -Platform AzureDevOps -ModulePath $project -WarningVariable warned
        Test-Path (Join-Path $project '.azuredevops/pipelines/simpleSigning.yml') | Should -BeTrue
        "$warned" | Should -BeLike '*two secret variables*Queue builds and Edit queue build configuration*'
    }

    It 'Should bring CONVENTIONS.md''s Project facts up to date, as they list the workflows turned on' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'conventions' -Files $gitHubProject
        [PSCustomObject]@{ moduleName = 'WorkflowModule' } | Export-Clixml (Join-Path $project 'moduleForgeConfig.xml')
        $path = Join-Path $project 'CONVENTIONS.md'
        [IO.File]::WriteAllText($path, "# Our rules`n`n<!-- moduleforge:start -->`nold facts`n<!-- moduleforge:end -->`n")
        $result = @(Add-MFProjectWorkflow -Name BuildTest -ModulePath $project)
        $result.Where({ $_.Path -eq 'CONVENTIONS.md' }).Action | Should -Be 'Updated'
        $text = [IO.File]::ReadAllText($path)
        $text | Should -BeLike '# Our rules*moduleforge:end*'
        $text.Contains('| Workflows | Pester, lint and Build and Release, with `BuildTest` |') | Should -BeTrue
        $text.Contains('old facts') | Should -BeFalse
    }

    It 'Should leave CONVENTIONS.md alone when nothing was turned on' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'conventionsUnchanged' -Files $gitHubProject
        $null = Add-MFProjectWorkflow -Name BuildTest -ModulePath $project
        $path = Join-Path $project 'CONVENTIONS.md'
        [IO.File]::WriteAllText($path, "<!-- moduleforge:start -->`nold facts`n<!-- moduleforge:end -->`n")
        Add-MFProjectWorkflow -Name BuildTest -ModulePath $project | Should -BeNullOrEmpty
        [IO.File]::ReadAllText($path).Contains('old facts') | Should -BeTrue
    }

    It 'Should warn, and skip, a workflow a platform doesn''t have' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'noPsGalleryOnAzd' -Files @{ '.azuredevops/pipelines/pesterTest.yml' = 'name: azd pester v2' }
        $null = Add-MFProjectWorkflow -Name PSGalleryRelease -ModulePath $project -WarningVariable warned
        "$warned" | Should -BeLike "*PSGalleryRelease isn't available for AzureDevOps*"
        Test-Path (Join-Path $project '.azuredevops/pipelines/psgalleryRelease.yml') | Should -BeFalse
    }

    It 'Should rename a .example from an earlier ModuleForge, keeping its changes' {
        $files = $gitHubProject.Clone()
        $files['.github/workflows/buildTest.yml.example'] = 'name: my edited build test'
        $project = New-MFTemplateProject -Root $TestDrive -Name 'rename' -Files $files
        $result = Add-MFProjectWorkflow -Name BuildTest -ModulePath $project
        & $textOf $project '.github/workflows/buildTest.yml' | Should -Be 'name: my edited build test'
        Test-Path (Join-Path $project '.github/workflows/buildTest.yml.example') | Should -BeFalse
        $result.Action | Should -Be 'Renamed'
    }

    It 'Should leave a workflow that''s already on, with changes, unless -Force' {
        $files = $gitHubProject.Clone()
        $files['.github/workflows/buildTest.yml'] = 'name: mine'
        $project = New-MFTemplateProject -Root $TestDrive -Name 'changed' -Files $files
        $null = Add-MFProjectWorkflow -Name BuildTest -ModulePath $project -WarningVariable warned
        & $textOf $project '.github/workflows/buildTest.yml' | Should -Be 'name: mine'
        "$warned" | Should -BeLike '*with changes*-Force*'
        $null = Add-MFProjectWorkflow -Name BuildTest -ModulePath $project -Force
        & $textOf $project '.github/workflows/buildTest.yml' | Should -Be 'name: buildtest v2'
    }

    It 'Should do nothing for a workflow that''s already on' {
        $files = $gitHubProject.Clone()
        $files['.github/workflows/buildTest.yml'] = 'name: buildtest v2'
        $project = New-MFTemplateProject -Root $TestDrive -Name 'alreadyOn' -Files $files
        Add-MFProjectWorkflow -Name BuildTest -ModulePath $project | Should -BeNullOrEmpty
    }

    It 'Should swap the short pull request template for the detailed one, as it''s unchanged' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'detailed' -Files $gitHubProject
        $result = Add-MFProjectWorkflow -Name DetailedPullRequestTemplate -ModulePath $project
        & $textOf $project '.github/PULL_REQUEST_TEMPLATE.md' | Should -Be 'detailed template v2'
        $result.Action | Should -Be 'Replaced'
    }

    It 'Should swap the detailed pull request template back for the short one, as it''s unchanged' {
        $files = $gitHubProject.Clone()
        $files['.github/PULL_REQUEST_TEMPLATE.md'] = 'detailed template v2'
        $project = New-MFTemplateProject -Root $TestDrive -Name 'backToShort' -Files $files
        $result = Add-MFProjectWorkflow -Name PullRequestTemplate -ModulePath $project
        & $textOf $project '.github/PULL_REQUEST_TEMPLATE.md' | Should -Be 'short template v2'
        $result.Action | Should -Be 'Replaced'
    }

    It 'Should add the short pull request template, not rename an earlier ModuleForge''s .example, which is the detailed one' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'shortWithExample' -Files @{
            '.github/workflows/pesterTest.yml'         = 'name: pester v2'
            '.github/PULL_REQUEST_TEMPLATE.md.example' = 'detailed template v1'
        }
        $result = Add-MFProjectWorkflow -Name PullRequestTemplate -ModulePath $project
        & $textOf $project '.github/PULL_REQUEST_TEMPLATE.md' | Should -Be 'short template v2'
        Test-Path (Join-Path $project '.github/PULL_REQUEST_TEMPLATE.md.example') | Should -BeTrue
        $result.Action | Should -Be 'Added'
    }

    It 'Should do nothing for the short pull request template when the project has it' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'alreadyShort' -Files $gitHubProject
        Add-MFProjectWorkflow -Name PullRequestTemplate -ModulePath $project | Should -BeNullOrEmpty
    }

    It 'Should not swap a pull request template with changes, unless -Force' {
        $files = $gitHubProject.Clone()
        $files['.github/PULL_REQUEST_TEMPLATE.md'] = 'my own template'
        $project = New-MFTemplateProject -Root $TestDrive -Name 'detailedChanged' -Files $files
        $null = Add-MFProjectWorkflow -Name DetailedPullRequestTemplate -ModulePath $project
        & $textOf $project '.github/PULL_REQUEST_TEMPLATE.md' | Should -Be 'my own template'
    }

    It 'Should change nothing with -WhatIf' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'whatIf' -Files $gitHubProject
        $null = Add-MFProjectWorkflow -Name BuildTest,DetailedPullRequestTemplate -ModulePath $project -WhatIf
        Test-Path (Join-Path $project '.github/workflows/buildTest.yml') | Should -BeFalse
        & $textOf $project '.github/PULL_REQUEST_TEMPLATE.md' | Should -Be 'short template v2'
    }

    It 'Should throw when the project has no workflows for any platform, and -Platform isn''t given' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'noPlatform'
        { Add-MFProjectWorkflow -Name BuildTest -ModulePath $project } | Should -Throw '*Add-MFGithubScaffold*'
    }

    It 'Should add for -Platform even when the project has no workflows yet' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'newPlatform'
        $null = Add-MFProjectWorkflow -Name BuildTest -Platform GitHub -ModulePath $project
        Test-Path (Join-Path $project '.github/workflows/buildTest.yml') | Should -BeTrue
    }

    It 'Should throw without a ModuleForge config' {
        $notProject = Join-Path $TestDrive 'notProject'
        $null = New-Item -ItemType Directory -Path $notProject -Force
        { Add-MFProjectWorkflow -Name BuildTest -Platform GitHub -ModulePath $notProject } | Should -Throw '*No ModuleForge config*'
    }
}

Describe 'Add-MFProjectWorkflow and BuildDependencies.psd1' {
    BeforeAll{
        $pins = @(
            '# The project''s pins'
            '@{'
            '    ''Pester'' = @{'
            '        version = ''[6.3.0, 7.0.0)'''
            '        repository = ''PSGallery'''
            '    }'
            '}'
        ) -join "`n"
    }

    It 'Should pin PlatyPS when it turns on DocsUpdate, as only the docs update needs it' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'docsPin' -Files ($gitHubProject + @{ 'BuildDependencies.psd1' = $pins })
        $result = @(Add-MFProjectWorkflow -Name DocsUpdate -ModulePath $project)
        $result.Path | Should -Contain '.github/workflows/docsUpdate.yml'
        $result.Path | Should -Contain 'BuildDependencies.psd1'
        $data = Import-PowerShellDataFile -LiteralPath (Join-Path $project 'BuildDependencies.psd1')
        $data['Microsoft.PowerShell.PlatyPS'].version | Should -Be '[1.0.3, 2.0.0)'
        $data['Pester'].version | Should -Be '[6.3.0, 7.0.0)'
    }

    It 'Should not pin PlatyPS for another workflow' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'otherPin' -Files ($gitHubProject + @{ 'BuildDependencies.psd1' = $pins })
        $null = Add-MFProjectWorkflow -Name BuildTest -ModulePath $project
        (Import-PowerShellDataFile -LiteralPath (Join-Path $project 'BuildDependencies.psd1')).ContainsKey('Microsoft.PowerShell.PlatyPS') | Should -BeFalse
    }

    It 'Should turn on DocsUpdate without a BuildDependencies.psd1, pinning nothing' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'noPins' -Files $gitHubProject
        $result = @(Add-MFProjectWorkflow -Name DocsUpdate -ModulePath $project)
        $result.Path | Should -Not -Contain 'BuildDependencies.psd1'
        Test-Path (Join-Path $project 'BuildDependencies.psd1') | Should -BeFalse
    }
}

Describe 'Add-MFProjectWorkflow adds the scripts a workflow calls' {
    BeforeAll{
        #ModuleForge's own templates, not the stand-ins, so this is what a project gets
        $mockPsScriptRoot = $sourcePath
    }

    BeforeEach{
        $project = New-MFTemplateProject -Root $TestDrive -Name ([guid]::NewGuid().ToString('n')) -Files $gitHubProject
    }

    It 'Should add Simple Signing with every script it calls on GitHub, and none of Azure DevOps''s' {
        $result = @(Add-MFProjectWorkflow -Name SimpleSigning -ModulePath $project)
        $result[0].Path | Should -Be '.github/workflows/simpleSigning.yml'
        $result.Action | Select-Object -Unique | Should -Be 'Added'
        $result.Path | Should -Contain 'scripts/signing/Get-MFSigningRun.ps1'
        #Called only by another script
        $result.Path | Should -Contain 'scripts/signing/Get-MFSigningFile.ps1'
        $result.Path | Should -Not -Contain 'scripts/signing/Get-MFAzureSigningRun.ps1'
        (Get-MFWorkflowScript -ModulePath $project -Catalog (Get-MFTemplateCatalog -ResourceFolder (Join-Path $sourcePath 'resource'))).Exists | Should -Not -Contain $false
        #So Get-MFProjectTemplate asks for nothing it doesn't need either
        (Get-MFProjectTemplate -ModulePath $project).Path | Should -Not -Contain 'scripts/signing/Get-MFAzureSigningRun.ps1'
    }

    It 'Should put back a script that''s been deleted, and leave one that''s changed' {
        $null = Add-MFProjectWorkflow -Name SimpleSigning -ModulePath $project
        Remove-Item (Join-Path $project 'scripts/signing/Invoke-MFPackageSigning.ps1')
        Set-Content (Join-Path $project 'scripts/signing/Test-MFSigningSource.ps1') -Value '#ours'
        $result = @(Add-MFProjectWorkflow -Name SimpleSigning -ModulePath $project)
        $result.Path | Should -Be 'scripts/signing/Invoke-MFPackageSigning.ps1'
        Get-Content (Join-Path $project 'scripts/signing/Test-MFSigningSource.ps1') | Should -Be '#ours'
    }

    It 'Should add nothing with -WhatIf' {
        Add-MFProjectWorkflow -Name SimpleSigning -ModulePath $project -WhatIf | Should -BeNullOrEmpty
        Join-Path $project 'scripts' | Should -Not -Exist
    }

    It 'Should not list the signing scripts as missing until Simple Signing is on, then list one that is' {
        (Get-MFProjectTemplate -ModulePath $project).Path -like 'scripts/signing/*' | Should -BeNullOrEmpty
        $null = Add-MFProjectWorkflow -Name SimpleSigning -ModulePath $project
        Remove-Item (Join-Path $project 'scripts/signing/Get-MFSigningFile.ps1')
        (Get-MFProjectTemplate -ModulePath $project).Where({ $_.Path -eq 'scripts/signing/Get-MFSigningFile.ps1' }).Status | Should -Be 'Missing'
    }
}
