[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }

    #Load This File
    $functionName = 'Get-MFGalleryVersionStatus'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFGalleryVersionStatus' {
    It 'Should warn when a newer prerelease is out and a prerelease is in use, giving the command with -Prerelease' {
        $result = Get-MFGalleryVersionStatus -Version '1.5.0-prev016' -Stable '1.4.1' -Latest '1.5.0-prev017'
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -BeLike '*1.5.0-prev017, newer than this 1.5.0-prev016*Update-PSResource ModuleForge -Prerelease*'
    }

    It 'Should warn when a prerelease is in use and its stable release is out, giving the command for stable' {
        $result = Get-MFGalleryVersionStatus -Version '1.5.0-prev017' -Stable '1.5.0' -Latest '1.5.0'
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -BeLike '*PSGallery has 1.5.0,*Update-PSResource ModuleForge updates it'
    }

    It 'Should point to the newer stable release rather than a newer prerelease, when both are out' {
        $result = Get-MFGalleryVersionStatus -Version '1.5.0-prev017' -Stable '1.5.0' -Latest '1.6.0-prev001'
        $result.Summary | Should -BeLike '*PSGallery has 1.5.0,*'
        $result.Summary.Contains('-Prerelease') | Should -BeFalse
    }

    It 'Should warn when a stable version is in use and a newer stable is out' {
        $result = Get-MFGalleryVersionStatus -Version '1.4.0' -Stable '1.4.1' -Latest '1.5.0-prev017'
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -BeLike '*1.4.1, newer than this 1.4.0*'
    }

    It 'Should pass when level with the newest, prerelease or stable' {
        (Get-MFGalleryVersionStatus -Version '1.5.0-prev017' -Stable '1.4.1' -Latest '1.5.0-prev017').Summary | Should -Be 'PSGallery has nothing newer'
        (Get-MFGalleryVersionStatus -Version '1.5.0' -Stable '1.5.0' -Latest '1.5.0').Status | Should -Be 'Passed'
    }

    It 'Should pass, mentioning a newer prerelease without warning, when on the newest stable' {
        $result = Get-MFGalleryVersionStatus -Version '1.4.1' -Stable '1.4.1' -Latest '1.5.0-prev017'
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -BeLike 'PSGallery has no newer stable version*1.5.0-prev017*Install-PSResource ModuleForge -Prerelease*'
    }

    It 'Should pass when ahead of the gallery, as a build from source or an unpromoted prerelease is' {
        $sourceBuild = Get-MFGalleryVersionStatus -Version '9.9.9' -Stable '1.4.1' -Latest '1.5.0-prev017'
        $sourceBuild.Status | Should -Be 'Passed'
        $sourceBuild.Summary | Should -BeLike "PSGallery's newest is 1.5.0-prev017, older than this*"
        (Get-MFGalleryVersionStatus -Version '1.5.0-prev018' -Stable '1.4.1' -Latest '1.5.0-prev017').Status | Should -Be 'Passed'
    }

    It 'Should work when the gallery has no stable version yet' {
        (Get-MFGalleryVersionStatus -Version '0.1.0-prev001' -Stable $null -Latest '0.1.0-prev002').Status | Should -Be 'Warning'
    }
}
