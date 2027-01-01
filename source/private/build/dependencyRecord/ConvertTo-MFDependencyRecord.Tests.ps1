[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory, wherever the test is
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'

    $functionName = 'ConvertTo-MFDependencyRecord'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }

    $writeSetup = {
        param($Setup)
        $path = Join-Path $TestDrive "$(New-Guid).json"
        $Setup | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $path -Encoding utf8
        $path
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'ConvertTo-MFDependencyRecord' {
    It 'Should give each entry its fields, in the order a manifest has them' {
        $setupFile = & $writeSetup ([ordered]@{
            SchemaVersion = 1
            Dependencies = @(
                [ordered]@{ Installed = $true; Direct = $true; DependsOn = @('Left@1.0.0'); ContentSHA256 = 'c'; Psm1SHA256 = 'm'; Psd1SHA256 = 'd'; RepositoryUri = 'https://www.powershellgallery.com/api/v2'; Repository = 'PSGallery'; LicenseUri = 'https://example.org/licence'; Author = 'A. Author'; Version = '1.0.0'; Name = 'Top' }
                [ordered]@{ Name = 'Left'; Version = '1.0.0'; Repository = 'Vetted'; DependsOn = @(); Direct = $false; Installed = $true }
            )
            BuildToolDependencies = @([ordered]@{ Name = 'Pester'; Version = '6.3.0'; Direct = $true; Installed = $true })
            Environment = [ordered]@{ PSVersion = '7.6.0'; PSEdition = 'Core' }
        })
        $record = ConvertTo-MFDependencyRecord -SetupFile $setupFile
        @($record.Keys) | Should -Be @('Dependencies', 'BuildToolDependencies', 'Environment')
        @($record.Dependencies[0].Keys) | Should -Be @('Name', 'Version', 'Author', 'LicenseUri', 'Repository', 'RepositoryUri', 'Psd1SHA256', 'Psm1SHA256', 'ContentSHA256', 'DependsOn', 'Direct', 'Installed')
        $record.Dependencies[0].DependsOn | Should -Be @('Left@1.0.0')
        $record.Dependencies[0].Direct | Should -BeExactly $true
        @($record.Dependencies[1].Keys) | Should -Be @('Name', 'Version', 'Repository', 'DependsOn', 'Direct', 'Installed') -Because 'a field with no value is left out'
        , $record.Dependencies[1].DependsOn | Should -BeOfType [string[]]
        $record.Dependencies[1].DependsOn | Should -HaveCount 0
        $record.BuildToolDependencies[0].Name | Should -Be 'Pester'
        $record.Environment.PSEdition | Should -Be 'Core'
    }

    It 'Should give both lists, empty, and no Environment, for a setup file with nothing in them' {
        $record = ConvertTo-MFDependencyRecord -SetupFile (& $writeSetup ([ordered]@{ SchemaVersion = 1; Dependencies = @(); Environment = [ordered]@{ RunnerImage = '' } }))
        @($record.Keys) | Should -Be @('Dependencies', 'BuildToolDependencies')
        , $record.Dependencies | Should -BeOfType [array]
        $record.Dependencies | Should -HaveCount 0
        $record.BuildToolDependencies | Should -HaveCount 0
    }

    It 'Should keep a list of one entry as a list' {
        $record = ConvertTo-MFDependencyRecord -SetupFile (& $writeSetup ([ordered]@{ SchemaVersion = 1; Dependencies = @([ordered]@{ Name = 'Only'; Version = '1.0.0' }) }))
        , $record.Dependencies | Should -BeOfType [array]
        $record.Dependencies | Should -HaveCount 1
    }

    It 'Should take only the fields a record has, whatever else the file holds' {
        $record = ConvertTo-MFDependencyRecord -SetupFile (& $writeSetup ([ordered]@{
            SchemaVersion = 1
            Policy = 'Strict'
            Dependencies = @([ordered]@{ Name = 'Top'; Version = '1.0.0'; Path = 'C:\somewhere'; Nested = [ordered]@{ Key = 'value' } }, 'not an entry')
            Environment = [ordered]@{ OS = 'Linux'; UserName = 'someone' }
            Extra = 'x'
        }))
        @($record.Keys) | Should -Be @('Dependencies', 'BuildToolDependencies', 'Environment')
        $record.Dependencies | Should -HaveCount 1
        @($record.Dependencies[0].Keys) | Should -Be @('Name', 'Version', 'DependsOn', 'Direct', 'Installed')
        @($record.Environment.Keys) | Should -Be 'OS'
    }

    It 'Should give every value as one line of text, or a true or false' {
        $record = ConvertTo-MFDependencyRecord -SetupFile (& $writeSetup ([ordered]@{
            SchemaVersion = 1
            Dependencies = @([ordered]@{ Name = "Top`r`n  Module"; Version = 2; DependsOn = @("Left`n@1.0.0", '', $null); Direct = 'yes'; Installed = 0 })
            Environment = [ordered]@{ OS = "Linux`n  6.8 " }
        }))
        $entry = $record.Dependencies[0]
        $entry.Name | Should -BeExactly 'Top Module'
        $entry.Version | Should -BeExactly '2'
        $entry.Version | Should -BeOfType [string]
        $entry.DependsOn | Should -Be @('Left @1.0.0')
        $entry.Direct | Should -BeExactly $true
        $entry.Installed | Should -BeExactly $false
        $record.Environment.OS | Should -BeExactly 'Linux 6.8'
    }

    It 'Should refuse <Case>' -ForEach @(
        @{ Case = 'a setup file of a newer version'; Setup = [ordered]@{ SchemaVersion = 2; Dependencies = @() } }
        @{ Case = 'a file with no version'; Setup = [ordered]@{ Dependencies = @() } }
        @{ Case = 'a file that is a list'; Setup = @(1, 2) }
    ) {
        { ConvertTo-MFDependencyRecord -SetupFile (& $writeSetup $Setup) } | Should -Throw '*SchemaVersion should be 1*'
    }

    It 'Should fail for a file that is not there' {
        { ConvertTo-MFDependencyRecord -SetupFile (Join-Path $TestDrive 'missing.json') } | Should -Throw '*Cannot find path*'
    }
}
