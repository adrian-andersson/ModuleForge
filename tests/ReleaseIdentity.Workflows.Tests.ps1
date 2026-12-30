# NOTE: This lives in the dedicated /tests folder as what it checks is the workflow templates (source/resource), and
# ModuleForge's own copies, which are not discovered alongside functions. The scripts each has tests of their own:
# these check the workflows use them, so each works on the release the run that started it made.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $github = 'source/resource/github/workflows'
    #Each reader on GitHub: where its run id comes from, and the step that first runs the module's code, which the check comes before
    $readers = @(
        #Build and Release starts these two by finishing, or, after a Release Handover, with its run id as an input
        @{ Name = 'Docs Update template'; Path = "$github/docsUpdate.yml.example"; RunId = 'github.event.workflow_run.id || inputs.run_id'; Scripts = './scripts/release-checks/'; FirstRun = 'Import-Module $moduleName' }
        @{ Name = 'ModuleForge''s own Docs Update'; Path = '.github/workflows/docsUpdate.yml'; RunId = 'github.event.workflow_run.id || inputs.run_id'; Scripts = './source/resource/scripts/release-checks/'; FirstRun = 'Import-Module $moduleName' }
        @{ Name = 'Build Test template'; Path = "$github/buildTest.yml.example"; RunId = 'github.event.workflow_run.id || inputs.run_id'; Scripts = './scripts/release-checks/'; FirstRun = 'Invoke-Pester -Configuration' }
        @{ Name = 'PSGallery Release template'; Path = "$github/psgalleryRelease.yml.example"; RunId = 'inputs.run_id'; Scripts = './scripts/release-checks/'; FirstRun = 'Publish-PSResource @publishSplat' }
        @{ Name = 'ModuleForge''s own PSGallery Release'; Path = '.github/workflows/psgalleryRelease_NoModuleForge.yml'; RunId = 'inputs.run_id'; Scripts = './source/resource/scripts/release-checks/'; FirstRun = 'Publish-PSResource @publishSplat' }
    ) | ForEach-Object { $_.Path = Join-Path $projectRoot $_.Path; $_ }
}


Describe 'The <Name> reads release.json' -ForEach $readers {
    BeforeAll{
        $text = (Get-Content -Path $Path -Raw) -replace '\r\n', "`n"
    }

    It 'gets it from the run that started it, through env:' {
        $text | Should -Match ("RUN_ID: \$\{\{ $([regex]::Escape($RunId)) \}\}")
        $text | Should -Match ([regex]::Escape("$($Scripts)Get-MFReleaseIdentity.ps1 -RunId `$env:RUN_ID"))
    }

    It 'may read the run''s artifacts' {
        $text | Should -Match '(?m)^      actions: (read|write)'
    }

    It 'checks the module installed against it, before any of the module''s code runs' {
        $check = $text.IndexOf("$($Scripts)Test-MFReleaseIdentity.ps1 -Path")
        $moduleCheck = [regex]::Match($text, [regex]::Escape("$($Scripts)Test-MFReleaseIdentity.ps1") + ' -Path \$\S+ -Tag \S+ -ModuleBase')
        $check | Should -BeGreaterThan 0
        $moduleCheck.Success | Should -BeTrue
        $text.IndexOf($FirstRun) | Should -BeGreaterThan $moduleCheck.Index
    }
}

Describe 'The PSGallery Release finds release.json from the tag when it''s run by hand' -ForEach ($readers | Where-Object { $_.RunId -eq 'inputs.run_id' }) {
    It 'gives the tag too, and keeps the release notes as the check when there''s none' {
        $text = (Get-Content -Path $Path -Raw) -replace '\r\n', "`n"
        $text | Should -Match ([regex]::Escape('Get-MFReleaseIdentity.ps1 -RunId $env:RUN_ID -Tag $env:tagName'))
        $text | Should -Match 'run_id:\n        description: ''Set by Build and Release'
        $text.IndexOf('Test-MFReleaseChecksum -ModuleName') | Should -BeLessThan $text.IndexOf('Get-MFReleaseIdentity.ps1 -RunId')
        $text | Should -Match 'is checked against its release notes alone'
    }
}

Describe 'Azure DevOps hands release.json on' {
    BeforeAll{
        $azureDevOps = Join-Path $PSScriptRoot '../source/resource/azureDevOps/pipelines'
        $buildAndRelease = (Get-Content -Path (Join-Path $azureDevOps 'buildAndRelease.yml') -Raw) -replace '\r\n', "`n"
        $release = (Get-Content -Path (Join-Path $azureDevOps 'finaliseRelease.yml') -Raw) -replace '\r\n', "`n"
        $buildTest = (Get-Content -Path (Join-Path $azureDevOps 'buildTest.yml.example') -Raw) -replace '\r\n', "`n"
    }

    It 'writes it beside the package, from what Azure DevOps sets as environment variables' {
        $buildAndRelease | Should -Match ([regex]::Escape('$null = New-MFReleaseIdentity @identitySplat'))
        foreach($name in 'BUILD_REPOSITORY_URI', 'BUILD_BUILDID', 'SYSTEM_JOBATTEMPT'){ $buildAndRelease | Should -Match ([regex]::Escape("`$env:$name")) }
        $buildAndRelease.IndexOf('New-MFReleaseIdentity @identitySplat') | Should -BeLessThan $buildAndRelease.IndexOf('artifact: release-package')
    }

    It 'checks it, and publishes it once the package is pushed' {
        $pushed = $release.IndexOf('Push NuGet Package to Azure Artifacts')
        $check = $release.IndexOf("displayName: 'Check the release identity'")
        $check | Should -BeGreaterThan $pushed
        $release.IndexOf('artifact: release-identity') | Should -BeGreaterThan $check
    }

    It 'is read by Build Test from the run that triggered it, and the module is checked before its tests run' {
        $buildTest | Should -Match ([regex]::Escape("if(`$env:BUILD_REASON -eq 'ResourceTrigger')"))
        $buildTest | Should -Match ([regex]::Escape('$env:RESOURCES_PIPELINE_BUILDANDRELEASE_RUNID'))
        $buildTest | Should -Match ([regex]::Escape('artifacts?artifactName=release-identity'))
        $buildTest | Should -Match ([regex]::Escape('if($identity){ $findSplat.Version = $identity.Version }'))
        $moduleCheck = $buildTest.IndexOf('./scripts/release-checks/Test-MFReleaseIdentity.ps1 -Path $identityPath -Tag $identity.Tag -ModuleBase')
        $moduleCheck | Should -BeGreaterThan 0
        $buildTest.IndexOf('Invoke-Pester -Configuration') | Should -BeGreaterThan $moduleCheck
    }
}

Describe 'GitHub''s Build Test tests the version the run released' {
    It 'finds that version in the feed, not the newest, when there''s a release.json' {
        $text = (Get-Content -Path (Join-Path $PSScriptRoot '../source/resource/github/workflows/buildTest.yml.example') -Raw) -replace '\r\n', "`n"
        $text | Should -Match ([regex]::Escape('if($identity){ $findSplat.Version = $identity.Version }'))
        $text.IndexOf('$findSplat.Version') | Should -BeLessThan $text.IndexOf('Find-PSResource @findSplat')
    }
}
