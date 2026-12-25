[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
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
        'Get-MFIgnoredOutput.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFProjectPlatform.ps1'
        'Get-MFChangeLogPrefix.ps1'
        'Get-MFProjectFacts.ps1'
        'Get-MFCheckSetting.ps1'
        'ConvertTo-MFConventionsBlock.ps1'
        'ConvertTo-MFJson.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
        'Get-MFMovedScript.ps1'
        'Get-MFOwnScript.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Get-MFProjectTemplate'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #Stand-in templates, with a known history, read through $mockPsScriptRoot
    . (Join-Path $projectRoot 'tests/fixtures/TemplateFixture.ps1')
    $mockPsScriptRoot = New-MFTemplateFixture -Root (Join-Path $TestDrive 'mf')

    $statusOf = { param($Results, $Wanted) $Results.Where({ $_.Path -eq $Wanted }, 'First')[0] }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFProjectTemplate statuses' {
    BeforeAll{
        $project = New-MFTemplateProject -Root $TestDrive -Name 'statuses' -Files @{
            '.github/workflows/pesterTest.yml'      = 'name: pester v2'
            '.github/workflows/buildandrelease.yml' = 'name: release v1'
            '.github/PULL_REQUEST_TEMPLATE.md'      = 'my own template'
            'scripts/Invoke-MFPester.ps1'           = '#pester script v1'
        }
        $results = @(Get-MFProjectTemplate -ModulePath $project)
    }

    It 'Should be Current when it matches this ModuleForge''s template' {
        (& $statusOf $results '.github/workflows/pesterTest.yml').Status | Should -Be 'Current'
    }

    It 'Should be Outdated, with the last release that had it, when it matches an earlier template' {
        $release = & $statusOf $results '.github/workflows/buildandrelease.yml'
        $release.Status | Should -Be 'Outdated'
        $release.Version | Should -Be '1.4.1'
        (& $statusOf $results 'scripts/Invoke-MFPester.ps1').Status | Should -Be 'Outdated'
    }

    It 'Should be Customised when it matches no template' {
        (& $statusOf $results '.github/PULL_REQUEST_TEMPLATE.md').Status | Should -Be 'Customised'
    }

    It 'Should be Missing when a required file isn''t there' {
        (& $statusOf $results 'buildTest/Module.Build.Tests.ps1').Status | Should -Be 'Missing'
    }

    It 'Should be NotEnabled for an optional workflow the project hasn''t turned on' {
        $buildTest = & $statusOf $results '.github/workflows/buildTest.yml'
        $buildTest.Status | Should -Be 'NotEnabled'
        $buildTest.Name | Should -Be 'BuildTest'
    }

    It 'Should not check a platform the project doesn''t use' {
        $results.Path | Should -Not -Contain '.azuredevops/pipelines/pesterTest.yml'
    }

    It 'Should not check rule sets the project doesn''t have' {
        $results.Path | Should -Not -Contain 'PSScriptAnalyzer/clm.psd1'
        $results.Path | Should -Not -Contain 'PSScriptAnalyzer/rules/HelpExamples/HelpExamples.psm1'
    }

    It 'Should give the same results as one JSON array, with -AsJson' {
        $json = Get-MFProjectTemplate -ModulePath $project -AsJson
        $json.TrimStart().StartsWith('[') | Should -BeTrue
        $read = @($json | ConvertFrom-Json)
        $read.Count | Should -Be $results.Count
        ($read | Where-Object Path -eq '.github/workflows/buildandrelease.yml').Version | Should -Be '1.4.1'
    }

    It 'Should give each result in the shape its schema gives, which Get-MFVersion -Schema reports' {
        $schema = (Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath 'resource/schemas/Get-MFProjectTemplate.psd1')).Schema
        $read = @(Get-MFProjectTemplate -ModulePath $project -AsJson | ConvertFrom-Json)
        @($read[0].PSObject.Properties.Name | Sort-Object) | Should -Be @($schema.items.properties.Keys | Sort-Object) -Because 'a change to the output''s fields needs its schema updated, and its Version raised'
    }

    It 'Should give the full path, and the template an update would write' {
        $release = & $statusOf $results '.github/workflows/buildandrelease.yml'
        $release.FullPath | Should -Be (Join-Path $project '.github/workflows/buildandrelease.yml')
        $release.Source | Should -BeLike '*resource*buildandrelease.yml'
    }
}

Describe 'Get-MFProjectTemplate line endings' {
    It 'Should be Current with CRLF line endings, as git gives on Windows' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'crlf' -Files @{ '.github/workflows/pesterTest.yml' = 'x' }
        [IO.File]::WriteAllText((Join-Path $project '.github/workflows/pesterTest.yml'), "name: pester v2`r`n")
        (& $statusOf @(Get-MFProjectTemplate -ModulePath $project) '.github/workflows/pesterTest.yml').Status | Should -Be 'Current'
    }
}

Describe 'Get-MFProjectTemplate pull request templates' {
    It 'Should be Current with the detailed template, and name it as what an update writes' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'detailedCurrent' -Files @{ '.github/PULL_REQUEST_TEMPLATE.md' = 'detailed template v2' }
        $template = & $statusOf @(Get-MFProjectTemplate -ModulePath $project) '.github/PULL_REQUEST_TEMPLATE.md'
        $template.Status | Should -Be 'Current'
        $template.Source | Should -BeLike '*.example'
    }

    It 'Should be Outdated with an earlier detailed template, and update it to the detailed one' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'detailedOutdated' -Files @{ '.github/PULL_REQUEST_TEMPLATE.md' = 'detailed template v1' }
        $template = & $statusOf @(Get-MFProjectTemplate -ModulePath $project) '.github/PULL_REQUEST_TEMPLATE.md'
        $template.Status | Should -Be 'Outdated'
        $template.Source | Should -BeLike '*.example'
    }
}

Describe 'Get-MFProjectTemplate platforms and rule sets' {
    It 'Should check Azure DevOps, and not GitHub, for a project with only a .github/scripts folder beside its pipelines' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'azd' -Files @{
            '.azuredevops/pipelines/pesterTest.yml' = 'name: azd pester v2'
            '.github/scripts/Send-Status.ps1'       = '#not a template'
        }
        $results = @(Get-MFProjectTemplate -ModulePath $project)
        $results.Platform | Should -Not -Contain 'GitHub'
        (& $statusOf $results '.azuredevops/pipelines/buildTest.yml').Status | Should -Be 'NotEnabled'
    }

    It 'Should check the rule sets in the project''s PSScriptAnalyzer folder' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'rules' -Files @{
            'PSScriptAnalyzer/rules/HelpExamples/HelpExamples.psm1' = '#help examples v1'
            'PSScriptAnalyzer/clm.psd1'                             = '@{ clm = 2 }'
        }
        $results = @(Get-MFProjectTemplate -ModulePath $project)
        (& $statusOf $results 'PSScriptAnalyzer/rules/HelpExamples/HelpExamples.psm1').Status | Should -Be 'Outdated'
        (& $statusOf $results 'PSScriptAnalyzer/clm.psd1').Status | Should -Be 'Current'
    }

    It 'Should throw without a ModuleForge config' {
        $notProject = Join-Path $TestDrive 'notProject'
        $null = New-Item -ItemType Directory -Path $notProject
        { Get-MFProjectTemplate -ModulePath $notProject } | Should -Throw '*No ModuleForge config*'
    }
}

Describe 'Get-MFProjectTemplate with ModuleForge''s own templates' {
    It 'Should find every file a new GitHub project gets Current' {
        $realRoot = $sourcePath
        $project = New-MFTemplateProject -Root $TestDrive -Name 'real'
        $catalog = Get-MFTemplateCatalog -ResourceFolder (Join-Path $realRoot 'resource')
        foreach($template in $catalog.Where({ $_.Platform -in 'GitHub','Any' -and !$_.Optional -and $_.Kind -ne 'ProjectRule' }))
        {
            $destination = Join-Path $project $template.ProjectPath
            $null = New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force
            Copy-Item -LiteralPath $template.Source -Destination $destination
        }
        $mockPsScriptRoot = $realRoot
        $results = @(Get-MFProjectTemplate -ModulePath $project)
        $results.Where({ $_.Status -notin 'Current','NotEnabled' }).Path | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFProjectTemplate CONVENTIONS.md' {
    BeforeAll{
        $project = New-MFTemplateProject -Root $TestDrive -Name 'conventions' -Files @{ '.github/workflows/pesterTest.yml' = 'name: pester v2' }
        [PSCustomObject]@{ moduleName = 'FactModule' } | Export-Clixml (Join-Path $project 'moduleForgeConfig.xml')
        $catalog = @(Get-MFTemplateCatalog -ResourceFolder (Join-Path $mockPsScriptRoot 'resource'))
        $block = ConvertTo-MFConventionsBlock -Facts (Get-MFProjectFacts -ModulePath $project -Catalog $catalog)
        $conventions = Join-Path $project 'CONVENTIONS.md'
    }

    It 'Should be Current when its block matches the project''s settings, with CRLF line endings too' {
        [IO.File]::WriteAllText($conventions, (("# Our rules`n`n" + $block + "`n`nMore of ours.`n") -replace "`n", "`r`n"))
        $row = & $statusOf @(Get-MFProjectTemplate -ModulePath $project) 'CONVENTIONS.md'
        $row.Status | Should -Be 'Current'
        $row.Kind | Should -Be 'Conventions'
    }

    It 'Should be Outdated when the settings have changed since' {
        [IO.File]::WriteAllText($conventions, "# Our rules`n`n" + ($block -replace 'FactModule', 'OldName') + "`n")
        (& $statusOf @(Get-MFProjectTemplate -ModulePath $project) 'CONVENTIONS.md').Status | Should -Be 'Outdated'
    }

    It 'Should leave out a CONVENTIONS.md without the block, as it''s all the project''s own' {
        [IO.File]::WriteAllText($conventions, "# Our rules`n")
        @(Get-MFProjectTemplate -ModulePath $project).Path | Should -Not -Contain 'CONVENTIONS.md'
    }
}

Describe 'Get-MFProjectTemplate leftover .example files' {
    BeforeAll{
        $project = New-MFTemplateProject -Root $TestDrive -Name 'leftovers' -Files @{
            '.github/workflows/pesterTest.yml'                = 'name: pester v2'
            '.github/PULL_REQUEST_TEMPLATE.md'                = 'short template v2'
            '.github/PULL_REQUEST_TEMPLATE.md.example'        = 'detailed template v1'
            '.github/workflows/buildTest.yml.example'         = 'name: buildtest v1'
            '.github/workflows/psgalleryRelease.yml'          = 'name: psgallery v2'
            '.github/workflows/psgalleryRelease.yml.example'  = 'name: psgallery v1'
        }
        $results = @(Get-MFProjectTemplate -ModulePath $project)
    }

    It 'Should report a .example whose workflow isn''t on, saying how to turn it on' {
        $leftover = & $statusOf $results '.github/workflows/buildTest.yml.example'
        $leftover.Status | Should -Be 'Leftover'
        $leftover.Name | Should -Be 'BuildTest'
        $leftover.Note.Contains('Add-MFProjectWorkflow -Name BuildTest') | Should -BeTrue
        $leftover.FullPath | Should -Be (Join-Path $project '.github/workflows/buildTest.yml.example')
    }

    It 'Should report a .example whose workflow is on as unused' {
        $leftover = & $statusOf $results '.github/workflows/psgalleryRelease.yml.example'
        $leftover.Status | Should -Be 'Leftover'
        $leftover.Note.StartsWith('Unused') | Should -BeTrue
        (& $statusOf $results '.github/workflows/psgalleryRelease.yml').Status | Should -Be 'Current'
    }

    It 'Should name the detailed template for the pull request template''s .example' {
        $leftover = & $statusOf $results '.github/PULL_REQUEST_TEMPLATE.md.example'
        $leftover.Status | Should -Be 'Leftover'
        $leftover.Name | Should -Be 'DetailedPullRequestTemplate'
        $leftover.Note.StartsWith('Unused') | Should -BeTrue
    }

    It 'Should still report the workflow itself, and nothing for a workflow with no .example' {
        (& $statusOf $results '.github/workflows/buildTest.yml').Status | Should -Be 'NotEnabled'
        & $statusOf $results '.github/workflows/docsUpdate.yml.example' | Should -BeNullOrEmpty
        @($results.Where({ $_.Status -eq 'Leftover' })).Count | Should -Be 3
    }

    It 'Should report a .new file Update-MFProjectTemplate -WriteNew wrote, until it''s deleted' {
        $written = Join-Path $project '.github/workflows/pesterTest.yml.new'
        try{
            Set-Content -LiteralPath $written -Value 'the template'
            $merge = & $statusOf @(Get-MFProjectTemplate -ModulePath $project) '.github/workflows/pesterTest.yml.new'
            $merge.Status | Should -Be 'Merge'
            $merge.FullPath | Should -Be $written
            $merge.Note | Should -Be 'Bring across what you need to .github/workflows/pesterTest.yml, then delete it'
        }finally{
            Remove-Item -LiteralPath $written
        }
        & $statusOf @(Get-MFProjectTemplate -ModulePath $project) '.github/workflows/pesterTest.yml.new' | Should -BeNullOrEmpty
    }

    It 'Should report the CONVENTIONS.md.new Add-MFConventions -WriteNew wrote' {
        $written = Join-Path $project 'CONVENTIONS.md.new'
        try{
            Set-Content -LiteralPath $written -Value '# Conventions'
            (& $statusOf @(Get-MFProjectTemplate -ModulePath $project) 'CONVENTIONS.md.new').Status | Should -Be 'Merge'
        }finally{
            Remove-Item -LiteralPath $written
        }
    }

    It 'Should warn when git doesn''t ignore build/, and not when it does, or when the project isn''t a repository' {
        Mock Get-MFIgnoredOutput { [PSCustomObject]@{ Build = $false; Coverage = $true } }
        $null = Get-MFProjectTemplate -ModulePath $project -WarningVariable warned -WarningAction SilentlyContinue
        $warned.Count | Should -Be 1
        "$warned" | Should -Match 'Add a line to \.gitignore: /build/'
        Mock Get-MFIgnoredOutput { [PSCustomObject]@{ Build = $true; Coverage = $true } }
        $null = Get-MFProjectTemplate -ModulePath $project -WarningVariable warned -WarningAction SilentlyContinue
        $warned | Should -BeNullOrEmpty
        Mock Get-MFIgnoredOutput { throw 'not a repository' }
        $null = Get-MFProjectTemplate -ModulePath $project -WarningVariable warned -WarningAction SilentlyContinue
        $warned | Should -BeNullOrEmpty
    }

    It 'Should give every row a Note, empty when there''s nothing to do' {
        @($results | Where-Object { $_.PSObject.Properties.Name -notcontains 'Note' }).Count | Should -Be 0
        (& $statusOf $results '.github/workflows/pesterTest.yml').Note | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFProjectTemplate and a changed workflow that predates a setting' {
    BeforeAll{
        #Templates that read settings, as the real ones do
        $mockPsScriptRoot = New-MFTemplateFixture -Root (Join-Path $TestDrive 'mf-settings')
        $pesterTemplate = "name: pester v3`nrun: |`n  & `$flag 'coverageMustPass'`n  `$config.coverageTarget`n"
        [IO.File]::WriteAllText((Join-Path $mockPsScriptRoot 'resource/github/workflows/pesterTest.yml'), $pesterTemplate)
        [IO.File]::WriteAllText((Join-Path $mockPsScriptRoot 'resource/scripts/Invoke-MFPester.ps1'), "#pester script v3 `$config.coverageMustPass`n")

        $newProject = {
            param([string]$Name, [hashtable]$Config, [string]$Workflow)
            $path = New-MFTemplateProject -Root $TestDrive -Name $Name -Files @{
                '.github/workflows/pesterTest.yml' = $Workflow
                'scripts/Invoke-MFPester.ps1'      = '#my own runner'
            }
            $Config | Export-Clixml -LiteralPath (Join-Path $path 'moduleForgeConfig.xml')
            $path
        }
        $ownWorkflow = "name: my pester`nrun: |`n  `$config.coverageTarget`n"
    }

    It 'Should name a setting the project sets, that the template reads and its own workflow doesn''t' {
        $project = & $newProject 'unread' @{ moduleName = 'x'; coverageMustPass = $true; coverageTarget = 80 } $ownWorkflow
        $row = & $statusOf @(Get-MFProjectTemplate -ModulePath $project) '.github/workflows/pesterTest.yml'
        $row.Status | Should -Be 'Customised'
        $row.Note | Should -BeLike "Doesn't read coverageMustPass, which this project sets and ModuleForge's template reads, so it does nothing here.*Update-MFProjectTemplate -WriteNew*"
        $row.Note | Should -Not -BeLike '*coverageTarget*'
    }

    It 'Should have no Note when the project hasn''t set it' -ForEach @(
        @{ Name = 'unset'; Config = @{ moduleName = 'x'; coverageTarget = 80 } }
        @{ Name = 'emptied'; Config = @{ moduleName = 'x'; coverageMustPass = @() } }
    ) {
        $project = & $newProject $Name $Config $ownWorkflow
        $row = & $statusOf @(Get-MFProjectTemplate -ModulePath $project) '.github/workflows/pesterTest.yml'
        $row.Status | Should -Be 'Customised'
        $row.Note | Should -BeNullOrEmpty
    }

    It 'Should have no Note when its own workflow reads the setting' {
        $project = & $newProject 'reads' @{ moduleName = 'x'; coverageMustPass = $true } "$ownWorkflow  & `$flag 'coverageMustPass'`n"
        (& $statusOf @(Get-MFProjectTemplate -ModulePath $project) '.github/workflows/pesterTest.yml').Note | Should -BeNullOrEmpty
    }

    It 'Should only check workflows, not a changed script' {
        $project = & $newProject 'script' @{ moduleName = 'x'; coverageMustPass = $true } $pesterTemplate
        $row = & $statusOf @(Get-MFProjectTemplate -ModulePath $project) 'scripts/Invoke-MFPester.ps1'
        $row.Status | Should -Be 'Customised'
        $row.Note | Should -BeNullOrEmpty
    }
}
