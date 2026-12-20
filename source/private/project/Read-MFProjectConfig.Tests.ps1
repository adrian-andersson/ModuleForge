[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Read-MFProjectConfig'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Read-MFProjectConfig' {
    It 'Should return the settings a project saved, with their types' {
        $path = Join-Path $TestDrive 'saved.xml'
        [PSCustomObject]@{ moduleName = 'Saved'; changeLogTypes = @{ perf = 'Performance' }; projectRulesMustPass = @('Pitfalls') } | Export-Clixml -LiteralPath $path
        $config = Read-MFProjectConfig -Path $path
        $config.moduleName | Should -Be 'Saved'
        $config.changeLogTypes | Should -BeOfType [hashtable]
        $config.changeLogTypes.perf | Should -Be 'Performance'
        @($config.projectRulesMustPass) | Should -Be @('Pitfalls')
    }

    It 'Should read a path holding wildcard characters as it is' {
        $folder = Join-Path $TestDrive 'project[1]'
        $null = New-Item -ItemType Directory -Path $folder
        $path = Join-Path $folder 'moduleForgeConfig.xml'
        [PSCustomObject]@{ moduleName = 'Bracketed' } | Export-Clixml -LiteralPath $path
        (Read-MFProjectConfig -Path $path).moduleName | Should -Be 'Bracketed'
    }

    It 'Should throw when the file is missing' {
        { Read-MFProjectConfig -Path (Join-Path $TestDrive 'missing.xml') } | Should -Throw -ExceptionType ([System.IO.FileNotFoundException])
    }

    It 'Should throw when the file is not CLIXML' {
        $path = Join-Path $TestDrive 'broken.xml'
        Set-Content -LiteralPath $path -Value 'not xml'
        { Read-MFProjectConfig -Path $path } | Should -Throw -ExceptionType ([System.Xml.XmlException])
    }
}
