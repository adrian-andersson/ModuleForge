[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ConvertTo-MFSemver.ps1'
        'Get-MFGitVersionTag.ps1'
    )
    $dependencies.ForEach{ . $_ }
    . (join-path -path $projectRoot -childPath 'tests/fixtures/GitRepoFixture.ps1')

    #Load This File
    $functionName = 'Get-MFReleasedFunctionName'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $released = New-MFTestGitRepo -History @(
        @{ Message = 'feat: first'; Files = @{ 'source/functions/Get-Old.ps1' = 'function Get-Old {}'; 'source/private/Get-Helper.ps1' = 'function Get-Helper {}'; 'README.md' = 'readme' } }
        @{ Message = 'feat: second'; Tag = 'v1.0.0'; Files = @{ 'source/functions/reports/Get-Moved.ps1' = 'function Get-Moved {}' } }
        @{ Message = 'feat: after the release'; Files = @{ 'source/functions/Get-New.ps1' = 'function Get-New {}' } }
    )
    $untagged = New-MFTestGitRepo -History @(
        @{ Message = 'feat: first'; Files = @{ 'source/functions/Get-Old.ps1' = 'function Get-Old {}' } }
    )
}

AfterAll{
    foreach($repo in $released, $untagged){ if($repo){ Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction Ignore } }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFReleasedFunctionName' {
    It 'Should return the last version tag and the function files it had, by name, in any folder' {
        $result = Get-MFReleasedFunctionName -ProjectRoot $released
        $result.Tag | Should -Be 'v1.0.0'
        @($result.Names | Sort-Object) | Should -Be @('Get-Helper', 'Get-Moved', 'Get-Old')
    }

    It 'Should leave out a function added after the tag' {
        (Get-MFReleasedFunctionName -ProjectRoot $released).Names.Contains('Get-New') | Should -BeFalse
    }

    It 'Should match names in any case' {
        (Get-MFReleasedFunctionName -ProjectRoot $released).Names.Contains('get-old') | Should -BeTrue
    }

    It 'Should return no tag and no names before the first release' {
        $result = Get-MFReleasedFunctionName -ProjectRoot $untagged
        $result.Tag | Should -BeNullOrEmpty
        $result.Names.Count | Should -Be 0
    }

    It 'Should go back to the folder it was called from' {
        $before = (Get-Location).Path
        $null = Get-MFReleasedFunctionName -ProjectRoot $released
        (Get-Location).Path | Should -Be $before
    }
}
