# NOTE: This lives in the dedicated /tests folder as the script under test is a resource template,
# and neither source/resource nor its tests are discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/release-checks/Test-MFReleaseIdentity.ps1'
    $newScriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/signing/New-MFReleaseIdentity.ps1'

    #Made up, in the shapes a release has
    $commit = 'ab' * 20
    $repository = 'https://github.com/owner/TestModule'
    $hashOf = { param([string]$Path) (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLower() }

    #A module as the build makes it: the manifest records its source, and so does the .psm1's header
    $module = {
        param([string]$Folder, [string]$Version = '1.2.0-prev003', [string]$RunId = '42', [switch]$NoSource)
        $semver = [semver]$Version
        $null = New-Item -ItemType Directory -Path $Folder -Force
        $prerelease = if($semver.PreReleaseLabel){ "Prerelease = '$($semver.PreReleaseLabel)'" }
        $source = if(!$NoSource){ "ModuleForge = @{ Version = '1.6.0'; Source = @{ Platform = 'GitHub Actions'; Commit = '$commit'; RunId = '$RunId'; RunAttempt = '1'; Repository = '$repository' } }" }
        Set-Content -LiteralPath (Join-Path $Folder 'TestModule.psd1') -NoNewline -Value "@{`n    ModuleVersion = '$($semver.Major).$($semver.Minor).$($semver.Patch)'`n    RootModule = 'TestModule.psm1'`n    PrivateData = @{`n        PSData = @{ $prerelease }`n        $source`n    }`n}"
        $header = @(
            '<#'
            'Module built with ModuleForge'
            "`t ModuleForge Version: 1.6.0"
            "`tBuildDate: 2026-12-23T01:00:00+00:00"
            if(!$NoSource)
            {
                "`tSource Platform: GitHub Actions"
                "`tSource Repository: $repository"
                "`tSource Commit: $commit"
                "`tSource RunId: $RunId"
                "`tSource RunAttempt: 1"
            }
            '#>'
            'function Get-Thing {}'
        )
        Set-Content -LiteralPath (Join-Path $Folder 'TestModule.psm1') -Value $header
    }

    #release.json for that module, as Build and Release writes it
    $identityFor = {
        param([string]$Folder, [string]$Version = '1.2.0-prev003', [string]$RunId = '42', [hashtable]$Change = @{})
        $values = @{
            Path = Join-Path -Path $Folder -ChildPath 'identity/release.json'
            ModuleName = 'TestModule'
            Version = $Version
            Commit = $commit
            PackageName = "TestModule.$Version.nupkg"
            PackageSHA256 = 'c1' * 32
            Psd1SHA256 = & $hashOf (Join-Path $Folder 'module/TestModule.psd1')
            Psm1SHA256 = & $hashOf (Join-Path $Folder 'module/TestModule.psm1')
            ChangeLogSHA256 = 'f1' * 32
            Repository = $repository
            RunId = $RunId
            RunAttempt = '1'
        }
        $null = & $newScriptPath @values
        if($Change.Count)
        {
            $json = Get-Content -LiteralPath $values.Path -Raw | ConvertFrom-Json -AsHashtable
            foreach($key in $Change.Keys){ $json[$key] = $Change[$key] }
            $json | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $values.Path
        }
        $values.Path
    }
}

Describe 'Test-MFReleaseIdentity' {
    BeforeEach{
        $folder = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('n'))
        $moduleBase = Join-Path -Path $folder -ChildPath 'module'
        & $module $moduleBase
    }

    It 'passes a release identity on its own, and says nothing else was checked' {
        $result = & $scriptPath -Path (& $identityFor $folder)
        $result.Passed | Should -BeTrue
        $result.Identity.Tag | Should -BeExactly 'v1.2.0-prev003'
        $result.Checked | Should -BeNullOrEmpty
    }

    It 'checks it''s the release the reader expected' {
        $path = & $identityFor $folder
        (& $scriptPath -Path $path -Tag 'v1.2.0-prev003').Checked | Should -Be @('Tag')
        $result = & $scriptPath -Path $path -Tag 'v1.2.0'
        $result.Passed | Should -BeFalse
        $result.Problems | Should -Be @('The release is v1.2.0-prev003, not v1.2.0, the tag expected')
    }

    It 'refuses a file that isn''t a release identity it reads' {
        $path = Join-Path -Path $folder -ChildPath 'other.json'
        $null = New-Item -ItemType Directory -Path $folder -Force
        '{ "SchemaVersion": 2, "Tag": "v1.2.0" }' | Set-Content -LiteralPath $path
        { & $scriptPath -Path $path } | Should -Throw -ExpectedMessage '*SchemaVersion should be 1*'
    }

    It 'finds a tag, version and prerelease that don''t agree, and values in the wrong shape' {
        $path = & $identityFor $folder -Change @{ Tag = 'v1.2.0'; Prerelease = $false; Commit = 'main'; RunId = 'latest' }
        $result = & $scriptPath -Path $path
        $result.Passed | Should -BeFalse
        $result.Problems | Should -Contain 'Tag v1.2.0 isn''t v1.2.0-prev003, its version'
        $result.Problems | Should -Contain 'Prerelease is False, but version 1.2.0-prev003 is a prerelease'
        $result.Problems | Should -Contain 'Commit is ''main'', which isn''t what a release identity holds'
        $result.Problems | Should -Contain 'RunId is ''latest'', which isn''t what a release identity holds'
    }

    It 'passes a release without a change log''s hash, as Azure DevOps writes it' {
        $path = & $identityFor $folder -Change @{ ChangeLogSHA256 = $null }
        (& $scriptPath -Path $path).Passed | Should -BeTrue
    }

    It 'checks the module against all three records of the release, and passes when they agree' {
        $result = & $scriptPath -Path (& $identityFor $folder) -Tag 'v1.2.0-prev003' -ModuleBase $moduleBase
        $result.Problems | Should -BeNullOrEmpty
        $result.Passed | Should -BeTrue
        $result.Checked | Should -Be @('Tag', 'Files', 'Manifest', 'ManifestSource', 'Header')
    }

    It 'finds a file changed since the release' {
        $path = & $identityFor $folder
        Add-Content -LiteralPath (Join-Path $moduleBase 'TestModule.psm1') -Value 'function Get-Other {}'
        $result = & $scriptPath -Path $path -ModuleBase $moduleBase
        $result.Passed | Should -BeFalse
        $result.Problems | Should -HaveCount 1
        $result.Problems[0] | Should -BeLike 'TestModule.psm1 has SHA256 *, but release.json has *'
    }

    It 'finds a module that records another run than release.json' {
        #The module is from run 42. This release.json says run 43 made it, with the module's own hashes
        $path = & $identityFor $folder -RunId '43'
        $result = & $scriptPath -Path $path -ModuleBase $moduleBase
        $result.Passed | Should -BeFalse
        $result.Problems | Should -Be @(
            'The manifest records RunId 42, but release.json has 43'
            'The .psm1 header records RunId 42, but release.json has 43'
        )
    }

    It 'finds a <_> that records another run, in a module with validators' -ForEach 'TestModule.Types.ps1', 'TestModule.Main.ps1' {
        $text = Get-Content -LiteralPath (Join-Path $moduleBase 'TestModule.psm1') -Raw
        foreach($name in 'TestModule.Types.ps1', 'TestModule.Main.ps1'){ Set-Content -LiteralPath (Join-Path $moduleBase $name) -Value $text }
        $path = & $identityFor $folder
        $result = & $scriptPath -Path $path -ModuleBase $moduleBase
        $result.Passed | Should -BeTrue
        @($result.Checked | Where-Object { $_ -eq 'Header' }) | Should -HaveCount 1
        Set-Content -LiteralPath (Join-Path $moduleBase $_) -Value $text.Replace('Source RunId: 42', 'Source RunId: 41')
        $result = & $scriptPath -Path $path -ModuleBase $moduleBase
        $result.Problems | Should -Be "The $($_.Substring(10)) header records RunId 41, but release.json has 42"
    }

    It 'finds a module of another version' {
        $path = & $identityFor $folder -Version '1.2.0-prev003'
        & $module $moduleBase -Version '1.2.0'
        $result = & $scriptPath -Path $path -ModuleBase $moduleBase
        $result.Problems | Should -Contain 'The manifest is version 1.2.0, but release.json has 1.2.0-prev003'
    }

    It 'compares only the files and version for a project that doesn''t record its source' {
        & $module $moduleBase -NoSource
        $result = & $scriptPath -Path (& $identityFor $folder) -ModuleBase $moduleBase
        $result.Passed | Should -BeTrue
        $result.Checked | Should -Be @('Files', 'Manifest')
    }

    It 'says which file is missing' {
        $path = & $identityFor $folder
        Remove-Item -LiteralPath (Join-Path $moduleBase 'TestModule.psm1')
        (& $scriptPath -Path $path -ModuleBase $moduleBase).Problems | Should -Contain "TestModule.psm1 isn't in $moduleBase"
    }

    It 'checks a signed release against the run that built it, as that run signed it too' {
        $signature = [ordered]@{ Subject = 'CN=Contoso'; Thumbprint = 'a1' * 32; Certificates = @{ Name = 'signing-certificates.p7b'; SHA256 = 'd1' * 32 }; UnsignedPackageSHA256 = 'b1' * 32 }
        $path = & $identityFor $folder -Change @{ Signed = $true; Signature = $signature }
        (& $scriptPath -Path $path -Tag 'v1.2.0-prev003' -ModuleBase $moduleBase).Problems | Should -BeNullOrEmpty
        $path = & $identityFor $folder -RunId '77' -Change @{ Signed = $true; Signature = $signature }
        (& $scriptPath -Path $path -ModuleBase $moduleBase).Problems | Should -Be 'The manifest records RunId 42, but release.json has 77', 'The .psm1 header records RunId 42, but release.json has 77'
    }

    It 'finds a signed release that doesn''t say who signed it, with what, and what was signed' {
        $result = & $scriptPath -Path (& $identityFor $folder -Change @{ Signed = $true })
        foreach($field in 'Subject', 'Thumbprint', 'UnsignedPackageSHA256'){ $result.Problems | Should -Contain "Signed is true, but Signature has no $field" }
        $result.Problems | Should -Contain 'Signed is true, but Signature has no Certificates, with a Name and a SHA256'
    }

    Context 'when release.json records every file' {
        BeforeEach{
            $null = New-Item -ItemType Directory -Path (Join-Path $moduleBase 'resource')
            Set-Content -LiteralPath (Join-Path $moduleBase 'resource/data.txt') -Value 'as released'
            $files = [ordered]@{}
            foreach($name in 'TestModule.psd1', 'TestModule.psm1', 'resource/data.txt'){ $files[$name] = & $hashOf (Join-Path $moduleBase $name) }
            $lines = foreach($name in $files.Keys){ "$($files[$name])  $name" }
            $content = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes((($lines -join "`n") + "`n")))).ToLower()
            $path = & $identityFor $folder -Change @{ Files = $files; ContentSHA256 = $content }
        }

        It 'passes the module as it was released, with the files an install adds' {
            Set-Content -LiteralPath (Join-Path $moduleBase 'PSGetModuleInfo.xml') -Value '<Objs />'
            #From GitHub Packages, the package's own .nuspec too
            Set-Content -LiteralPath (Join-Path $moduleBase 'TestModule.nuspec') -Value '<package />'
            $result = & $scriptPath -Path $path -ModuleBase $moduleBase
            $result.Problems | Should -BeNullOrEmpty
            $result.Checked | Should -Be @('Files', 'EveryFile', 'Manifest', 'ManifestSource', 'Header')
        }

        It 'finds a file under resource that <Name>' -ForEach @(
            @{ Name = 'changed'; Change = { Set-Content -LiteralPath (Join-Path $moduleBase 'resource/data.txt') -Value 'changed' }; Expected = 'resource/data.txt has SHA256 *, but release.json has *' }
            @{ Name = 'was added'; Change = { Set-Content -LiteralPath (Join-Path $moduleBase 'resource/extra.ps1') -Value 'x' }; Expected = "resource/extra.ps1 is in *, but isn't in the release" }
            @{ Name = 'was added as another .nuspec'; Change = { Set-Content -LiteralPath (Join-Path $moduleBase 'resource/TestModule.nuspec') -Value 'x' }; Expected = "resource/TestModule.nuspec is in *, but isn't in the release" }
            @{ Name = 'is gone'; Change = { Remove-Item -LiteralPath (Join-Path $moduleBase 'resource/data.txt') }; Expected = "resource/data.txt is in the release, but isn't in *" }
        ) {
            . $Change
            $result = & $scriptPath -Path $path -ModuleBase $moduleBase
            $result.Problems | Should -HaveCount 1
            $result.Problems[0] | Should -BeLike $Expected
        }

        It 'finds a list of files edited after it was written' {
            $files['resource/data.txt'] = '00' * 32
            $path = & $identityFor $folder -Change @{ Files = $files; ContentSHA256 = $content }
            (& $scriptPath -Path $path).Problems | Should -BeLike 'ContentSHA256 is*but the files listed come to*'
        }
    }

    It 'throws with -FailOnProblem, naming each problem' {
        $path = & $identityFor $folder -RunId '43'
        { & $scriptPath -Path $path -Tag 'v1.2.0' -ModuleBase $moduleBase -FailOnProblem } | Should -Throw -ExpectedMessage "Release v1.2.0-prev003 doesn't check out against*v1.2.0, the tag expected*RunId 42*"
    }
}
