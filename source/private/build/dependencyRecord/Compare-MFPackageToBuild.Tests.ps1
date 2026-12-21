[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory, wherever the test is
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'

    $functionName = 'Compare-MFPackageToBuild'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }

    #A build folder, and the files a package of it would hold: the module's, and the four a .nupkg has of its own
    $newBuild = {
        $build = Join-Path $TestDrive "build$(New-Guid)/TestModule"
        $null = New-Item -ItemType Directory -Path (Join-Path $build 'resource') -Force
        Set-Content -LiteralPath (Join-Path $build 'TestModule.psd1') -Value "@{ ModuleVersion = '1.0.0' }"
        Set-Content -LiteralPath (Join-Path $build 'TestModule.psm1') -Value 'function Get-Thing { 1 }'
        Set-Content -LiteralPath (Join-Path $build 'resource/data.txt') -Value 'data'
        $files = [System.Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        foreach($name in 'TestModule.psd1', 'TestModule.psm1', 'resource/data.txt')
        {
            $files[$name] = (Get-FileHash -LiteralPath (Join-Path $build $name) -Algorithm SHA256).Hash.ToLower()
        }
        foreach($name in 'TestModule.nuspec', '[Content_Types].xml', '_rels/.rels', 'package/services/metadata/core-properties/a1b2.psmdcp')
        {
            $files[$name] = 'a package file'
        }
        [PSCustomObject]@{ Path = $build; Files = $files }
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Compare-MFPackageToBuild' {
    BeforeEach{
        $build = & $newBuild
    }
    It 'Should give nothing when the package holds what was built, and its own files' {
        @(Compare-MFPackageToBuild -Module 'TestModule' -File $build.Files -BuildPath $build.Path) | Should -HaveCount 0
    }
    It 'Should name a file the package holds changed: <Name>' -ForEach @(
        @{ Name = 'TestModule.psm1' }
        @{ Name = 'TestModule.psd1' }
        @{ Name = 'resource/data.txt' }
    ) {
        $build.Files[$Name] = 'another hash'
        @(Compare-MFPackageToBuild -Module 'TestModule' -File $build.Files -BuildPath $build.Path) | Should -Be "$Name in the package isn't the file that was built"
    }
    It 'Should name a file that was built and is not in the package' {
        $null = $build.Files.Remove('resource/data.txt')
        @(Compare-MFPackageToBuild -Module 'TestModule' -File $build.Files -BuildPath $build.Path) | Should -Be "resource/data.txt was built, and isn't in the package"
    }
    It 'Should count a hidden file in the build' {
        $hidden = Join-Path $build.Path '.hidden'
        Set-Content -LiteralPath $hidden -Value 'hidden'
        if($IsWindows){ (Get-Item -LiteralPath $hidden -Force).Attributes = 'Hidden' }
        @(Compare-MFPackageToBuild -Module 'TestModule' -File $build.Files -BuildPath $build.Path) | Should -Be ".hidden was built, and isn't in the package"
    }
    It 'Should name a file in the package that was not built: <Name>' -ForEach @(
        @{ Name = 'resource/added.ps1' }
        @{ Name = 'Other.nuspec' }
        @{ Name = 'package/added.psmdcp' }
        @{ Name = 'resource/[Content_Types].xml' }
    ) {
        $build.Files[$Name] = 'a hash'
        @(Compare-MFPackageToBuild -Module 'TestModule' -File $build.Files -BuildPath $build.Path) | Should -Be "$Name is in the package, and wasn't built"
    }
    It 'Should give every difference, the built files first' {
        $build.Files['TestModule.psm1'] = 'another hash'
        $build.Files['added.ps1'] = 'a hash'
        $null = $build.Files.Remove('resource/data.txt')
        $problems = @(Compare-MFPackageToBuild -Module 'TestModule' -File $build.Files -BuildPath $build.Path)
        $problems | Should -Be @(
            "resource/data.txt was built, and isn't in the package"
            "TestModule.psm1 in the package isn't the file that was built"
            "added.ps1 is in the package, and wasn't built"
        )
    }
    It 'Should find a built file under the name a package wrote with escapes' {
        $spaced = Join-Path $build.Path 'resource/my file.txt'
        Set-Content -LiteralPath $spaced -Value 'spaced'
        $build.Files['resource/my%20file.txt'] = (Get-FileHash -LiteralPath $spaced -Algorithm SHA256).Hash.ToLower()
        @(Compare-MFPackageToBuild -Module 'TestModule' -File $build.Files -BuildPath $build.Path) | Should -HaveCount 0
    }
    It 'Should take a build path with a slash at its end' {
        @(Compare-MFPackageToBuild -Module 'TestModule' -File $build.Files -BuildPath "$($build.Path)/") | Should -HaveCount 0
    }
}
