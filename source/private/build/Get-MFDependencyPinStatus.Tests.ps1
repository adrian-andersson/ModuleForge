[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFDependencyPinStatus'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    . (Join-Path $PSScriptRoot 'Test-MFVersionInRange.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFDependencyPinStatus' {
    #What PSResourceGet 1.2.1 installs for each, from Install-PSResource -RequiredResource against PSGallery
    It 'Should give <Expected> for <Version> with <Case>' -ForEach @(
        @{ Case = 'no pin'; Version = '1.5.0-prev011'; Pin = $null; Expected = 'Passed'; Like = '*the latest stable version' }
        @{ Case = 'no version, prereleases allowed'; Version = '1.5.0-prev011'; Pin = @{ prerelease = 'true' }; Expected = 'Passed'; Like = '*prereleases included' }
        @{ Case = 'a stable version, with no version and prereleases allowed'; Version = '1.5.0'; Pin = @{ prerelease = 'true' }; Expected = 'Warning'; Like = '1.5.0 is stable*so CI builds with the latest prerelease. Pin a stable range, such as ''`[1.5.0, 2.0.0)'', without*' }
        @{ Case = 'a stable version in a range with prerelease = ''true'''; Version = '1.5.2'; Pin = @{ version = '[1.5.0, 2.0.0)'; prerelease = 'true' }; Expected = 'Warning'; Like = '1.5.2 is stable, but BuildDependencies.psd1 pins `[1.5.0, 2.0.0) with prerelease = ''true''*the next series''s. Pin a stable range, such as ''`[1.5.2, 2.0.0)''*' }
        @{ Case = 'a stable version in a range naming a prerelease, with the key'; Version = '1.5.0'; Pin = @{ version = '[1.5.0-prev005, 2.0.0)'; prerelease = 'true' }; Expected = 'Warning'; Like = '*may be a prerelease*' }
        @{ Case = 'a stable exact version with the key, which installs only that version'; Version = '1.5.0'; Pin = @{ version = '1.5.0'; prerelease = 'true' }; Expected = 'Passed'; Like = '*the exact version*' }
        @{ Case = 'a stable version in a stable range'; Version = '1.5.0'; Pin = @{ version = '[1.3.1, 2.0.0)' }; Expected = 'Passed'; Like = '1.5.0, in BuildDependencies.psd1''s `[1.3.1, 2.0.0) pin for CI' }
        @{ Case = 'a version outside the range'; Version = '2.1.0'; Pin = @{ version = '[1.3.1, 2.0.0)' }; Expected = 'Warning'; Like = '*outside BuildDependencies.psd1*' }
        @{ Case = 'a prerelease in a range without prerelease'; Version = '1.5.0-prev011'; Pin = @{ version = '[1.3.1, 2.0.0)' }; Expected = 'Warning'; Like = '*pins `[1.3.1, 2.0.0) without prerelease = ''true'', so CI builds with the newest stable version in that range' }
        @{ Case = "prerelease = 'false'"; Version = '1.5.0-prev011'; Pin = @{ version = '[1.3.1, 2.0.0)'; prerelease = 'false' }; Expected = 'Warning'; Like = '*newest stable version*' }
        @{ Case = "prerelease = 'true'"; Version = '1.5.0-prev011'; Pin = @{ version = '[1.3.1, 2.0.0)'; prerelease = 'true' }; Expected = 'Passed'; Like = '*prereleases included*' }
        @{ Case = 'prerelease = $true'; Version = '1.5.0-prev011'; Pin = @{ version = '[1.3.1, 2.0.0)'; prerelease = $true }; Expected = 'Passed'; Like = '*prereleases included*' }
        @{ Case = 'a bare exact prerelease, which needs no prerelease key'; Version = '1.5.0-prev011'; Pin = @{ version = '1.5.0-prev011' }; Expected = 'Passed'; Like = '*the exact version*' }
        @{ Case = 'another exact version'; Version = '1.5.0-prev011'; Pin = @{ version = '1.4.1' }; Expected = 'Warning'; Like = '*pins exactly 1.4.1*' }
        @{ Case = 'a bracketed exact prerelease, which fails without the key'; Version = '1.5.0-prev011'; Pin = @{ version = '[1.5.0-prev011]' }; Expected = 'Warning'; Like = '*names a prerelease*fails if there isn''t one' }
        @{ Case = 'a range naming a prerelease, without the key'; Version = '1.5.0'; Pin = @{ version = '[1.5.0-prev005, 2.0.0)' }; Expected = 'Warning'; Like = '*names a prerelease*' }
        @{ Case = 'a range naming a prerelease, with the key'; Version = '1.5.0-prev011'; Pin = @{ version = '[1.5.0-prev005, 2.0.0)'; prerelease = 'true' }; Expected = 'Passed'; Like = '*prereleases included*' }
        @{ Case = 'a range it can''t read'; Version = '1.5.0'; Pin = @{ version = 'latest' }; Expected = 'Warning'; Like = "*'latest', which isn't a version*" }
    ) {
        $status = Get-MFDependencyPinStatus -Version $Version -Pin $Pin
        $status.Status | Should -Be $Expected
        $status.Summary | Should -BeLike $Like
    }
}
