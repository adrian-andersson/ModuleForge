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
        PSData = @{ Prerelease = 'prev003'; ExternalModuleDependencies = @('Elsewhere') }
        ModuleForge = @{
            Version = '1.7.0'
            Psm1SHA256 = 'f0f0f0f0'
            Dependencies = @(
                @{ Name = 'Needed'; Version = '1.4.0'; Repository = 'PSGallery'; RepositoryUri = 'https://www.powershellgallery.com/api/v2'; ContentSHA256 = 'a1a1'; DependsOn = @('Below@2.0.0-beta1', 'Gone@1.0.0'); Direct = $true; Installed = $true }
                @{ Name = 'Below'; Version = '2.0.0-beta1'; Repository = 'Vetted'; ContentSHA256 = 'b2b2'; DependsOn = @(); Direct = $false; Installed = $true }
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
    }

    It 'gives a signed copy the release it''s of as its ancestor, with that package''s hash, and any other release none' {
        $main.PSObject.Properties.Name | Should -Not -Contain 'pedigree'
        $copy = & $newPackage 'copy' @{ 'SbomModule.psd1' = "@{ ModuleVersion = '1.7.1'; PrivateData = @{ ModuleForge = @{ Version = '1.7.0'; Dependencies = @(); SignedFrom = 'v1.7.0' } } }"; 'SbomModule.psm1' = '#' }
        $copyPath = Join-Path $TestDrive 'copy.json'
        $signed = @{ PackagePath = $copy; ModuleName = 'SbomModule'; Path = $copyPath; UnsignedPackageSHA256 = 'AB' * 32 }
        $null = & (Join-Path $scripts 'signing/New-MFReleaseSbom.ps1') @signed -SignedFrom 'v1.7.0'
        $read = Get-Content -LiteralPath $copyPath -Raw | ConvertFrom-Json
        $read.metadata.component.version | Should -Be '1.7.1'
        $ancestors = @($read.metadata.component.pedigree.ancestors)
        $ancestors.Count | Should -Be 1
        $ancestors[0].name, $ancestors[0].version, $ancestors[0].hashes[0].content | Should -Be 'SbomModule', '1.7.0', ('ab' * 32)
        $ancestors[0].'bom-ref' | Should -Not -Be $read.metadata.component.'bom-ref'
        { & (Join-Path $scripts 'signing/New-MFReleaseSbom.ps1') @signed -SignedFrom 'v1.6.0' } | Should -Throw '*says it''s a signed copy of v1.7.0, not v1.6.0*'
    }

    It 'names the ancestor of a signed copy whose manifest has no record, as an older ModuleForge built it' {
        $old = & $newPackage 'old' @{ 'SbomModule.psd1' = "@{ ModuleVersion = '1.7.1' }"; 'SbomModule.psm1' = '#' }
        $oldPath = Join-Path $TestDrive 'old.json'
        $null = & (Join-Path $scripts 'signing/New-MFReleaseSbom.ps1') -PackagePath $old -ModuleName 'SbomModule' -Path $oldPath -SignedFrom 'v1.7.0' -UnsignedPackageSHA256 ('ab' * 32) -WarningAction SilentlyContinue
        (Get-Content -LiteralPath $oldPath -Raw | ConvertFrom-Json).metadata.component.pedigree.ancestors[0].version | Should -Be '1.7.0'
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
        & $propertyOf $read.metadata.component.components[0] 'signedBy' | Should -Match 'CN=Microsoft Corporation.*Not verified'
    }
}
