# NOTE: This lives in the dedicated /tests folder as what it checks is the Build and Release workflow templates
# (source/resource), and ModuleForge's own copy, which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $workflows = @(
        @{ Name = 'GitHub template'; Path = Join-Path $projectRoot 'source/resource/github/workflows/buildandrelease.yml' }
        @{ Name = 'Azure DevOps template'; Path = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines/buildAndRelease.yml' }
        @{ Name = 'ModuleForge''s own workflow'; Path = Join-Path $projectRoot '.github/workflows/buildandrelease.yml' }
    )
}

Describe 'Build and Release release notes in the <Name>' -ForEach $workflows {
    BeforeAll{
        $text = Get-Content -Path $Path -Raw
    }

    It 'Should describe a stable release''s whole series, with -FromLastStable' {
        $text | Should -Match 'get-mfGitChangeLog -FromLastStable'
    }

    It 'Should keep -FromLastTag for prereleases' {
        $text | Should -Match 'get-mfGitChangeLog -fromLastTag'
    }

    It 'Should decide by whether the version being built is stable, so a rerun of a stable release is covered too' {
        $text | Should -Match '\$isStableRelease = !\(\[semver\]"\$nextVersion"\)\.PreReleaseLabel'
    }

    It 'Should fall back with a warning, not fail, when the pinned ModuleForge has no -FromLastStable' {
        $text | Should -Match "Parameters\.ContainsKey\('FromLastStable'\)"
        $text | Should -Match 'write-warning .This ModuleForge has no Get-MFGitChangeLog -FromLastStable'
    }

    It 'Should build the changelog once' {
        ([regex]::Matches($text, 'get-mfGitChangeLog -(fromLastTag|FromLastStable)')).Count | Should -Be 2
    }
}
