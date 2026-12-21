[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory, wherever the test is
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'

    $functionName = 'ConvertTo-MFComparableText'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'ConvertTo-MFComparableText' {
    It 'Should give the same text for the same data, whatever order its keys were added in' {
        $first = @{ Name = 'Thing'; Version = '1.0.0'; PrivateData = @{ PSData = @{ Tags = @('a', 'b'); ProjectUri = 'https://example.org' } } }
        $second = @{ PrivateData = @{ PSData = @{ ProjectUri = 'https://example.org'; Tags = @('a', 'b') } }; Version = '1.0.0'; Name = 'Thing' }
        ConvertTo-MFComparableText -InputObject $first | Should -BeExactly (ConvertTo-MFComparableText -InputObject $second)
    }

    It 'Should differ when <Case>' -ForEach @(
        @{ Case = 'a value changes'; Other = @{ Name = 'Thing'; List = @('a', 'b'); Nested = @{ Key = 'changed' } } }
        @{ Case = 'a value changes only in case'; Other = @{ Name = 'thing'; List = @('a', 'b'); Nested = @{ Key = 'value' } } }
        @{ Case = 'a key is added'; Other = @{ Name = 'Thing'; List = @('a', 'b'); Nested = @{ Key = 'value'; Extra = 'x' } } }
        @{ Case = 'a key is removed'; Other = @{ Name = 'Thing'; List = @('a', 'b') } }
        @{ Case = 'a list changes order'; Other = @{ Name = 'Thing'; List = @('b', 'a'); Nested = @{ Key = 'value' } } }
        @{ Case = 'a list gains an item'; Other = @{ Name = 'Thing'; List = @('a', 'b', 'c'); Nested = @{ Key = 'value' } } }
        @{ Case = 'a dictionary becomes a string'; Other = @{ Name = 'Thing'; List = @('a', 'b'); Nested = 'value' } }
    ) {
        $data = @{ Name = 'Thing'; List = @('a', 'b'); Nested = @{ Key = 'value' } }
        ConvertTo-MFComparableText -InputObject $Other | Should -Not -BeExactly (ConvertTo-MFComparableText -InputObject $data)
    }

    It 'Should tell a value from the same text of another type' {
        ConvertTo-MFComparableText -InputObject @{ Key = 1 } | Should -Not -BeExactly (ConvertTo-MFComparableText -InputObject @{ Key = '1' })
        ConvertTo-MFComparableText -InputObject @{ Key = $true } | Should -Not -BeExactly (ConvertTo-MFComparableText -InputObject @{ Key = 'True' })
    }

    It 'Should tell one value holding a separator from two values' {
        ConvertTo-MFComparableText -InputObject @{ List = @("a','b") } | Should -Not -BeExactly (ConvertTo-MFComparableText -InputObject @{ List = @('a', 'b') })
        ConvertTo-MFComparableText -InputObject @{ "a'='b" = 'c' } | Should -Not -BeExactly (ConvertTo-MFComparableText -InputObject @{ a = "b'='c" })
    }

    It 'Should tell nothing, an empty list and an empty dictionary apart' {
        $texts = @(
            ConvertTo-MFComparableText -InputObject $null
            ConvertTo-MFComparableText -InputObject @()
            ConvertTo-MFComparableText -InputObject @{}
            ConvertTo-MFComparableText -InputObject ''
        )
        @($texts | Select-Object -Unique) | Should -HaveCount 4
    }
}
