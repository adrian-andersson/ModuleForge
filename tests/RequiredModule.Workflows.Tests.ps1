# NOTE: This lives in the dedicated /tests folder as what it checks is the workflow and pipeline templates
# (source/resource), which are not discovered alongside functions.
# A module's required modules can be in other repositories than its own. PSResourceGet looks for them only in the one
# it's publishing to or installing from, so each step that does either has to leave them to what was saved.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $github = Join-Path $projectRoot 'source/resource/github/workflows'
    $azure = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines'
    $releases = @(
        @{ Name = 'GitHub'; Path = "$github/buildandrelease.yml" }
        @{ Name = 'Azure DevOps'; Path = "$azure/buildAndRelease.yml" }
    )
    $installs = @(
        @{ Name = 'GitHub Build Test'; Path = "$github/buildTest.yml.example" }
        @{ Name = 'Docs Update'; Path = "$github/docsUpdate.yml.example" }
        @{ Name = 'PSGallery Release'; Path = "$github/psgalleryRelease.yml.example" }
        @{ Name = 'Azure DevOps Build Test'; Path = "$azure/buildTest.yml.example" }
    )
}

Describe 'A module with required modules' {
    It 'is published to the local repository in <Name> without looking for them there' -ForEach $releases {
        $publish = @(Select-String -LiteralPath $Path -Pattern 'publish-psresource -repository LocalTestRepository')
        $publish | Should -HaveCount 1
        $publish.Line | Should -Match '-SkipDependenciesCheck$'
    }

    It 'is installed in <Name> with the ones saved from the repositories the project names, first on PSModulePath' -ForEach $installs {
        $text = (Get-Content -LiteralPath $Path -Raw) -replace '\r\n', "`n"
        $save = $text.IndexOf('./scripts/Install-MFBuildDependencies.ps1 -SavePath $savePath')
        $first = $text.IndexOf('$env:PSModulePath = "$($env:MF_DEPENDENCY_PATH)$([IO.Path]::PathSeparator)$($env:PSModulePath)"')
        $install = $text.IndexOf('$selectedRelease | Install-PSResource -Credential $credential -SkipDependencyCheck')
        $save | Should -BeGreaterThan 0
        $first | Should -BeGreaterThan $save
        $install | Should -BeGreaterThan $first
        [regex]::Matches($text, 'Install-PSResource -Credential').Count | Should -Be 1
    }
}