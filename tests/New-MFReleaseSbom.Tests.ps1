# NOTE: This lives in the dedicated /tests folder as the script it checks (source/resource/scripts) isn't discovered
# alongside functions. The SBOM of a real release was checked against CycloneDX's own schema, bom-1.6.schema.json, which
# is too big to keep here, so these check the values and the rules the format has for them.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

Describe 'New-MFReleaseSbom.ps1' {
    BeforeAll{
        #Walk up from this test to the project root, so it runs the same from any working directory
        $projectRoot = $PSScriptRoot
        while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
        $scripts = Join-Path $projectRoot 'source/resource/scripts'
        $hashOf = { param([byte[]]$Bytes) [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLower() }

        #A compiled assembly, as bin/ holds one
        $assemblyPath = Join-Path $TestDrive 'Tool.dll'
        Add-Type -TypeDefinition '[assembly: System.Reflection.AssemblyVersion("2.3.4.0")] public class MFSbomTestTool { }' -OutputAssembly $assemblyPath
        $assembly = [IO.File]::ReadAllBytes($assemblyPath)
        #Add-Type names it, not the file
        $assemblyName = [Reflection.AssemblyName]::GetAssemblyName($assemblyPath).Name

        #A package holding these files: text, or bytes
        $newPackage = {
            param([string]$Name, [hashtable]$Files)
            $path = Join-Path $TestDrive "$Name.nupkg"
            $zip = [IO.Compression.ZipFile]::Open($path, 'Create')
            foreach($file in $Files.Keys)
            {
                $bytes = if($Files[$file] -is [byte[]]){ $Files[$file] }else{ [Text.Encoding]::UTF8.GetBytes($Files[$file]) }
                $stream = $zip.CreateEntry($file).Open()
                $stream.Write($bytes, 0, $bytes.Length)
                $stream.Dispose()
            }
            $zip.Dispose()
            $path
        }
        $manifest = @'
@{
    ModuleVersion = '1.2.0'
    Author = 'A. Author'
    Description = 'Tests an SBOM'
    RequiredModules = @(@{ ModuleName = 'Needed'; ModuleVersion = '1.0.0' })
    PrivateData = @{
        PSData = @{ LicenseUri = 'https://example.org/module'; Prerelease = 'prev003'; ExternalModuleDependencies = @('Elsewhere') }
        ModuleForge = @{
            Version = '1.7.0'
            Psd1SHA256 = 'e0e0e0e0'
            Psm1SHA256 = 'f0f0f0f0'
            BuildDate = '2027-01-01T13:09:06+00:00'
            Source = @{ Platform = 'GitHub Actions'; Commit = 'abab'; RunId = '571' }
            Environment = @{ PSVersion = '7.6.11'; RunnerImage = '' }
            Dependencies = @(
                @{ Name = 'Needed'; Version = '1.4.0'; Author = 'N. Author'; LicenseUri = 'https://example.org/needed'; Repository = 'PSGallery'; RepositoryUri = 'https://www.powershellgallery.com/api/v2'; Psd1SHA256 = 'd1d1'; Psm1SHA256 = 'd2d2'; ContentSHA256 = 'a1a1'; DependsOn = @('Below@2.0.0-beta1', 'Gone@1.0.0'); Direct = $true; Installed = $true }
                @{ Name = 'Below'; Version = '2.0.0-beta1'; Author = 'B. Author'; LicenseUri = 'see LICENSE'; Repository = 'Vetted'; ContentSHA256 = 'b2b2'; DependsOn = @(); Direct = $false; Installed = $true }
                @{ Name = 'Elsewhere'; Version = '3.0.0'; DependsOn = @(); Direct = $true; Installed = $false }
            )
            BuildToolDependencies = @(
                @{ Name = 'Pester'; Version = '6.3.0'; Repository = 'PSGallery'; RepositoryUri = 'https://www.powershellgallery.com/api/v2'; ContentSHA256 = 'c3c3'; DependsOn = @(); Direct = $true; Installed = $true }
                @{ Name = 'Needed'; Version = '1.4.0'; Repository = 'PSGallery'; ContentSHA256 = 'a1a1'; DependsOn = @(); Direct = $true; Installed = $true }
            )
        }
    }
}
'@
        $package = & $newPackage 'SbomModule.1.2.0-prev003' @{
            'SbomModule.psd1' = $manifest; 'SbomModule.psm1' = 'function Get-Thing{ }'; 'resource/data.txt' = 'data'
            'bin/Tool.dll' = $assembly; 'bin/notes.txt' = 'text'
            'SbomModule.nuspec' = '<package />'; '_rels/.rels' = '<Relationships />'; '[Content_Types].xml' = '<Types />'
        }
        $sbomPath = Join-Path $TestDrive 'out/bom.json'
        $result = & (Join-Path $scripts 'signing/New-MFReleaseSbom.ps1') -PackagePath $package -ModuleName 'SbomModule' -Path $sbomPath
        $sbom = Get-Content -LiteralPath $sbomPath -Raw | ConvertFrom-Json
        $main = $sbom.metadata.component
        $component = @{}
        foreach($item in $sbom.components){ $component[$item.name] = $item }
        #A property of a component, by its name without moduleforge:
        $propertyOf = { param($Component, [string]$Name) ($Component.properties | Where-Object { $_.name -ceq "moduleforge:$Name" }).value }
    }

    It 'writes CycloneDX 1.6, and returns its hash and what it lists' {
        $sbom.bomFormat | Should -BeExactly 'CycloneDX'
        $sbom.specVersion | Should -BeExactly '1.6'
        $sbom.serialNumber | Should -Match '^urn:uuid:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        $result.SHA256 | Should -Be (Get-FileHash -LiteralPath $sbomPath -Algorithm SHA256).Hash.ToLower()
        $result.Dependencies, $result.BuildTools, $result.BinFiles | Should -Be 3, 2, 2
    }

    It 'describes the module by its package, with its prerelease in the version' {
        $main.name, $main.version | Should -Be 'SbomModule', '1.2.0-prev003'
        $main.authors.name | Should -Be 'A. Author'
        $main.hashes.content | Should -Be (Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash.ToLower()
        $main.PSObject.Properties.Name | Should -Not -Contain 'purl' -Because 'without an address, it would mean nuget.org'
    }

    It 'gives the same hash over every file as release.json does' {
        $files = @{}
        $zip = [IO.Compression.ZipFile]::OpenRead($package)
        foreach($entry in $zip.Entries){ $stream = $entry.Open(); $files[$entry.FullName] = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($stream)).ToLower(); $stream.Dispose() }
        $zip.Dispose()
        $identitySplat = @{
            Path = Join-Path $TestDrive 'release.json'; ModuleName = 'SbomModule'; Version = '1.2.0-prev003'; Commit = 'ab' * 20
            PackageName = Split-Path $package -Leaf; PackageSHA256 = (Get-FileHash -LiteralPath $package).Hash; PackagePath = $package
            Psd1SHA256 = $files['SbomModule.psd1']; Psm1SHA256 = $files['SbomModule.psm1']; SbomPath = $sbomPath
            Repository = 'https://github.com/owner/SbomModule'; RunId = '1'; RunAttempt = '1'
        }
        $identity = & (Join-Path $scripts 'signing/New-MFReleaseIdentity.ps1') @identitySplat
        & $propertyOf $main 'contentSHA256' | Should -Be $identity.ContentSHA256
        $identity.Sbom.Name, $identity.Sbom.Format, $identity.Sbom.SHA256 | Should -Be 'bom.json', 'CycloneDX 1.6', $result.SHA256
    }

    It 'gives the hash of the manifest, the module file and every other file, as release.json does' {
        & $propertyOf $main 'psd1SHA256' | Should -Be (& $hashOf ([Text.Encoding]::UTF8.GetBytes($manifest)))
        & $propertyOf $main 'psm1SHA256' | Should -Be (& $hashOf ([Text.Encoding]::UTF8.GetBytes('function Get-Thing{ }')))
        $main.components.name | Should -Be 'SbomModule.psd1', 'SbomModule.psm1', 'bin/Tool.dll', 'bin/notes.txt', 'resource/data.txt'
        $data = $main.components | Where-Object { $_.name -eq 'resource/data.txt' }
        $data.hashes.content | Should -Be (& $hashOf ([Text.Encoding]::UTF8.GetBytes('data')))
        $data.PSObject.Properties.Name | Should -Not -Contain 'properties' -Because 'only what''s in bin/ has an origin nothing records'
    }

    It 'gives everything in the manifest''s ModuleForge block, on the module or the entry it''s about, and nothing that''s empty' {
        $build = @{}
        foreach($item in $main.properties | Where-Object { $_.name -like 'moduleforge:build:*' }){ $build[$item.name.Substring(18)] = $item.value }
        ($build.Keys | Sort-Object) | Should -Be 'BuildDate', 'Environment.PSVersion', 'Source.Commit', 'Source.Platform', 'Source.RunId' -Because 'ModuleForge''s version and hashes are on its own entry'
        $build.'Source.Commit', $build.'Environment.PSVersion' | Should -Be 'abab', '7.6.11'
        #From the text, as ConvertFrom-Json turns a date into local time
        Get-Content -LiteralPath $sbomPath -Raw | Should -Match '"moduleforge:build:BuildDate",\s+"value": "2027-01-01T13:09:06\+00:00"'
        & $propertyOf $component.Needed 'psd1SHA256' | Should -Be 'd1d1'
        & $propertyOf $component.Needed 'psm1SHA256' | Should -Be 'd2d2'
        & $propertyOf $component.Needed 'direct' | Should -BeExactly 'true'
        & $propertyOf $component.Below 'direct' | Should -BeExactly 'false'
        $component.ModuleForge.version | Should -Be '1.7.0'
        & $propertyOf $component.ModuleForge 'psd1SHA256' | Should -Be 'e0e0e0e0'
        & $propertyOf $component.ModuleForge 'psm1SHA256' | Should -Be 'f0f0f0f0'
    }

    It 'gives the block''s own hash, the same after signing and with either line ending, and another when it changes' {
        $recordHash = {
            param([string]$Text)
            $file = & $newPackage "record$([guid]::NewGuid().ToString('n'))" @{ 'SbomModule.psd1' = $Text; 'SbomModule.psm1' = '#' }
            $null = & (Join-Path $scripts 'signing/New-MFReleaseSbom.ps1') -PackagePath $file -ModuleName 'SbomModule' -Path "$file.json"
            & $propertyOf (Get-Content -LiteralPath "$file.json" -Raw | ConvertFrom-Json).metadata.component 'buildRecordSHA256'
        }
        $lf = $manifest -replace '\r\n', "`n"
        $start = $lf.IndexOf('@{', $lf.IndexOf('ModuleForge = @{'))
        $expected = & $hashOf ([Text.Encoding]::UTF8.GetBytes($lf.Substring($start, $lf.LastIndexOf('}', $lf.LastIndexOf('}', $lf.LastIndexOf('}') - 1) - 1) + 1 - $start)))
        & $propertyOf $main 'buildRecordSHA256' | Should -Be $expected
        & $recordHash "$lf`n# SIG # Begin signature block`n# AAAA`n# SIG # End signature block`n" | Should -Be $expected
        & $recordHash ($lf -replace "`n", "`r`n") | Should -Be $expected
        & $recordHash $lf.Replace("'abab'", "'cdcd'") | Should -Not -Be $expected
    }

    It 'marks what the module needs as required, and what only built it as excluded' {
        foreach($name in 'Needed', 'Below', 'Elsewhere'){ $component[$name].scope | Should -Be 'required' -Because $name }
        foreach($name in 'Pester', 'ModuleForge'){ $component[$name].scope | Should -Be 'excluded' -Because $name }
    }

    It 'lists a module that is both once, as one the module needs' {
        @($sbom.components | Where-Object { $_.name -eq 'Needed' }).Count | Should -Be 1
        $references = @($main.'bom-ref') + @($main.components.'bom-ref') + @($sbom.components.'bom-ref')
        @($references | Select-Object -Unique).Count | Should -Be $references.Count
    }

    It 'gives a package URL only for a module from PSGallery, and names any other feed' {
        $component.Needed.purl | Should -BeExactly 'pkg:nuget/Needed@1.4.0?repository_url=https://www.powershellgallery.com/api/v2'
        $component.Below.PSObject.Properties.Name | Should -Not -Contain 'purl'
        & $propertyOf $component.Below 'repository' | Should -Be 'Vetted'
    }

    It 'gives the author and licence a manifest declares, and neither when it has none' {
        $component.Needed.authors.name | Should -Be 'N. Author'
        $component.Needed.licenses.license.url | Should -Be 'https://example.org/needed'
        $component.Needed.licenses.license.acknowledgement | Should -BeExactly 'declared' -Because 'nothing has read the licence itself'
        $main.licenses.license.url | Should -Be 'https://example.org/module'
        $component.Below.authors.name | Should -Be 'B. Author'
        $component.Below.PSObject.Properties.Name | Should -Not -Contain 'licenses' -Because 'what it gives isn''t an address'
        $component.Pester.PSObject.Properties.Name | Should -Not -Contain 'authors'
        $component.Pester.PSObject.Properties.Name | Should -Not -Contain 'licenses'
    }

    It 'says when a dependency is only known by name' {
        & $propertyOf $component.Elsewhere 'recorded' | Should -Match 'wasn''t installed'
        & $propertyOf $component.Needed 'recorded' | Should -BeNullOrEmpty
    }

    It 'records which module needs which, pointing only to ones it lists' {
        $needs = @{}
        foreach($item in $sbom.dependencies){ $needs[$item.ref] = @($item.dependsOn) }
        $needs['SbomModule@1.2.0-prev003'] | Should -Be 'Needed@1.4.0', 'Elsewhere@3.0.0'
        $needs['Needed@1.4.0'] | Should -Be @('Below@2.0.0-beta1')
        $needs.Count | Should -Be $sbom.dependencies.Count
    }

    It 'lists each file under bin, with an assembly''s own name and version, and its origin as unknown' {
        $dll = $main.components | Where-Object { $_.name -eq 'bin/Tool.dll' }
        $dll.hashes.content | Should -Be (& $hashOf $assembly)
        $dll.version | Should -Be '2.3.4.0'
        & $propertyOf $dll 'assembly' | Should -Be $assemblyName
        & $propertyOf $dll 'origin' | Should -Be 'unknown'
        & $propertyOf $dll 'signedBy' | Should -BeNullOrEmpty
        $text = $main.components | Where-Object { $_.name -eq 'bin/notes.txt' }
        $text.PSObject.Properties.Name | Should -Not -Contain 'version'
        & $propertyOf $text 'origin' | Should -Be 'unknown'
    }

    It 'doesn''t load the assembly it reads' {
        [AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -eq $assemblyName } | Should -BeNullOrEmpty
    }

    It 'warns, and lists only the module, when the manifest has no record of what built it' {
        $bare = & $newPackage 'bare' @{ 'SbomModule.psd1' = "@{ ModuleVersion = '1.0.0' }"; 'SbomModule.psm1' = '#' }
        $barePath = Join-Path $TestDrive 'bare.json'
        $null = & (Join-Path $scripts 'signing/New-MFReleaseSbom.ps1') -PackagePath $bare -ModuleName 'SbomModule' -Path $barePath -WarningVariable warned -WarningAction SilentlyContinue
        "$warned" | Should -Match 'no record of what it was built with'
        $read = Get-Content -LiteralPath $barePath -Raw | ConvertFrom-Json
        @($read.components).Count | Should -Be 0
        $read.metadata.component.version | Should -Be '1.0.0'
        $read.metadata.component.properties.name | Should -Be 'moduleforge:package', 'moduleforge:psd1SHA256', 'moduleforge:psm1SHA256', 'moduleforge:contentSHA256'
    }

    It 'stops for a package without the module''s manifest' {
        $empty = & $newPackage 'empty' @{ 'Other.psd1' = '@{}' }
        { & (Join-Path $scripts 'signing/New-MFReleaseSbom.ps1') -PackagePath $empty -ModuleName 'SbomModule' -Path (Join-Path $TestDrive 'x.json') } | Should -Throw '*empty.nupkg has no SbomModule.psd1*'
    }

    It 'names who an assembly''s signature is from, without saying it was checked' -Skip:(!$IsWindows) {
        #PowerShell's own, which is signed on Windows
        $signed = & $newPackage 'signed' @{ 'SbomModule.psd1' = "@{ ModuleVersion = '1.0.0' }"; 'SbomModule.psm1' = '#'; 'bin/Signed.dll' = [IO.File]::ReadAllBytes([psobject].Assembly.Location) }
        $signedPath = Join-Path $TestDrive 'signed.json'
        $null = & (Join-Path $scripts 'signing/New-MFReleaseSbom.ps1') -PackagePath $signed -ModuleName 'SbomModule' -Path $signedPath -WarningAction SilentlyContinue
        $read = Get-Content -LiteralPath $signedPath -Raw | ConvertFrom-Json
        & $propertyOf ($read.metadata.component.components | Where-Object { $_.name -eq 'bin/Signed.dll' }) 'signedBy' | Should -Match 'CN=Microsoft Corporation.*Not verified'
    }
}
