[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name 'Read-MFProjectConfig.ps1'
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Save-MFProjectConfig'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Save-MFProjectConfig' {
    It 'Should write settings Read-MFProjectConfig reads back the same' {
        $path = Join-Path $TestDrive 'roundtrip.xml'
        Save-MFProjectConfig -Path $path -Config ([PSCustomObject]@{ moduleName = 'RoundTrip'; changeLogTypes = @{ perf = 'Performance' } })
        $config = Read-MFProjectConfig -Path $path
        $config.moduleName | Should -Be 'RoundTrip'
        $config.changeLogTypes.perf | Should -Be 'Performance'
    }

    It 'Should save settings it read as the plain object they were, with every value' {
        $path = Join-Path $TestDrive 'plain.xml'
        Save-MFProjectConfig -Path $path -Config ([PSCustomObject]@{ moduleName = 'Plain'; minimumPsVersion = [version]'7.2'; tags = @('one'); changeLogTypes = @{ ci = $true } })
        Save-MFProjectConfig -Path $path -Config (Read-MFProjectConfig -Path $path)
        (Get-Content -LiteralPath $path -Raw).Contains('Deserialized.System.Management.Automation.PSCustomObject') | Should -BeFalse
        $config = Read-MFProjectConfig -Path $path
        $config.minimumPsVersion | Should -BeOfType [version]
        $config.changeLogTypes.ci | Should -BeTrue
        $config.tags | Should -Be 'one'
    }

    It 'Should replace an existing file' {
        $path = Join-Path $TestDrive 'replaced.xml'
        Save-MFProjectConfig -Path $path -Config ([PSCustomObject]@{ moduleName = 'Before' })
        Save-MFProjectConfig -Path $path -Config ([PSCustomObject]@{ moduleName = 'After' })
        (Read-MFProjectConfig -Path $path).moduleName | Should -Be 'After'
    }

    It 'Should write to a path holding wildcard characters as it is' {
        $folder = Join-Path $TestDrive 'project[2]'
        $null = New-Item -ItemType Directory -Path $folder
        $path = Join-Path $folder 'moduleForgeConfig.xml'
        Save-MFProjectConfig -Path $path -Config ([PSCustomObject]@{ moduleName = 'Bracketed' })
        Test-Path -LiteralPath $path | Should -BeTrue
    }

    It 'Should throw when the folder is missing' {
        { Save-MFProjectConfig -Path (Join-Path $TestDrive 'nowhere/moduleForgeConfig.xml') -Config ([PSCustomObject]@{ moduleName = 'Lost' }) } | Should -Throw -ExceptionType ([System.IO.DirectoryNotFoundException])
    }
}
