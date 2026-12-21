[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory, wherever the test is
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'

    $functionName = 'Get-MFPackageContent'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }

    #A package from a set of files: each path in the package, and its text
    $newPackage = {
        param([string]$Name, [System.Collections.IDictionary]$File)
        $pack = Join-Path $TestDrive "$Name-pack"
        foreach($path in $File.Keys)
        {
            $full = Join-Path $pack $path
            $null = New-Item -ItemType Directory -Path (Split-Path -Path $full -Parent) -Force
            [System.IO.File]::WriteAllText($full, $File[$path])
        }
        $package = Join-Path $TestDrive "$Name.nupkg"
        [System.IO.Compression.ZipFile]::CreateFromDirectory($pack, $package)
        $package
    }
    $nuspec = '<?xml version="1.0" encoding="utf-8"?><package xmlns="http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd"><metadata><id>TestModule</id><version>1.0.0</version></metadata></package>'
    $hashOfText = { param([string]$Text) [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($Text))).ToLower() }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFPackageContent' {
    BeforeAll{
        $package = & $newPackage 'content' ([ordered]@{
            'TestModule.nuspec' = $nuspec
            'TestModule.psd1' = "@{ ModuleVersion = '1.0.0' }"
            'TestModule.psm1' = 'function Get-Thing { 1 }'
            'resource/sub/data.txt' = 'data'
            'resource/Other.psd1' = '@{}'
            '[Content_Types].xml' = '<Types />'
        })
        $hashBefore = (Get-FileHash -LiteralPath $package).Hash
        $content = Get-MFPackageContent -Path $package
    }
    It 'Should name the module from the id in the .nuspec' {
        $content.Module | Should -Be 'TestModule'
        $content.Name | Should -Be 'content.nupkg'
        $content.Path | Should -Be $package
    }
    It 'Should give the manifest at the root, as its bytes' {
        $content.ManifestName | Should -Be 'TestModule.psd1'
        [System.Text.Encoding]::UTF8.GetString($content.ManifestBytes) | Should -BeExactly "@{ ModuleVersion = '1.0.0' }"
    }
    It 'Should give the SHA256 of every file, with / between folders' {
        @($content.Files.Keys | Sort-Object) | Should -Be @('[Content_Types].xml', 'resource/Other.psd1', 'resource/sub/data.txt', 'TestModule.nuspec', 'TestModule.psd1', 'TestModule.psm1')
        $content.Files['TestModule.psm1'] | Should -BeExactly (& $hashOfText 'function Get-Thing { 1 }')
        $content.Files['resource/sub/data.txt'] | Should -BeExactly (& $hashOfText 'data')
    }
    It 'Should leave the package as it was' {
        (Get-FileHash -LiteralPath $package).Hash | Should -Be $hashBefore
    }
    It 'Should refuse a package with <Case>' -ForEach @(
        @{ Case = 'no .nuspec'; File = [ordered]@{ 'TestModule.psd1' = '@{}' }; Message = '*should hold one .nuspec file, and holds 0*' }
        @{ Case = 'two .nuspec files'; File = [ordered]@{ 'TestModule.nuspec' = 'x'; 'Other.nuspec' = 'x'; 'TestModule.psd1' = '@{}' }; Message = '*should hold one .nuspec file, and holds 2*' }
    ) {
        { Get-MFPackageContent -Path (& $newPackage "bad$(New-Guid)" $File) } | Should -Throw $Message
    }
    It 'Should refuse a package with no manifest named for it at its root' {
        $noManifest = & $newPackage 'noManifest' ([ordered]@{ 'TestModule.nuspec' = $nuspec; 'resource/TestModule.psd1' = '@{}'; 'Other.psd1' = '@{}' })
        { Get-MFPackageContent -Path $noManifest } | Should -Throw "*has no manifest named for its package, 'TestModule.psd1'*"
    }
}
