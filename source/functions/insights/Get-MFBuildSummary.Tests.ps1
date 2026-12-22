[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'

    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name 'Read-MFProjectConfig.ps1'
    $dependencies.ForEach{ . $_ }

    #Load This File
    $fileName = $PSCommandPath -replace '\.tests\.ps1$','.ps1'
    $functionName = 'Get-MFBuildSummary'
    . $fileName

    #A minimal project with a built module, made directly so this test needs no other source functions
    $projectPath = join-path -path $TestDrive -childPath 'SummaryProject'
    $moduleFolder = join-path -path $projectPath -childPath 'build' -AdditionalChildPath 'SummaryModule'
    $null = New-Item -ItemType Directory -Path $moduleFolder -Force
    [PSCustomObject]@{ moduleName = 'SummaryModule' } | Export-Clixml -Path (join-path $projectPath 'moduleForgeConfig.xml')
    'function Get-One { [Alias("g1")] param() 1 }; function Get-Two { 2 }' | Set-Content (join-path $moduleFolder 'SummaryModule.psm1')
    'class Validator {}' | Set-Content (join-path $moduleFolder 'SummaryModule.Validators.ps1')
    $null = New-Item -ItemType Directory -Path (join-path $moduleFolder 'resource') -Force
    'resource file' | Set-Content (join-path $moduleFolder 'resource' -AdditionalChildPath 'data.txt')
    New-ModuleManifest -Path (join-path $moduleFolder 'SummaryModule.psd1') -RootModule 'SummaryModule.psm1' -ModuleVersion '1.2.3' -Prerelease 'prev003' -PowerShellVersion '7.6' -FunctionsToExport 'Get-One','Get-Two' -AliasesToExport 'g1'

    #A package of that build, as Build and Release makes it: the same files, with a manifest that has gained the
    #dependency record, so it's no longer the build folder's
    $newPackage = {
        param([string]$Name, [string[]]$Without)
        $staging = join-path $TestDrive "staging-$Name"
        Copy-Item -Path $moduleFolder -Destination $staging -Recurse
        Add-Content -Path (join-path $staging 'SummaryModule.psd1') -Value '# The record of what it was built with'
        '<package />' | Set-Content (join-path $staging 'SummaryModule.nuspec')
        foreach($file in $Without){ Remove-Item -Path (join-path $staging $file) }
        $zipPath = join-path $TestDrive "$Name.zip"
        Compress-Archive -Path (join-path $staging '*') -DestinationPath $zipPath
        $packagePath = join-path $TestDrive $Name -AdditionalChildPath 'SummaryModule.1.2.3-prev003.nupkg'
        $null = New-Item -ItemType Directory -Path (split-path $packagePath -Parent) -Force
        Move-Item -Path $zipPath -Destination $packagePath
        [PSCustomObject]@{ Path = $packagePath; Staging = $staging }
    }
    $package = & $newPackage -Name 'whole'
    $nupkgPath = $package.Path

    $summary = Get-MFBuildSummary -ModulePath $projectPath
    $withPackage = Get-MFBuildSummary -ModulePath $projectPath -NugetPackagePath $nupkgPath
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the script directly, not from the module' {
        (get-command $functionName).source | should -BeNullOrEmpty
    }
}

Describe 'Get-MFBuildSummary' {
    It 'Should report the version, including the prerelease label' {
        $summary.Version | Should -Be '1.2.3-prev003'
    }
    It 'Should report the minimum PowerShell version' {
        $summary.PowerShellVersion | Should -Be '7.6'
    }
    It 'Should count exported functions and aliases' {
        $summary.FunctionCount | Should -Be 2
        $summary.AliasCount | Should -Be 1
    }
    It 'Should hash the manifest first, then the module, then any external scripts' {
        $summary.Files.Name | Should -Be @('SummaryModule.psd1','SummaryModule.psm1','SummaryModule.Validators.ps1')
    }
    It 'Should not hash resource files' {
        $summary.Files.Name | Should -Not -Contain 'data.txt'
    }
    It 'Should match Get-FileHash' {
        $expected = (Get-FileHash -Path (join-path $moduleFolder 'SummaryModule.psm1') -Algorithm SHA256).Hash.ToLower()
        ($summary.Files | Where-Object Name -eq 'SummaryModule.psm1').SHA256 | Should -Be $expected
    }
    It 'Should count every built file in the size, resources included' {
        $summary.Markdown | Should -Match 'across 4 files'
    }
    It 'Should include the package when given one' {
        $withPackage.Files.Name | Should -Contain 'SummaryModule.1.2.3-prev003.nupkg'
        $summary.Files.Name | Should -Not -Contain 'SummaryModule.1.2.3-prev003.nupkg'
    }
    It 'Should produce markdown with each hash' {
        foreach($file in $withPackage.Files)
        {
            $withPackage.Markdown | Should -Match ([regex]::Escape("``$($file.SHA256)``"))
        }
    }
    It 'Should report the manifest as it is inside the package, which is the one released, not the build folder''s' {
        $released = Get-Item -Path (join-path $package.Staging 'SummaryModule.psd1')
        $built = Get-Item -Path (join-path $moduleFolder 'SummaryModule.psd1')
        $reported = $withPackage.Files | Where-Object Name -eq 'SummaryModule.psd1'
        $reported.SHA256 | Should -Be (Get-FileHash -Path $released.FullName -Algorithm SHA256).Hash.ToLower()
        $reported.SHA256 | Should -Not -Be (Get-FileHash -Path $built.FullName -Algorithm SHA256).Hash.ToLower()
        $reported.SizeKB | Should -Be ([math]::Round($released.Length / 1kb, 1))
    }
    It 'Should report the same hash for a file the package holds unchanged' {
        ($withPackage.Files | Where-Object Name -eq 'SummaryModule.psm1').SHA256 | Should -Be ($summary.Files | Where-Object Name -eq 'SummaryModule.psm1').SHA256
        ($withPackage.Files | Where-Object Name -eq 'SummaryModule.Validators.ps1').SHA256 | Should -Be ($summary.Files | Where-Object Name -eq 'SummaryModule.Validators.ps1').SHA256
    }
    It 'Should report the build folder''s manifest without a package' {
        ($summary.Files | Where-Object Name -eq 'SummaryModule.psd1').SHA256 | Should -Be (Get-FileHash -Path (join-path $moduleFolder 'SummaryModule.psd1') -Algorithm SHA256).Hash.ToLower()
    }
    It 'Should hash the package itself as a file, last' {
        $withPackage.Files[-1].Name | Should -Be 'SummaryModule.1.2.3-prev003.nupkg'
        $withPackage.Files[-1].SHA256 | Should -Be (Get-FileHash -Path $nupkgPath -Algorithm SHA256).Hash.ToLower()
        $withPackage.Files.Name | Should -Not -Contain 'SummaryModule.nuspec'
    }
    It 'Should say the files are the package''s only when given a package' {
        $withPackage.Markdown | Should -Match 'as it is inside the package'
        $summary.Markdown | Should -Not -Match 'inside the package'
    }
    It 'Should warn, and report the build folder''s copy, for a built file the package doesn''t hold' {
        $partial = & $newPackage -Name 'partial' -Without 'SummaryModule.Validators.ps1'
        $result = Get-MFBuildSummary -ModulePath $projectPath -NugetPackagePath $partial.Path -WarningVariable warnings -WarningAction SilentlyContinue
        @($warnings).Count | Should -Be 1
        "$warnings" | Should -BeLike '*SummaryModule.Validators.ps1*build folder*'
        ($result.Files | Where-Object Name -eq 'SummaryModule.Validators.ps1').SHA256 | Should -Be ($summary.Files | Where-Object Name -eq 'SummaryModule.Validators.ps1').SHA256
    }
    It 'Should throw, naming the file, when the package can''t be read' {
        $notPackage = join-path $TestDrive 'broken.nupkg'
        'not really a package' | Set-Content $notPackage
        { Get-MFBuildSummary -ModulePath $projectPath -NugetPackagePath $notPackage } | Should -Throw '*Unable to read*broken.nupkg as a package*'
    }
    It 'Should throw when there is no build' {
        $emptyProject = join-path $TestDrive 'NoBuild'
        $null = New-Item -ItemType Directory -Path $emptyProject -Force
        [PSCustomObject]@{ moduleName = 'Missing' } | Export-Clixml -Path (join-path $emptyProject 'moduleForgeConfig.xml')
        { Get-MFBuildSummary -ModulePath $emptyProject } | Should -Throw '*Run Build-MFProject first*'
    }
}
