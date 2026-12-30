[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Get-MFTemplateCatalog'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #ModuleForge's own resources, so the tests check what really ships
    $catalog = @(Get-MFTemplateCatalog -ResourceFolder (Join-Path $sourcePath 'resource'))
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFTemplateCatalog' {
    It 'Should list each path once' {
        @($catalog.ProjectPath | Select-Object -Unique).Count | Should -Be $catalog.Count
    }

    It 'Should list the required <Path>' -ForEach @(
        @{ Path = '.github/workflows/buildandrelease.yml'; Platform = 'GitHub'; Kind = 'Workflow' }
        @{ Path = '.github/workflows/pesterTest.yml'; Platform = 'GitHub'; Kind = 'Workflow' }
        @{ Path = '.github/PULL_REQUEST_TEMPLATE.md'; Platform = 'GitHub'; Kind = 'PullRequestTemplate' }
        @{ Path = '.azuredevops/pipelines/buildAndRelease.yml'; Platform = 'AzureDevOps'; Kind = 'Workflow' }
        @{ Path = '.azuredevops/pull_request_template.md'; Platform = 'AzureDevOps'; Kind = 'PullRequestTemplate' }
        @{ Path = 'scripts/Invoke-MFPester.ps1'; Platform = 'Any'; Kind = 'Script' }
        @{ Path = 'buildTest/Module.Build.Tests.ps1'; Platform = 'Any'; Kind = 'BuildTest' }
        @{ Path = 'PSScriptAnalyzer/clm.psd1'; Platform = 'Any'; Kind = 'ProjectRule' }
    ) {
        $entry = $catalog.Where({ $_.ProjectPath -eq $Path })[0]
        $entry | Should -Not -BeNullOrEmpty
        $entry.Platform | Should -Be $Platform
        $entry.Kind | Should -Be $Kind
        $entry.Optional | Should -BeFalse
        Test-Path -LiteralPath $entry.Source | Should -BeTrue
    }

    It 'Should name each optional workflow for Add-MFProjectWorkflow' {
        $optional = $catalog.Where({ $_.Optional })
        $optional.Name | Sort-Object -Unique | Should -Be @('BuildTest','DocsUpdate','ProjectRules','PSGalleryRelease','ReleaseHandover')
        ($optional.Where({ $_.Platform -eq 'AzureDevOps' })).Name | Sort-Object | Should -Be @('BuildTest','ProjectRules','ReleaseHandover')
    }

    It 'Should give Add-MFProjectWorkflow''s -Name every choice the catalog has, and no others' {
        $workflowPath = Join-Path $sourcePath 'functions/scaffold/Add-MFProjectWorkflow.ps1'
        $names = ([ScriptBlock]::Create((Get-Content -LiteralPath $workflowPath -Raw))).Ast.FindAll({ param($a) $a -is [Management.Automation.Language.ParameterAst] -and $a.Name.VariablePath.UserPath -eq 'Name' }, $true)[0].Attributes.Where({ $_.TypeName.Name -eq 'ValidateSet' })[0].PositionalArguments.Value
        $expected = @($catalog.Where({ $_.Name }).Name) + @($catalog.Alternative.Name) | Sort-Object -Unique
        $names | Sort-Object | Should -Be $expected
    }

    It 'Should give the pull request template the detailed one as its alternative, on both platforms' {
        foreach($path in '.github/PULL_REQUEST_TEMPLATE.md','.azuredevops/pull_request_template.md')
        {
            $entry = $catalog.Where({ $_.ProjectPath -eq $path })[0]
            $entry.Alternative.Name | Should -Be 'DetailedPullRequestTemplate'
            $entry.Name | Should -Be 'PullRequestTemplate'
            $entry.Alternative.Source | Should -BeLike '*.example'
            $entry.Source | Should -Not -BeLike '*.example'
        }
    }

    It 'Should give <Path> a template for each ReleaseBehaviour that New-MFProject and Update-MFProject take' -ForEach @(
        @{ Path = '.github/workflows/releaseModule.yml' }
        @{ Path = '.azuredevops/pipelines/releaseModule.yml' }
    ) {
        $entry = $catalog.Where({ $_.ProjectPath -eq $Path })
        $entry | Should -HaveCount 1
        $entry[0].Optional | Should -BeFalse
        $entry[0].Name | Should -BeNullOrEmpty -Because 'Add-MFProjectWorkflow can''t turn it on'
        $entry[0].Source | Should -BeLike '*releaseModule.yml'
        foreach($command in 'New-MFProject', 'Update-MFProject')
        {
            $ast = [ScriptBlock]::Create((Get-Content -LiteralPath (Join-Path $sourcePath "functions/scaffold/$command.ps1") -Raw)).Ast
            $names = $ast.FindAll({ param($a) $a -is [Management.Automation.Language.ParameterAst] -and $a.Name.VariablePath.UserPath -eq 'ReleaseBehaviour' }, $true)[0].Attributes.Where({ $_.TypeName.Name -eq 'ValidateSet' })[0].PositionalArguments.Value
            @($entry[0].Variants.Keys) | Should -BeExactly $names
        }
        #Each file says which it is, on the line Build and Release reads
        foreach($name in $entry[0].Variants.Keys){ Get-Content -LiteralPath $entry[0].Variants[$name] | Should -Contain "# ReleaseBehaviour: $name" }
    }

    It 'Should give each Project Rules file its rule set' {
        $rules = $catalog.Where({ $_.Kind -eq 'ProjectRule' })
        $rules.RuleSet | Sort-Object | Should -Be @('ArrayAddition','CLM','Compatibility','Complexity','Contract','CrossPlatform','DynamicCode','ErrorHygiene','HelpExamples','Modernize','NestedFunctions','PesterIntegrity','Pitfalls','Placeholders','SecretsScan','Suppressions','Verbosity')
    }

    It 'Should leave out BuildDependencies.psd1, as its pins belong to the project' {
        $catalog.ProjectPath | Should -Not -Contain 'BuildDependencies.psd1'
    }
}

Describe 'Get-MFTemplateCatalog OnlyIfCalled' {
    BeforeAll{
        #Each workflow in a project of its own, with none of the scripts, so what it calls is read from the templates
        $callsOf = @{}
        #releaseModule.yml's SimpleSign version is one more, as a project has it in the plain one's place
        $workflows = @($catalog.Where({ $_.Kind -eq 'Workflow' }).ForEach({ @{ Path = $_.ProjectPath; Source = $_.Source; Name = $_.ProjectPath } }))
        $workflows += @($catalog.Where({ $_.Variants }).ForEach({ @{ Path = $_.ProjectPath; Source = $_.Variants['SimpleSign']; Name = "$($_.ProjectPath)|SimpleSign" } }))
        foreach($workflow in $workflows)
        {
            $project = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
            $file = Join-Path $project $workflow.Path
            $null = New-Item -ItemType Directory -Path (Split-Path $file -Parent) -Force
            Copy-Item -LiteralPath $workflow.Source -Destination $file
            $callsOf[$workflow.Name] = @((Get-MFWorkflowScript -ModulePath $project -Catalog $catalog).Path)
        }
        $signing = $callsOf.Keys.Where({ $_ -like '*|SimpleSign' }).ForEach({ $callsOf[$_] }) | Select-Object -Unique
        $others = $callsOf.Keys.Where({ $_ -notlike '*|SimpleSign' }).ForEach({ $callsOf[$_] }) | Select-Object -Unique
        $marked = $catalog.Where({ $_.OnlyIfCalled })
    }

    It 'Should mark each script in a subfolder, and only those' {
        $marked.ProjectPath | Sort-Object | Should -Be @($catalog.Where({ $_.ProjectPath -like 'scripts/*/*' }).ProjectPath | Sort-Object)
        $catalog.Where({ $_.ProjectPath -eq 'scripts/Invoke-MFPester.ps1' })[0].OnlyIfCalled | Should -BeFalse
    }

    It 'Should have a workflow that calls each marked one, or no project would ever get it' {
        foreach($path in $marked.ProjectPath){ $signing + $others | Should -Contain $path }
    }

    It 'Should keep in signing/ only what SimpleSign''s releaseModule.yml calls' {
        $signing | Should -Not -BeNullOrEmpty
        $others | Where-Object { $_ -like 'scripts/signing/*' } | Should -BeNullOrEmpty
    }

    It 'Should have a template for every script a workflow calls' {
        foreach($path in $signing + $others){ $catalog.ProjectPath | Should -Contain $path }
    }
}
