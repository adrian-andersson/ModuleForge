# NOTE: This lives in the dedicated /tests folder as the script under test is a resource template,
# and neither source/resource nor its tests are discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/New-MFReleaseIdentity.ps1'
    $testScriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/Test-MFReleaseIdentity.ps1'

    #Made up, in the shapes a release has
    $commit = 'ab' * 20
    $splat = {
        param([string]$Folder)
        @{
            Path = Join-Path -Path $Folder -ChildPath 'out/release.json'
            ModuleName = 'TestModule'
            Version = '1.2.0-prev003'
            Commit = $commit
            PackageName = 'TestModule.1.2.0-prev003.nupkg'
            PackageSHA256 = 'C1' * 32
            Psd1SHA256 = 'd1' * 32
            Psm1SHA256 = 'e1' * 32
            ChangeLogSHA256 = 'f1' * 32
            Repository = 'https://github.com/owner/TestModule'
            RunId = '51056645104'
            RunAttempt = '2'
        }
    }
}

Describe 'New-MFReleaseIdentity' {
    BeforeEach{
        $folder = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('n'))
        $values = & $splat $folder
    }

    It 'writes every value a reader needs, makes the folder, and returns what it wrote' {
        $result = & $scriptPath @values
        $written = Get-Content -LiteralPath $values.Path -Raw | ConvertFrom-Json -AsHashtable
        @($written.Keys) | Should -Be @('SchemaVersion', 'ModuleName', 'Version', 'Tag', 'Prerelease', 'Signed', 'Commit', 'Package', 'Psd1SHA256', 'Psm1SHA256', 'ChangeLogSHA256', 'Repository', 'RunId', 'RunAttempt')
        $written.SchemaVersion | Should -Be 1
        $written.Tag | Should -BeExactly 'v1.2.0-prev003'
        $written.Prerelease | Should -BeTrue
        $written.Signed | Should -BeFalse
        $written.Package.Name | Should -Be 'TestModule.1.2.0-prev003.nupkg'
        $written.Package.SHA256 | Should -BeExactly ('c1' * 32)
        $written.RunId | Should -BeExactly '51056645104'
        $result.Tag | Should -BeExactly 'v1.2.0-prev003'
    }

    It 'writes UTF-8 without a byte order mark' {
        $null = & $scriptPath @values
        $bytes = [IO.File]::ReadAllBytes($values.Path)
        $bytes[0] | Should -Be ([byte][char]'{')
    }

    It 'takes the version with or without the tag''s v, and says whether it''s a prerelease or signed' {
        $values.Version = 'v1.2.0'
        $result = & $scriptPath @values -Signed
        $result.Version | Should -BeExactly '1.2.0'
        $result.Tag | Should -BeExactly 'v1.2.0'
        $result.Prerelease | Should -BeFalse
        $result.Signed | Should -BeTrue
    }

    It 'leaves the change log''s hash empty when there''s no change log, as on Azure DevOps' {
        $values.Remove('ChangeLogSHA256')
        $null = & $scriptPath @values
        $written = Get-Content -LiteralPath $values.Path -Raw | ConvertFrom-Json -AsHashtable
        $written.ContainsKey('ChangeLogSHA256') | Should -BeTrue
        $written.ChangeLogSHA256 | Should -BeNullOrEmpty
    }

    It 'keeps a clean repository address as written, and drops a user name from one, as the build''s record does' {
        $values.Repository = 'https://dev.azure.com/contoso/My%20Project/_git/TestModule'
        (& $scriptPath @values).Repository | Should -BeExactly 'https://dev.azure.com/contoso/My%20Project/_git/TestModule'
        $values.Repository = 'https://contoso@dev.azure.com/contoso/My%20Project/_git/TestModule'
        (& $scriptPath @values).Repository | Should -BeExactly 'https://dev.azure.com/contoso/My%20Project/_git/TestModule'
    }

    It 'writes nothing, and names each value that''s wrong' {
        $values.Version = 'one'
        $values.Commit = 'abc123'
        $values.Psm1SHA256 = 'not a hash'
        $values.Repository = 'git@github.com:owner/TestModule.git'
        $values.RunId = 'latest'
        { & $scriptPath @values } | Should -Throw -ExpectedMessage '*Version*Commit*Psm1SHA256*Repository*RunId*'
        Test-Path -LiteralPath $values.Path | Should -BeFalse
    }

    It 'writes what Test-MFReleaseIdentity reads' {
        $null = & $scriptPath @values
        $check = & $testScriptPath -Path $values.Path -Tag 'v1.2.0-prev003'
        $check.Problems | Should -BeNullOrEmpty
        $check.Passed | Should -BeTrue
    }
}
