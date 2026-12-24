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
        'Get-MFChangeLogPrefix.ps1'
        'Get-MFProjectFacts.ps1'
        'Get-MFCheckSetting.ps1'
        'ConvertTo-MFConventionsBlock.ps1'
        'Get-MFIgnoredOutput.ps1'
        'Get-MFProjectTemplate.ps1'
        'Update-MFConventionsBlock.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
        'Get-MFMovedScript.ps1'
        'Get-MFOwnScript.ps1'
        'Move-MFProjectScript.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Update-MFProjectTemplate'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #Stand-in templates, with a known history, read through $mockPsScriptRoot
    . (Join-Path $projectRoot 'tests/fixtures/TemplateFixture.ps1')
    $mockPsScriptRoot = New-MFTemplateFixture -Root (Join-Path $TestDrive 'mf')

    $textOf = { param($Project, $Path) ([IO.File]::ReadAllText((Join-Path $Project $Path))).TrimEnd() }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Update-MFProjectTemplate' {
    BeforeAll{
        $project = New-MFTemplateProject -Root $TestDrive -Name 'update' -Files @{
            '.github/workflows/pesterTest.yml'      = 'name: pester v2'
            '.github/workflows/buildandrelease.yml' = 'name: release v1'
            '.github/PULL_REQUEST_TEMPLATE.md'      = 'my own template'
        }
        $results = @(Update-MFProjectTemplate -ModulePath $project -WarningVariable warnings -InformationVariable information)
    }

    It 'Should replace an Outdated file with this ModuleForge''s template' {
        & $textOf $project '.github/workflows/buildandrelease.yml' | Should -Be 'name: release v2'
        $results.Where({ $_.Path -eq '.github/workflows/buildandrelease.yml' }).Action | Should -Be 'Updated'
        $results.Where({ $_.Path -eq '.github/workflows/buildandrelease.yml' }).Was | Should -Be 'Outdated (1.4.1)'
    }

    It 'Should add a Missing file, making its folder' {
        & $textOf $project 'scripts/Invoke-MFPester.ps1' | Should -Be '#pester script v2'
        & $textOf $project 'buildTest/Module.Build.Tests.ps1' | Should -Be '#build test v2'
        $results.Where({ $_.Path -eq 'scripts/Invoke-MFPester.ps1' }).Action | Should -Be 'Added'
    }

    It 'Should keep a Customised file as it is, with no .new file and no warning' {
        & $textOf $project '.github/PULL_REQUEST_TEMPLATE.md' | Should -Be 'my own template'
        Test-Path (Join-Path $project '.github/PULL_REQUEST_TEMPLATE.md.new') | Should -BeFalse
        $kept = $results.Where({ $_.Path -eq '.github/PULL_REQUEST_TEMPLATE.md' })
        $kept.Action | Should -Be 'Kept'
        $kept.Was | Should -Be 'Customised'
        $warnings | Should -BeNullOrEmpty
    }

    It 'Should say once how many files it kept, and how to compare them' {
        $kept = @($information.Where({ $_.Tags -contains 'Kept' }))
        $kept.Count | Should -Be 1
        "$($kept[0].MessageData)" | Should -Be "1 file has your changes, so it's kept as it is. Add -WriteNew to write ModuleForge's template beside each as a .new file, to compare"
    }

    It 'Should leave a Current file alone, and not turn on optional workflows' {
        $results.Path | Should -Not -Contain '.github/workflows/pesterTest.yml'
        Test-Path (Join-Path $project '.github/workflows/buildTest.yml') | Should -BeFalse
    }

    It 'Should leave the project Current, apart from what has your changes' {
        $after = @(Get-MFProjectTemplate -ModulePath $project)
        $after.Where({ $_.Status -notin 'Current','NotEnabled' }).Path | Should -Be @('.github/PULL_REQUEST_TEMPLATE.md')
    }

    It 'Should do nothing more when run again' {
        @(Update-MFProjectTemplate -ModulePath $project).Where({ $_.Action -ne 'Kept' }) | Should -BeNullOrEmpty
    }
}

Describe 'Update-MFProjectTemplate -WriteNew' {
    BeforeAll{
        $project = New-MFTemplateProject -Root $TestDrive -Name 'writeNew' -Files @{
            '.github/workflows/buildandrelease.yml' = 'name: release v1'
            '.github/PULL_REQUEST_TEMPLATE.md'      = 'my own template'
        }
        $results = @(Update-MFProjectTemplate -ModulePath $project -WriteNew -WarningVariable warnings -InformationVariable information)
    }

    It 'Should write the template beside a Customised file as .new, leaving the file as it is' {
        & $textOf $project '.github/PULL_REQUEST_TEMPLATE.md' | Should -Be 'my own template'
        & $textOf $project '.github/PULL_REQUEST_TEMPLATE.md.new' | Should -Be 'short template v2'
        $results.Where({ $_.Path -eq '.github/PULL_REQUEST_TEMPLATE.md' }).Action | Should -Be 'WroteNewBeside'
    }

    It 'Should still update the other files' {
        $results.Where({ $_.Path -eq '.github/workflows/buildandrelease.yml' }).Action | Should -Be 'Updated'
    }

    It 'Should warn and inform about nothing, as the .new files were asked for' {
        $warnings | Should -BeNullOrEmpty
        $information.Where({ $_.Tags -contains 'Kept' }) | Should -BeNullOrEmpty
    }
}

Describe 'Update-MFProjectTemplate keeps the detailed pull request template' {
    It 'Should update an earlier detailed template to the detailed one, not the short one' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'detailed' -Files @{ '.github/PULL_REQUEST_TEMPLATE.md' = 'detailed template v1' }
        $null = Update-MFProjectTemplate -ModulePath $project
        & $textOf $project '.github/PULL_REQUEST_TEMPLATE.md' | Should -Be 'detailed template v2'
    }
}

Describe 'Update-MFProjectTemplate -WhatIf' {
    It 'Should change nothing' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'whatIf' -Files @{
            '.github/workflows/buildandrelease.yml' = 'name: release v1'
            '.github/PULL_REQUEST_TEMPLATE.md'      = 'my own template'
        }
        $null = Update-MFProjectTemplate -ModulePath $project -WriteNew -WhatIf
        & $textOf $project '.github/workflows/buildandrelease.yml' | Should -Be 'name: release v1'
        Test-Path (Join-Path $project '.github/PULL_REQUEST_TEMPLATE.md.new') | Should -BeFalse
        Test-Path (Join-Path $project 'scripts') | Should -BeFalse
    }
}

Describe 'Update-MFProjectTemplate CONVENTIONS.md' {
    It 'Should bring only the block up to date, keeping the rest of the file and its line endings' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'conventions' -Files @{ '.github/workflows/pesterTest.yml' = 'name: pester v2' }
        [PSCustomObject]@{ moduleName = 'FactModule' } | Export-Clixml (Join-Path $project 'moduleForgeConfig.xml')
        $catalog = @(Get-MFTemplateCatalog -ResourceFolder (Join-Path $mockPsScriptRoot 'resource'))
        $block = ConvertTo-MFConventionsBlock -Facts (Get-MFProjectFacts -ModulePath $project -Catalog $catalog)
        $conventions = Join-Path $project 'CONVENTIONS.md'
        [IO.File]::WriteAllText($conventions, (("# Our rules`n`n" + ($block -replace 'FactModule', 'OldName') + "`n`nMore of ours.`n") -replace "`n", "`r`n"))
        $result = @(Update-MFProjectTemplate -ModulePath $project).Where({ $_.Path -eq 'CONVENTIONS.md' })
        $result.Action | Should -Be 'Updated'
        $text = [IO.File]::ReadAllText($conventions)
        $text.StartsWith("# Our rules`r`n") | Should -BeTrue
        $text.Contains("More of ours.`r`n") | Should -BeTrue
        $text.Contains('OldName') | Should -BeFalse
        $text.Contains(($block -replace "`n", "`r`n")) | Should -BeTrue
        @(Get-MFProjectTemplate -ModulePath $project).Where({ $_.Path -eq 'CONVENTIONS.md' }).Status | Should -Be 'Current'
    }
}

Describe 'Update-MFProjectTemplate leftover .example files' {
    It 'Should warn about each, saying what to do, and delete nothing' {
        $project = New-MFTemplateProject -Root $TestDrive -Name 'leftover' -Files @{
            '.github/workflows/pesterTest.yml'        = 'name: pester v2'
            '.github/PULL_REQUEST_TEMPLATE.md'        = 'short template v2'
            '.github/workflows/buildTest.yml.example' = 'name: buildtest v1'
        }
        $result = @(Update-MFProjectTemplate -ModulePath $project -WarningVariable warned 3>$null)
        Test-Path (Join-Path $project '.github/workflows/buildTest.yml.example') | Should -BeTrue
        $result.Path | Should -Not -Contain '.github/workflows/buildTest.yml.example'
        "$warned".Contains('.github/workflows/buildTest.yml.example is left from an earlier ModuleForge') | Should -BeTrue
        "$warned".Contains('Add-MFProjectWorkflow -Name BuildTest') | Should -BeTrue
    }
}

Describe 'Update-MFProjectTemplate and scripts that have moved' {
    BeforeAll{
        #ModuleForge's real templates, and a history that has each script at the top of scripts/, as 1.6 had them
        $realCatalog = @(Get-MFTemplateCatalog -ResourceFolder (Join-Path $sourcePath 'resource'))
        $mockPsScriptRoot = Join-Path $TestDrive 'mf-moved'
        $null = New-Item -ItemType Directory -Path $mockPsScriptRoot
        Copy-Item -LiteralPath (Join-Path $sourcePath 'resource') -Destination $mockPsScriptRoot -Recurse
        $oldText = '#from 1.6'
        $scratch = Join-Path $TestDrive 'old.txt'
        [IO.File]::WriteAllText($scratch, $oldText)
        $oldHash = Get-MFTemplateHash -Path $scratch
        $names = 'Get-MFCommitSummary.ps1','Test-MFDependencyRecord.ps1','New-MFReleaseIdentity.ps1','Test-MFReleaseChecksum.ps1'
        $entries = foreach($path in @($names | ForEach-Object { "scripts/$_" }) + '.github/workflows/buildandrelease.yml','.github/workflows/scriptAnalyzerLintReport.yml'){ "    '$path' = @{ '$oldHash' = '1.6.0', '1.6.1' }" }
        Set-Content -LiteralPath (Join-Path $mockPsScriptRoot 'resource/templateHistory.psd1') -Value (@('@{') + $entries + '}')

        $newProject = {
            param([string]$Name, [hashtable]$Change = @{})
            $files = @{ '.github/workflows/buildandrelease.yml' = $oldText; '.github/workflows/scriptAnalyzerLintReport.yml' = $oldText; 'scripts/My-Own.ps1' = '#mine' }
            foreach($script in $names){ $files["scripts/$script"] = $oldText }
            foreach($path in $Change.Keys){ $files[$path] = $Change[$path] }
            New-MFTemplateProject -Root $TestDrive -Name $Name -Files $files
        }
    }

    It 'Should leave a project with every script its updated workflows call, and nothing that isn''t called, in one run' {
        $project = & $newProject 'moved-all'
        $null = Update-MFProjectTemplate -ModulePath $project
        foreach($path in 'scripts/pull-request/Get-MFCommitSummary.ps1','scripts/release-checks/Test-MFDependencyRecord.ps1')
        {
            Get-MFTemplateHash -Path (Join-Path $project $path) | Should -Be (Get-MFTemplateHash -Path $realCatalog.Where({ $_.ProjectPath -eq $path })[0].Source)
        }
        foreach($script in $names){ Join-Path $project "scripts/$script" | Should -Not -Exist }
        Join-Path $project 'scripts/signing' | Should -Not -Exist
        Join-Path $project 'scripts/My-Own.ps1' | Should -Exist
        @(Get-MFWorkflowScript -ModulePath $project -Catalog $realCatalog).Where({ !$_.Exists }) | Should -BeNullOrEmpty
        #And nothing left for a second run
        @(Update-MFProjectTemplate -ModulePath $project) | Should -BeNullOrEmpty
    }

    It 'Should leave a changed workflow working, with the old script it calls still there' {
        $mine = "#changed`n- run: ./scripts/Test-MFDependencyRecord.ps1"
        $project = & $newProject 'moved-customised' @{ '.github/workflows/buildandrelease.yml' = $mine }
        $null = Update-MFProjectTemplate -ModulePath $project -WarningVariable warned
        & $textOf $project '.github/workflows/buildandrelease.yml' | Should -Be $mine
        & $textOf $project 'scripts/Test-MFDependencyRecord.ps1' | Should -Be $oldText
        "$warned" | Should -BeLike '*.github/workflows/buildandrelease.yml still calls it here*'
        Join-Path $project 'scripts/Get-MFCommitSummary.ps1' | Should -Not -Exist
    }

    It 'Should leave a script of the project''s own working, with the old one it uses still there and the new one added' {
        $project = & $newProject 'moved-own' @{ '.github/scripts/Mine.ps1' = 'Join-Path $ScriptPath ''Test-MFDependencyRecord.ps1''' }
        $null = Update-MFProjectTemplate -ModulePath $project -WarningVariable warned
        & $textOf $project 'scripts/Test-MFDependencyRecord.ps1' | Should -Be $oldText
        Join-Path $project 'scripts/release-checks/Test-MFDependencyRecord.ps1' | Should -Exist
        "$warned" | Should -BeLike '*.github/scripts/Mine.ps1 names it, so it stays here*'
        #Once it has the new path, the next run clears the old one
        [IO.File]::WriteAllText((Join-Path $project '.github/scripts/Mine.ps1'), 'Join-Path $ScriptPath ''release-checks/Test-MFDependencyRecord.ps1''')
        (Update-MFProjectTemplate -ModulePath $project).Action | Should -Be 'Deleted'
    }

    It 'Should keep a script''s changes as it moves' {
        $project = & $newProject 'moved-changed' @{ 'scripts/Get-MFCommitSummary.ps1' = '#my changes' }
        $null = Update-MFProjectTemplate -ModulePath $project
        & $textOf $project 'scripts/pull-request/Get-MFCommitSummary.ps1' | Should -Be '#my changes'
        Join-Path $project 'scripts/Get-MFCommitSummary.ps1' | Should -Not -Exist
    }

    It 'Should move and delete nothing with -WhatIf' {
        $project = & $newProject 'moved-whatif'
        $before = (Get-ChildItem $project -Recurse -File).FullName
        Update-MFProjectTemplate -ModulePath $project -WhatIf | Should -BeNullOrEmpty
        (Get-ChildItem $project -Recurse -File).FullName | Should -Be $before
    }
}
