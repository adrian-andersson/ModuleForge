[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ConvertTo-MFSemver.ps1'
        'Get-MFNextRelease.ps1'
        'Get-MFRemoteVersionTag.ps1'
    )
    $dependencies.ForEach{ . $_ }
    $context = @{ Root = $TestDrive; NewResult = { param($Step, $Status, $Summary, $Detail, $Suggestion) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail; Suggestion = $Suggestion } } }
    $newTag = { param([string]$Version) [PSCustomObject]@{ Tag = "v$Version"; Version = [semver]$Version } }
}

Describe 'Get-MFPreFlightNextReleaseResult' {
    BeforeAll{
        Mock Get-MFNextRelease { [PSCustomObject]@{ Summary = 'Next Prerelease. 1 new feature'; Latest = 'v1.2.0-prev003' } }
    }

    It 'passes with the choice when the remote has <Case>' -ForEach @(
        @{ Case = 'nothing newer'; Versions = '1.2.0-prev003', '1.1.0' }
        @{ Case = 'an older tag that isn''t here'; Versions = @('1.0.0') }
        @{ Case = 'no answer'; Versions = @() }
    ) {
        $remoteTags = @($Versions | ForEach-Object { & $newTag $_ })
        Mock Get-MFRemoteVersionTag { $remoteTags }
        $result = Get-MFPreFlightNextReleaseResult -Context $context
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -Be 'Next Prerelease. 1 new feature'
        $result.Suggestion | Should -BeNullOrEmpty
    }

    It 'warns when the remote has a newer version, with how to get it and the choice from the tags here' {
        Mock Get-MFRemoteVersionTag { & $newTag '1.2.0'; & $newTag '1.2.0-prev004' }
        $result = Get-MFPreFlightNextReleaseResult -Context $context
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -Be 'The version tags here are behind: the remote has v1.2.0, and the newest here is v1.2.0-prev003. Run git fetch --tags, then preflight again. From the tags here: Next Prerelease. 1 new feature'
        $result.Suggestion | Should -Be 'git fetch --tags'
        $result.Detail.Latest | Should -Be 'v1.2.0-prev003'
    }

    It 'warns when there are no version tags here, and the remote has one' {
        Mock Get-MFNextRelease { [PSCustomObject]@{ Summary = 'Next Prerelease, for the first release'; Latest = $null } }
        Mock Get-MFRemoteVersionTag { & $newTag '1.2.0' }
        (Get-MFPreFlightNextReleaseResult -Context $context).Summary | Should -BeLike '*remote has v1.2.0, and there are none here*'
    }

    It 'skips when git can''t read the history' {
        Mock Get-MFNextRelease { throw 'broken' }
        Mock Get-MFRemoteVersionTag { }
        (Get-MFPreFlightNextReleaseResult -Context $context).Status | Should -Be 'Skipped'
        Should -Invoke Get-MFRemoteVersionTag -Times 0
    }
}
