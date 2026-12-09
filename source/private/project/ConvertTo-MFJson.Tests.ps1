[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'ConvertTo-MFJson' {

    It 'writes versions, durations and dates as text' {
        $json = [PSCustomObject]@{
            Version  = [semver]'1.5.0-prev016'
            Minimum  = [version]'7.6.0'
            Duration = [TimeSpan]::FromSeconds(41)
            When     = [DateTime]::new(2026, 12, 9, 11, 6, 0, [DateTimeKind]::Utc)
            Kind     = [IO.FileAttributes]::ReadOnly
        } | ConvertTo-MFJson | ConvertFrom-Json
        $json.Version | Should -Be '1.5.0-prev016'
        $json.Minimum | Should -Be '7.6.0'
        $json.Duration | Should -Be '00:00:41'
        $json.When | Should -Be ([DateTime]::new(2026, 12, 9, 11, 6, 0, [DateTimeKind]::Utc))
        $json.Kind | Should -Be 'ReadOnly'
    }

    It 'follows objects, lists and dictionaries past the depth ConvertTo-Json stops at' {
        $deep = [PSCustomObject]@{ A = [PSCustomObject]@{ B = [PSCustomObject]@{ C = @([PSCustomObject]@{ D = [semver]'2.0.0' }) } }; Map = @{ key = @(1, 2) } }
        $json = $deep | ConvertTo-MFJson | ConvertFrom-Json
        $json.A.B.C[0].D | Should -Be '2.0.0'
        $json.Map.key | Should -Be @(1, 2)
    }

    It 'keeps a single result as an object, and several from the pipeline as an array' {
        ([PSCustomObject]@{ A = 1 } | ConvertTo-MFJson).TrimStart().StartsWith('{') | Should -BeTrue
        $many = [PSCustomObject]@{ A = 1 }, [PSCustomObject]@{ A = 2 } | ConvertTo-MFJson
        $many.TrimStart().StartsWith('[') | Should -BeTrue
        ($many | ConvertFrom-Json).A | Should -Be @(1, 2)
    }

    It 'keeps empty and single-item lists as arrays' {
        $json = [PSCustomObject]@{ None = @(); One = @('a') } | ConvertTo-MFJson
        $json | Should -Match '"None":\s*\[\s*\]'
        $json | Should -Match '"One":\s*\[\s*"a"\s*\]'
    }

    It 'writes nulls, and anything past -Depth as text' {
        $json = [PSCustomObject]@{ Empty = $null; Deep = [PSCustomObject]@{ Deeper = [PSCustomObject]@{ X = 1 } } } | ConvertTo-MFJson -Depth 2 | ConvertFrom-Json
        $json.Empty | Should -BeNullOrEmpty
        $json.Deep.Deeper | Should -BeOfType [string]
    }

    It 'keeps the rest when a property throws' {
        $item = [PSCustomObject]@{ Fine = 1 }
        $item | Add-Member -MemberType ScriptProperty -Name Broken -Value { throw 'nope' }
        $json = $item | ConvertTo-MFJson | ConvertFrom-Json
        $json.Fine | Should -Be 1
    }
}
