[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory, wherever the test is
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'

    $functionName = 'Format-MFManifestList'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Format-MFManifestBlock.ps1'
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }

    #Write a list into a minimal manifest, and read it back as data
    $readList = {
        param([string]$List)
        $path = Join-Path $TestDrive "$(New-Guid).psd1"
        "@{`n$List`n}" | Set-Content -Path $path -Encoding utf8
        Import-PowerShellDataFile -Path $path
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Format-MFManifestList' {
    It 'Should write a list of dictionaries as blocks that read back in order' {
        $list = Format-MFManifestList -Name 'Entries' -Item @([ordered]@{ Name = 'First'; Direct = $true }, [ordered]@{ Name = 'Second'; Direct = $false }) -Indent '    '
        $data = & $readList $list
        $data.Entries.Name | Should -Be @('First', 'Second')
        $data.Entries[0].Direct | Should -BeExactly $true
        $data.Entries[1].Direct | Should -BeExactly $false
    }

    It 'Should indent each block one level in from the key, and its values one more' {
        $lines = (Format-MFManifestList -Name 'Entries' -Item @([ordered]@{ Name = 'First' }) -Indent '    ') -split "`n"
        $lines | Should -Be @('    Entries = @(', '        @{', "            Name = 'First'", '        }', '    )')
    }

    It 'Should keep a list of one as a list' {
        $data = & $readList (Format-MFManifestList -Name 'Entries' -Item @([ordered]@{ Name = 'Only' }))
        , $data.Entries | Should -BeOfType [array]
        $data.Entries | Should -HaveCount 1
        $values = & $readList (Format-MFManifestList -Name 'Tags' -Item @('a'))
        , $values.Tags | Should -BeOfType [array]
    }

    It 'Should write plain values as strings on one line' {
        Format-MFManifestList -Name 'Tags' -Item @('a', 'b', 3) | Should -BeExactly "Tags = @('a', 'b', '3')"
    }

    It 'Should write an empty list as an empty list' {
        Format-MFManifestList -Name 'Tags' -Item @() -Indent '  ' | Should -BeExactly '  Tags = @()'
        (& $readList (Format-MFManifestList -Name 'Tags' -Item @())).ContainsKey('Tags') | Should -BeTrue
    }

    It 'Should write a dictionary with nothing in it as an empty block' {
        $data = & $readList (Format-MFManifestList -Name 'Entries' -Item @([ordered]@{}, [ordered]@{ Name = 'Second' }))
        $data.Entries | Should -HaveCount 2
        $data.Entries[0].Count | Should -Be 0
    }

    It 'Should escape each value, so one cannot end its string and write keys of its own' {
        $value = "a', 'b'); Injected = @('c"
        $typographic = "a$([char]0x2019), $([char]0x2018)b"
        $data = & $readList (Format-MFManifestList -Name 'Tags' -Item @($value, $typographic, 'plain'))
        $data.Tags | Should -Be @($value, $typographic, 'plain')
        @($data.Keys) | Should -Be 'Tags'
        $blocks = & $readList (Format-MFManifestList -Name 'Entries' -Item @([ordered]@{ Name = "x'; Injected = 'y" }))
        $blocks.Entries[0].Name | Should -BeExactly "x'; Injected = 'y"
        @($blocks.Entries[0].Keys) | Should -Be 'Name'
    }

    It 'Should refuse a list that mixes blocks and values, or holds a list' {
        { Format-MFManifestList -Name 'Mixed' -Item @('a', [ordered]@{ Name = 'b' }) } | Should -Throw '*mixes blocks and plain values*'
        { Format-MFManifestList -Name 'Nested' -Item @(, @('a', 'b')) } | Should -Throw '*mixes blocks and plain values*'
    }
}
