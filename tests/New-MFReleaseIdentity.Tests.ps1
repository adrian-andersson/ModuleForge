# NOTE: This lives in the dedicated /tests folder as the script under test is a resource template,
# and neither source/resource nor its tests are discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/signing/New-MFReleaseIdentity.ps1'
    $testScriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/release-checks/Test-MFReleaseIdentity.ps1'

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
        @($written.Keys) | Should -Be @('SchemaVersion', 'ModuleName', 'Version', 'Tag', 'Prerelease', 'Signed', 'Commit', 'Package', 'Psd1SHA256', 'Psm1SHA256', 'ChangeLogSHA256', 'ContentSHA256', 'Files', 'Sbom', 'Signature', 'Repository', 'RunId', 'RunAttempt')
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
        $result = & $scriptPath @values
        $result.Version | Should -BeExactly '1.2.0'
        $result.Tag | Should -BeExactly 'v1.2.0'
        $result.Prerelease | Should -BeFalse
        $result.Signed | Should -BeFalse
        $result.Signature | Should -BeNullOrEmpty
    }

    Context 'for a signed release' {
        BeforeEach{
            $certificates = Join-Path -Path $TestDrive -ChildPath 'signing-certificates.p7b'
            Set-Content -LiteralPath $certificates -Value 'the public certificates'
            $signing = @{ SigningSubject = "CN=Contoso,`nO=Contoso"; SigningThumbprint = 'A1' * 32; SigningCertificatesPath = $certificates; UnsignedPackageSHA256 = 'B1' * 32 }
        }

        It 'records who signed it, its certificates and what was signed, under the version''s own tag' {
            $result = & $scriptPath @values @signing
            $result.Tag | Should -BeExactly 'v1.2.0-prev003'
            $result.Signed | Should -BeTrue
            $result.Signature.Subject | Should -BeExactly 'CN=Contoso, O=Contoso'
            $result.Signature.Thumbprint | Should -BeExactly ('a1' * 32)
            $result.Signature.Certificates.Name | Should -BeExactly 'signing-certificates.p7b'
            $result.Signature.Certificates.SHA256 | Should -BeExactly (Get-FileHash -LiteralPath $certificates -Algorithm SHA256).Hash.ToLower()
            $result.Signature.UnsignedPackageSHA256 | Should -BeExactly ('b1' * 32)
            (& $testScriptPath -Path $values.Path -Tag 'v1.2.0-prev003').Problems | Should -BeNullOrEmpty
        }

        It 'won''t call a release signed without <_>' -ForEach 'SigningSubject', 'SigningThumbprint', 'SigningCertificatesPath', 'UnsignedPackageSHA256' {
            $signing.Remove($_)
            { & $scriptPath @values @signing } | Should -Throw -ExpectedMessage "*A signed release needs $_ too*"
            Test-Path -LiteralPath $values.Path | Should -BeFalse
        }
    }

    It 'names the SBOM with its hash, and won''t take a file that isn''t one' {
        $sbomPath = Join-Path -Path $TestDrive -ChildPath 'bom.json'
        Set-Content -LiteralPath $sbomPath -Value '{ "bomFormat": "CycloneDX", "specVersion": "1.6" }'
        $result = & $scriptPath @values -SbomPath $sbomPath
        $result.Sbom.SHA256 | Should -Be (Get-FileHash -LiteralPath $sbomPath -Algorithm SHA256).Hash.ToLower()
        (& $testScriptPath -Path $values.Path).Problems | Should -BeNullOrEmpty
        Set-Content -LiteralPath $sbomPath -Value '{}'
        { & $scriptPath @values -SbomPath $sbomPath } | Should -Throw -ExpectedMessage '*bom.json isn''t a CycloneDX SBOM*'
    }

    Context 'with the package' {
        BeforeEach{
            $null = New-Item -ItemType Directory -Path $folder -Force
            $values.PackagePath = Join-Path -Path $folder -ChildPath $values.PackageName
            $contents = [ordered]@{
                'TestModule.nuspec' = '<package />'
                '[Content_Types].xml' = '<Types />'
                '_rels/.rels' = '<Relationships />'
                'package/services/metadata/core-properties/nuget.psmdcp' = 'x'
                'resource/b.txt' = 'b'
                'TestModule.psm1' = 'function Get-Thing {}'
                'TestModule.psd1' = '@{}'
                'resource/A.txt' = 'a'
            }
            $zip = [IO.Compression.ZipFile]::Open($values.PackagePath, 'Create')
            try{
                foreach($name in $contents.Keys)
                {
                    $writer = [IO.StreamWriter]::new($zip.CreateEntry($name).Open(), [Text.UTF8Encoding]::new($false))
                    try{ $writer.Write($contents[$name]) }finally{ $writer.Dispose() }
                }
            }finally{
                $zip.Dispose()
            }
            $textHash = { param([string]$Text) [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Text))).ToLower() }
            $values.PackageSHA256 = (Get-FileHash -LiteralPath $values.PackagePath -Algorithm SHA256).Hash.ToLower()
            $values.Psd1SHA256 = & $textHash '@{}'
            $values.Psm1SHA256 = & $textHash 'function Get-Thing {}'
        }

        It 'records every file in the module in ordinal order, and none of the package''s own' {
            $null = & $scriptPath @values
            $written = Get-Content -LiteralPath $values.Path -Raw | ConvertFrom-Json -AsHashtable
            @($written.Files.Keys) | Should -BeExactly @('TestModule.psd1', 'TestModule.psm1', 'resource/A.txt', 'resource/b.txt')
            $written.Files['resource/b.txt'] | Should -BeExactly (& $textHash 'b')
        }

        It 'gives the one hash over them that a dependency record gives for the installed module' {
            $result = & $scriptPath @values
            $installed = Join-Path -Path $folder -ChildPath 'saved/TestModule/1.2.0'
            $null = New-Item -ItemType Directory -Path (Join-Path $installed 'resource') -Force
            foreach($name in $result.Files.Keys){ [IO.File]::WriteAllText((Join-Path $installed $name), $contents[$name]) }
            $recordScript = Join-Path -Path $projectRoot -ChildPath 'source/resource/scripts/Get-MFDependencyRecord.ps1'
            (& $recordScript -ModuleBase $installed).Entries[0].ContentSHA256 | Should -Be $result.ContentSHA256
        }

        It 'stops when the package isn''t the one whose hashes it''s given' {
            $values.PackageSHA256 = 'c1' * 32
            $values.Psm1SHA256 = 'e1' * 32
            { & $scriptPath @values } | Should -Throw -ExpectedMessage '*PackageSHA256 is*but TestModule.1.2.0-prev003.nupkg has*TestModule.psm1 in TestModule.1.2.0-prev003.nupkg has SHA256*'
            Test-Path -LiteralPath $values.Path | Should -BeFalse
        }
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
