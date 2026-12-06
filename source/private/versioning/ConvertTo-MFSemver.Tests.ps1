[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'ConvertTo-MFSemver'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'ConvertTo-MFSemver' {
    It 'Should read <Text> as <Expected>' -ForEach @(
        @{ Text = '1.2.3'; Expected = '1.2.3' }
        @{ Text = 'v1.2.3'; Expected = '1.2.3' }
        @{ Text = 'v0.0.0'; Expected = '0.0.0' }
        @{ Text = 'v1.5.0-prev008'; Expected = '1.5.0-prev008' }
        @{ Text = 'v1.0.0-alpha.1'; Expected = '1.0.0-alpha.1' }
        @{ Text = 'v1.0.0-0.3.7'; Expected = '1.0.0-0.3.7' }
        @{ Text = 'v1.0.0+20130313144700'; Expected = '1.0.0+20130313144700' }
        @{ Text = 'v1.0.0-beta+exp.sha.5114f85'; Expected = '1.0.0-beta+exp.sha.5114f85' }
    ) {
        (ConvertTo-MFSemver -InputObject $Text).ToString() | Should -Be $Expected
    }

    It 'Should give nothing for <Text>, <Why>' -ForEach @(
        @{ Text = '1'; Why = 'a major version alone, which [semver] reads as 1.0.0' }
        @{ Text = 'v1.5'; Why = 'no patch, which [semver] reads as 1.5.0' }
        @{ Text = '1.2.3.4'; Why = 'a .NET four-part version' }
        @{ Text = 'v1.2.3.0'; Why = 'a .NET four-part version with a v' }
        @{ Text = '01.2.3'; Why = 'a leading zero, which [semver] allows' }
        @{ Text = '1.02.3'; Why = 'a leading zero in the minor version' }
        @{ Text = 'v1.0.0-01'; Why = 'a leading zero in a numeric prerelease identifier' }
        @{ Text = 'v1.0.0-'; Why = 'an empty prerelease' }
        @{ Text = 'v1.0.0-prev..1'; Why = 'an empty prerelease identifier' }
        @{ Text = 'v1.0.0-a_b'; Why = 'a character semantic versions do not allow' }
        @{ Text = 'v1.0.0+'; Why = 'empty build metadata' }
        @{ Text = 'V1.0.0'; Why = 'a capital V, which is not the ModuleForge prefix' }
        @{ Text = 'vv1.0.0'; Why = 'two prefixes' }
        @{ Text = ' 1.0.0'; Why = 'surrounding space' }
        @{ Text = '1.0.0garbage'; Why = 'trailing text' }
        @{ Text = "1.0.0`n"; Why = 'a trailing line break' }
        @{ Text = 'release-notes'; Why = 'a tag that is not a version' }
        @{ Text = '99999999999.0.0'; Why = 'a number too big for a version' }
        @{ Text = ''; Why = 'empty text' }
        @{ Text = 'v1.0.0-x-y-z.--'; Why = 'valid by the specification, but more than PowerShell''s [semver] can hold, so not usable as a version' }
    ) {
        ConvertTo-MFSemver -InputObject $Text | Should -BeNullOrEmpty
    }

    It 'Should take text from the pipeline, and give only the semantic versions' {
        $result = @('v1.5.0','v1.5','tag','v1.2.3.4','v1.4.1-prev001' | ConvertTo-MFSemver)
        $result.ForEach{ $_.ToString() } | Should -Be @('1.5.0','1.4.1-prev001')
    }

    It 'Should return semver objects, that compare as versions' {
        $result = ConvertTo-MFSemver -InputObject 'v1.10.0'
        $result | Should -BeOfType [semver]
        $result -gt (ConvertTo-MFSemver -InputObject 'v1.9.0') | Should -BeTrue
    }
}
