#pester:no-parallel group=PSResourceGet
#This file uses PSResourceGet's list of repositories, one file that every process shares and nothing locks
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'

    $functionName = 'Add-MFDependencyRecord'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Format-MFManifestBlock.ps1'
        'Format-MFManifestList.ps1'
        'ConvertTo-MFComparableText.ps1'
        'ConvertTo-MFDependencyRecord.ps1'
        'Get-MFPackageContent.ps1'
        'Compare-MFPackageToBuild.ps1'
        'Add-MFManifestSectionKey.ps1'
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }

    $manifestLines = @(
        '@{'
        "    RootModule = 'TestModule.psm1'"
        "    ModuleVersion = '1.2.0'"
        "    GUID = '0d4b1b3e-1c55-4f0a-9d63-6a1f1d3f7a10'"
        "    FunctionsToExport = @('Get-Thing')"
        '    PrivateData = @{'
        '        PSData = @{'
        "            Tags = @('one', 'two')"
        "            Prerelease = 'prev001'"
        '        }'
        '        ModuleForge = @{'
        "            Version = '1.6.0'"
        "            Psd1SHA256 = 'aaa'"
        '            Source = @{'
        "                Commit = 'abc123'"
        '            }'
        '        }'
        '    }'
        '}'
    )
    $defaultManifest = $manifestLines -join "`n"

    #A built module and a package of it, as Publish-PSResource makes one: the module's files, and the four a .nupkg has of its own
    $newPackage = {
        param([string]$Name, [string]$ManifestText = $defaultManifest, [System.Text.Encoding]$Encoding = [System.Text.UTF8Encoding]::new($false))
        $root = Join-Path $TestDrive $Name
        $build = Join-Path $root 'build/TestModule'
        $pack = Join-Path $root 'pack'
        $null = New-Item -ItemType Directory -Path (Join-Path $build 'resource'), $pack -Force
        [System.IO.File]::WriteAllBytes((Join-Path $build 'TestModule.psd1'), [byte[]]($Encoding.GetPreamble() + $Encoding.GetBytes($ManifestText)))
        Set-Content -LiteralPath (Join-Path $build 'TestModule.psm1') -Value 'function Get-Thing { 1 }'
        Set-Content -LiteralPath (Join-Path $build 'resource/data.txt') -Value 'data'
        Copy-Item -Path (Join-Path $build '*') -Destination $pack -Recurse
        $null = New-Item -ItemType Directory -Path (Join-Path $pack '_rels'), (Join-Path $pack 'package/services/metadata/core-properties') -Force
        Set-Content -LiteralPath (Join-Path $pack 'TestModule.nuspec') -Value '<?xml version="1.0" encoding="utf-8"?><package xmlns="http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd"><metadata><id>TestModule</id><version>1.2.0-prev001</version><authors>Pester</authors><description>A package for the tests</description></metadata></package>'
        Set-Content -LiteralPath (Join-Path $pack '[Content_Types].xml') -Value '<Types />'
        Set-Content -LiteralPath (Join-Path $pack '_rels/.rels') -Value '<Relationships />'
        Set-Content -LiteralPath (Join-Path $pack 'package/services/metadata/core-properties/a1b2.psmdcp') -Value '<coreProperties />'
        $package = Join-Path $root 'TestModule.1.2.0-prev001.nupkg'
        [System.IO.Compression.ZipFile]::CreateFromDirectory($pack, $package)
        [PSCustomObject]@{ Root = $root; Build = $build; Pack = $pack; Package = $package }
    }
    #Rebuilds the package from its pack folder, after a test has changed a file there
    $repack = {
        param($Made)
        Remove-Item -LiteralPath $Made.Package
        [System.IO.Compression.ZipFile]::CreateFromDirectory($Made.Pack, $Made.Package)
    }
    #Each file in a package, with its hash
    $packageFiles = {
        param([string]$Package)
        $found = @{}
        $zip = [System.IO.Compression.ZipFile]::OpenRead($Package)
        try{
            foreach($entry in $zip.Entries)
            {
                $stream = $entry.Open()
                $found[$entry.FullName] = [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($stream)).ToLower()
                $stream.Dispose()
            }
        }finally{
            $zip.Dispose()
        }
        $found
    }
    #The manifest inside a package: its bytes, its text, and what it holds, read as data
    $packageManifest = {
        param([string]$Package)
        $zip = [System.IO.Compression.ZipFile]::OpenRead($Package)
        try{
            $stream = $zip.GetEntry('TestModule.psd1').Open()
            $buffer = [System.IO.MemoryStream]::new()
            $stream.CopyTo($buffer)
            $stream.Dispose()
        }finally{
            $zip.Dispose()
        }
        $path = Join-Path $TestDrive "$(New-Guid).psd1"
        [System.IO.File]::WriteAllBytes($path, $buffer.ToArray())
        [PSCustomObject]@{
            Bytes = $buffer.ToArray()
            Text = [System.IO.File]::ReadAllText($path)
            Data = Import-PowerShellDataFile -LiteralPath $path
        }
    }
    $entry = {
        param([string]$Name, [string]$Version, [string[]]$DependsOn = @(), [bool]$Direct = $false, [bool]$Installed = $true, [string]$Repository = 'PSGallery')
        [ordered]@{
            Name = $Name
            Version = $Version
            Repository = $Repository
            RepositoryUri = if($Repository -eq 'PSGallery'){ 'https://www.powershellgallery.com/api/v2' }
            Psd1SHA256 = if($Installed){ "psd1-$Name" }
            Psm1SHA256 = if($Installed -and $Name -ne 'Compiled'){ "psm1-$Name" }
            ContentSHA256 = if($Installed){ "content-$Name" }
            DependsOn = $DependsOn
            Direct = $Direct
            Installed = $Installed
        }
    }
    $newSetup = {
        param([string]$Root, [object[]]$Dependencies = @(), [object[]]$BuildToolDependencies = @(), $Environment = [ordered]@{ PSVersion = '7.6.0'; PSEdition = 'Core'; OS = 'Ubuntu 24.04'; Platform = 'Unix'; Architecture = 'X64'; RunnerImage = '' }, $SchemaVersion = 1)
        $path = Join-Path $Root 'mfBuildSetup.json'
        [ordered]@{
            SchemaVersion = $SchemaVersion
            Policy = 'Default'
            Dependencies = $Dependencies
            BuildToolDependencies = $BuildToolDependencies
            Environment = $Environment
        } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $path -Encoding utf8
        $path
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Add-MFDependencyRecord' {
    Context 'writing the record' {
        BeforeAll{
            $made = & $newPackage 'record'
            $filesBefore = & $packageFiles $made.Package
            $setupFile = & $newSetup $made.Root -Dependencies @(
                (& $entry 'Top' '1.0.0' -DependsOn 'Left@1.0.0', 'Absent@3.0.0' -Direct $true)
                (& $entry 'Left' '1.0.0' -Repository 'Vetted')
                (& $entry 'Compiled' '2.0.0-prev001')
                (& $entry 'Absent' '3.0.0' -Installed $false)
            ) -BuildToolDependencies @(
                (& $entry 'Pester' '6.3.0' -Direct $true)
            )
            $result = Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile
            $manifest = & $packageManifest $made.Package
            $section = $manifest.Data.PrivateData.ModuleForge
        }
        It 'Should write each dependency, in the order the setup file has them' {
            $section.Dependencies | Should -HaveCount 4
            $section.Dependencies.Name | Should -Be @('Top', 'Left', 'Compiled', 'Absent')
            $section.Dependencies.Version | Should -Be @('1.0.0', '1.0.0', '2.0.0-prev001', '3.0.0')
        }
        It 'Should write every field of an entry' {
            $top = $section.Dependencies[0]
            $top.Repository | Should -Be 'PSGallery'
            $top.RepositoryUri | Should -Be 'https://www.powershellgallery.com/api/v2'
            $top.Psd1SHA256 | Should -Be 'psd1-Top'
            $top.Psm1SHA256 | Should -Be 'psm1-Top'
            $top.ContentSHA256 | Should -Be 'content-Top'
            $top.DependsOn | Should -Be @('Left@1.0.0', 'Absent@3.0.0')
            $top.Direct | Should -BeExactly $true
            $top.Installed | Should -BeExactly $true
        }
        It 'Should leave out what an entry has no value for, and keep an empty DependsOn' {
            $section.Dependencies[1].ContainsKey('RepositoryUri') | Should -BeFalse -Because 'only PSGallery and MAR are written with a URI'
            $section.Dependencies[2].ContainsKey('Psm1SHA256') | Should -BeFalse -Because 'a compiled module has no .psm1'
            $section.Dependencies[1].ContainsKey('DependsOn') | Should -BeTrue
            $section.Dependencies[1].DependsOn | Should -HaveCount 0
            $section.Dependencies[1].Direct | Should -BeExactly $false
        }
        It 'Should write a module that is declared and was not installed, as not installed' {
            $absent = $section.Dependencies[3]
            $absent.Installed | Should -BeExactly $false
            $absent.ContainsKey('ContentSHA256') | Should -BeFalse
        }
        It 'Should write the build tools and the environment' {
            , $section.BuildToolDependencies | Should -BeOfType [array]
            $section.BuildToolDependencies[0].Name | Should -Be 'Pester'
            $section.Environment.PSVersion | Should -Be '7.6.0'
            $section.Environment.OS | Should -Be 'Ubuntu 24.04'
            $section.Environment.ContainsKey('RunnerImage') | Should -BeFalse -Because 'it was empty'
        }
        It 'Should keep everything the manifest already held' {
            $section.Version | Should -Be '1.6.0'
            $section.Psd1SHA256 | Should -Be 'aaa'
            $section.Source.Commit | Should -Be 'abc123'
            @($section.Keys | Sort-Object) | Should -Be @('BuildToolDependencies', 'Dependencies', 'Environment', 'Psd1SHA256', 'Source', 'Version')
            $manifest.Data.PrivateData.PSData.Tags | Should -Be @('one', 'two')
            $manifest.Data.ModuleVersion | Should -Be '1.2.0'
        }
        It 'Should write the new keys at the indent the section''s keys have, before the brace that closes it' {
            $manifest.Text | Should -Match "(?m)^ {12}Dependencies = @\($"
            $manifest.Text | Should -Match "(?m)^ {12}Environment = @\{$"
            $manifest.Text | Should -Match "(?m)^ {12}\}\n {8}\}\n {4}\}\n\}$"
        }
        It 'Should change no other file in the package' {
            $filesAfter = & $packageFiles $made.Package
            @($filesAfter.Keys | Sort-Object) | Should -Be @($filesBefore.Keys | Sort-Object)
            foreach($name in $filesBefore.Keys | Where-Object { $_ -ne 'TestModule.psd1' })
            {
                $filesAfter[$name] | Should -Be $filesBefore[$name] -Because "$name isn't the manifest"
            }
            $filesAfter['TestModule.psd1'] | Should -Not -Be $filesBefore['TestModule.psd1']
        }
        It 'Should give the hashes of the package as it now is' {
            $filesAfter = & $packageFiles $made.Package
            $result.Recorded | Should -BeTrue
            $result.ComparedWithBuild | Should -BeFalse
            $result.Module | Should -Be 'TestModule'
            $result.Dependencies | Should -Be 4
            $result.BuildToolDependencies | Should -Be 1
            $result.Psd1SHA256 | Should -Be $filesAfter['TestModule.psd1']
            $result.Psm1SHA256 | Should -Be $filesAfter['TestModule.psm1']
            $result.PackageSHA256 | Should -Be (Get-FileHash -LiteralPath $made.Package -Algorithm SHA256).Hash.ToLower()
        }
        It 'Should refuse a package that already has a record, and leave it as it was' {
            $hash = (Get-FileHash -LiteralPath $made.Package).Hash
            { Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile } | Should -Throw '*already has Dependencies, BuildToolDependencies, Environment in PrivateData.ModuleForge*'
            (Get-FileHash -LiteralPath $made.Package).Hash | Should -Be $hash
        }
    }

    Context 'the manifest it writes into' {
        It 'Should write empty lists, and no Environment, when the setup file has none' {
            $made = & $newPackage 'empty'
            $setupFile = & $newSetup $made.Root -Environment $null
            $result = Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile
            $section = (& $packageManifest $made.Package).Data.PrivateData.ModuleForge
            $result.Dependencies | Should -Be 0
            $section.ContainsKey('Dependencies') | Should -BeTrue
            $section.Dependencies | Should -HaveCount 0
            $section.BuildToolDependencies | Should -HaveCount 0
            $section.ContainsKey('Environment') | Should -BeFalse
        }
        It 'Should keep <Case> line endings' -ForEach @(
            @{ Case = 'Windows'; Newline = "`r`n" }
            @{ Case = 'Unix'; Newline = "`n" }
        ) {
            $made = & $newPackage "newline$Case" -ManifestText ($manifestLines -join $Newline)
            $setupFile = & $newSetup $made.Root -Dependencies @((& $entry 'Top' '1.0.0'))
            $null = Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile
            $text = (& $packageManifest $made.Package).Text
            if($Newline -eq "`n")
            {
                $text | Should -Not -Match "`r"
            }else{
                $text | Should -Not -Match "(?<!`r)`n"
            }
        }
        It 'Should keep the encoding the manifest had: <Case>' -ForEach @(
            @{ Case = 'UTF-8 with a byte order mark'; Encoding = [System.Text.UTF8Encoding]::new($true); Preamble = 239, 187, 191 }
            @{ Case = 'UTF-8 without one'; Encoding = [System.Text.UTF8Encoding]::new($false); Preamble = 64 }
            @{ Case = 'UTF-16'; Encoding = [System.Text.UnicodeEncoding]::new($false, $true); Preamble = 255, 254 }
        ) {
            $made = & $newPackage "encoding$($Preamble -join '')" -Encoding $Encoding
            $setupFile = & $newSetup $made.Root -Dependencies @((& $entry 'Top' '1.0.0'))
            $null = Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile
            $manifest = & $packageManifest $made.Package
            @($manifest.Bytes | Select-Object -First $Preamble.Count) | Should -Be $Preamble
            $manifest.Data.PrivateData.ModuleForge.Dependencies[0].Name | Should -Be 'Top'
        }
        It 'Should write into a section written on one line' {
            $made = & $newPackage 'oneLine' -ManifestText "@{`n    ModuleVersion = '1.0.0'`n    PrivateData = @{`n        ModuleForge = @{ Version = '1.6.0' }`n    }`n}"
            $setupFile = & $newSetup $made.Root -Dependencies @((& $entry 'Top' '1.0.0'))
            $null = Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile
            $section = (& $packageManifest $made.Package).Data.PrivateData.ModuleForge
            $section.Version | Should -Be '1.6.0'
            $section.Dependencies[0].Name | Should -Be 'Top'
        }
        It 'Should write no record, with a warning, when the manifest has no ModuleForge section' {
            $made = & $newPackage 'noSection' -ManifestText "@{`n    ModuleVersion = '1.0.0'`n    PrivateData = @{`n        PSData = @{ Tags = @('one') }`n    }`n}"
            $setupFile = & $newSetup $made.Root -Dependencies @((& $entry 'Top' '1.0.0'))
            $hash = (Get-FileHash -LiteralPath $made.Package).Hash
            $result = Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile -WarningVariable warnings -WarningAction SilentlyContinue
            $result.Recorded | Should -BeFalse
            $result.PackageSHA256 | Should -Be $hash
            "$warnings" | Should -BeLike '*no PrivateData.ModuleForge section*'
            (Get-FileHash -LiteralPath $made.Package).Hash | Should -Be $hash
        }
        It 'Should refuse a manifest that holds more than data, and leave the package as it was' {
            $made = & $newPackage 'notData' -ManifestText ($defaultManifest.Replace("ModuleVersion = '1.2.0'", 'ModuleVersion = (Get-Date).Year'))
            $setupFile = & $newSetup $made.Root
            $hash = (Get-FileHash -LiteralPath $made.Package).Hash
            { Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile } | Should -Throw '*Cannot generate a PowerShell object for a ScriptBlock evaluating dynamic expressions*'
            (Get-FileHash -LiteralPath $made.Package).Hash | Should -Be $hash
        }
    }

    Context 'what the setup file holds' {
        It 'Should write a value holding quotes as that value, never as keys of its own' {
            $made = & $newPackage 'quotes'
            $odd = "x'; Injected = 'y"
            $typographic = "a$([char]0x2019); Injected = $([char]0x2018)b"
            $setupFile = & $newSetup $made.Root -Dependencies @(
                (& $entry $odd '1.0.0' -DependsOn "a', 'b'); Injected = @('c")
                (& $entry $typographic '1.0.0')
            )
            $null = Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile
            $section = (& $packageManifest $made.Package).Data.PrivateData.ModuleForge
            $section.Dependencies[0].Name | Should -BeExactly $odd
            $section.Dependencies[0].DependsOn | Should -Be @("a', 'b'); Injected = @('c")
            $section.Dependencies[1].Name | Should -BeExactly $typographic
            $section.ContainsKey('Injected') | Should -BeFalse
            $section.Dependencies[0].ContainsKey('Injected') | Should -BeFalse
        }
        It 'Should write only the fields a record has, whatever else an entry holds' {
            $made = & $newPackage 'extraFields'
            $extra = & $entry 'Top' '1.0.0'
            $extra.Token = 'not for the manifest'
            $extra.Path = 'C:\somewhere'
            $setupFile = & $newSetup $made.Root -Dependencies @($extra) -Environment ([ordered]@{ PSVersion = '7.6.0'; UserName = 'someone' })
            $null = Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile
            $manifest = & $packageManifest $made.Package
            $manifest.Text | Should -Not -Match 'not for the manifest|somewhere|someone'
            @($manifest.Data.PrivateData.ModuleForge.Environment.Keys) | Should -Be 'PSVersion'
        }
        It 'Should keep a value with a line break on one line' {
            $made = & $newPackage 'lineBreak'
            $setupFile = & $newSetup $made.Root -Environment ([ordered]@{ OS = "Linux`n  6.8" })
            $null = Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile
            (& $packageManifest $made.Package).Data.PrivateData.ModuleForge.Environment.OS | Should -Be 'Linux 6.8'
        }
        It 'Should refuse a setup file of a version it does not read' {
            $made = & $newPackage 'schema'
            $setupFile = & $newSetup $made.Root -SchemaVersion 2
            { Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile } | Should -Throw '*SchemaVersion should be 1*'
        }
        It 'Should refuse a file that is not a package' {
            $made = & $newPackage 'notPackage'
            $setupFile = & $newSetup $made.Root
            { Add-MFDependencyRecord -NugetPackagePath $setupFile -SetupFile $setupFile } | Should -Throw "*isn't a .nupkg file*"
        }
    }

    Context 'checking the package against the build' {
        BeforeEach{
            $made = & $newPackage "build$(New-Guid)"
            $setupFile = & $newSetup $made.Root -Dependencies @((& $entry 'Top' '1.0.0'))
        }
        It 'Should write the record when the package holds what was built' {
            $result = Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile -BuildPath $made.Build
            $result.Recorded | Should -BeTrue
            $result.ComparedWithBuild | Should -BeTrue
            $result.Psm1SHA256 | Should -Be (Get-FileHash -LiteralPath (Join-Path $made.Build 'TestModule.psm1') -Algorithm SHA256).Hash.ToLower()
        }
        It 'Should stop, naming the file, when <Case>' -ForEach @(
            @{ Case = 'the root module in the package was changed'; File = 'TestModule.psm1'; Message = "*TestModule.psm1 in the package isn't the file that was built*" }
            @{ Case = 'another file in the package was changed'; File = 'resource/data.txt'; Message = "*resource/data.txt in the package isn't the file that was built*" }
            @{ Case = 'the manifest in the package was changed'; File = 'TestModule.psd1'; Message = "*TestModule.psd1 in the package isn't the file that was built*" }
        ) {
            Add-Content -LiteralPath (Join-Path $made.Pack $File) -Value '#changed after the build'
            & $repack $made
            $hash = (Get-FileHash -LiteralPath $made.Package).Hash
            { Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile -BuildPath $made.Build } | Should -Throw $Message
            (Get-FileHash -LiteralPath $made.Package).Hash | Should -Be $hash -Because 'nothing is written when a check fails'
        }
        It 'Should stop when the package holds a file that was not built' {
            Set-Content -LiteralPath (Join-Path $made.Pack 'resource/added.ps1') -Value 'added'
            & $repack $made
            { Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile -BuildPath $made.Build } | Should -Throw "*resource/added.ps1 is in the package, and wasn't built*"
        }
        It 'Should stop when a file that was built is not in the package' {
            Remove-Item -LiteralPath (Join-Path $made.Pack 'resource/data.txt')
            & $repack $made
            { Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile -BuildPath $made.Build } | Should -Throw "*resource/data.txt was built, and isn't in the package*"
        }
        It 'Should name every difference at once' {
            Add-Content -LiteralPath (Join-Path $made.Pack 'TestModule.psm1') -Value '#changed'
            Set-Content -LiteralPath (Join-Path $made.Pack 'added.ps1') -Value 'added'
            & $repack $made
            $thrown = { Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile -BuildPath $made.Build } | Should -Throw "*doesn't hold what is in*" -PassThru
            "$thrown" | Should -BeLike '*TestModule.psm1 in the package*'
            "$thrown" | Should -BeLike '*added.ps1 is in the package*'
        }
        It 'Should find a file whose name the package wrote with escapes' {
            Set-Content -LiteralPath (Join-Path $made.Build 'resource/my file.txt') -Value 'spaced'
            Set-Content -LiteralPath (Join-Path $made.Pack 'resource/my%20file.txt') -Value 'spaced'
            & $repack $made
            (Add-MFDependencyRecord -NugetPackagePath $made.Package -SetupFile $setupFile -BuildPath $made.Build).Recorded | Should -BeTrue
        }
    }

    Context 'a package PSResourceGet made' {
        BeforeAll{
            $real = Join-Path ([System.IO.Path]::GetTempPath()) "mfRecordTest_$(New-Guid)"
            $realBuild = Join-Path $real 'build/MFRecordProbe'
            $realRepository = Join-Path $real 'repository'
            $realSaved = Join-Path $real 'saved'
            $null = New-Item -ItemType Directory -Path (Join-Path $realBuild 'resource'), $realRepository, $realSaved -Force
            Set-Content -LiteralPath (Join-Path $realBuild 'MFRecordProbe.psm1') -Value 'function Get-MFRecordProbe { 1 }'
            Set-Content -LiteralPath (Join-Path $realBuild 'resource/my file [1].txt') -Value 'spaced'
            New-ModuleManifest -Path (Join-Path $realBuild 'MFRecordProbe.psd1') -RootModule 'MFRecordProbe.psm1' -ModuleVersion '1.0.0' -Description 'A module for the tests' -Author 'Pester' -FunctionsToExport 'Get-MFRecordProbe' -PrivateData @{ ModuleForge = 'Placeholder' }
            #The section, as Build-MFProject writes it over its placeholder
            $realManifest = Join-Path $realBuild 'MFRecordProbe.psd1'
            $realText = Get-Content -LiteralPath $realManifest -Raw
            $realText = [regex]::Replace($realText, "(?m)^(?<indent>[ \t]*)ModuleForge = 'Placeholder'", { param($match) (Format-MFManifestBlock -Name 'ModuleForge' -Data ([ordered]@{ Version = '1.6.0'; BuildDate = '2026-12-22T00:00:00+00:00' }) -Indent $match.Groups['indent'].Value) -replace "`n", [Environment]::NewLine })
            Set-Content -LiteralPath $realManifest -Value $realText -NoNewline -Encoding utf8
            $realName = "MFRecord$((New-Guid).ToString('N').Substring(0, 8))"
            Register-PSResourceRepository -Name $realName -Uri $realRepository -Trusted
            Publish-PSResource -Path $realBuild -Repository $realName -SkipDependenciesCheck
            $realPackage = (Get-ChildItem -LiteralPath $realRepository -Filter '*.nupkg').FullName
            $realSetup = & $newSetup $real -Dependencies @((& $entry 'Top' '1.0.0' -Direct $true)) -BuildToolDependencies @((& $entry 'Pester' '6.3.0'))
            $realResult = Add-MFDependencyRecord -NugetPackagePath $realPackage -SetupFile $realSetup -BuildPath $realBuild
            Save-PSResource -Name 'MFRecordProbe' -Repository $realName -Path $realSaved -TrustRepository -SkipDependencyCheck
            $savedManifest = Join-Path $realSaved 'MFRecordProbe/1.0.0/MFRecordProbe.psd1'
        }
        AfterAll{
            Unregister-PSResourceRepository -Name $realName -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $real -Recurse -Force -ErrorAction SilentlyContinue
        }
        It 'Should hold what was built, so the check passes and the record is written' {
            $realResult.Recorded | Should -BeTrue
            $realResult.ComparedWithBuild | Should -BeTrue
        }
        It 'Should still be a package PSResourceGet installs, with the record in the installed manifest' {
            $section = (Import-PowerShellDataFile -LiteralPath $savedManifest).PrivateData.ModuleForge
            $section.Version | Should -Be '1.6.0'
            $section.Dependencies[0].Name | Should -Be 'Top'
            $section.Dependencies[0].Direct | Should -BeExactly $true
            $section.BuildToolDependencies[0].Name | Should -Be 'Pester'
            $section.Environment.PSEdition | Should -Be 'Core'
        }
        It 'Should give the hash of the manifest that gets installed' {
            $realResult.Psd1SHA256 | Should -Be (Get-FileHash -LiteralPath $savedManifest -Algorithm SHA256).Hash.ToLower()
            $realResult.Psm1SHA256 | Should -Be (Get-FileHash -LiteralPath (Join-Path $realSaved 'MFRecordProbe/1.0.0/MFRecordProbe.psm1') -Algorithm SHA256).Hash.ToLower()
        }
        It 'Should still load as a module' {
            (Test-ModuleManifest -Path $savedManifest).Version | Should -Be '1.0.0'
        }
    }
}
