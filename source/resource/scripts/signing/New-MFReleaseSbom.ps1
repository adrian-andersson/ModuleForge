<#
    .SYNOPSIS
        Writes a release's SBOM, a list of what's in the module and what built it, as CycloneDX JSON.

    .DESCRIPTION
        An SBOM, a software bill of materials, is a file other tools read, such as a vulnerability scanner or an
        inventory. This one is a conversion, not a scan: everything about the module comes from the package itself. ModuleForge
        records what each release was built with in the manifest, and this writes that record in the CycloneDX 1.6
        format.

        It holds:
          - the module: its name, version and author, the package's SHA256, and, as properties, the SHA256 of its .psd1 and
            .psm1, and ContentSHA256, the one hash over every file that release.json and the release notes give
          - how it was built, from the ModuleForge block in the module's manifest: when, the commit and run, and the
            environment. Each is a property whose name is where it is in the block, such as
            moduleforge:build:Source.Commit. What the block says of a dependency, a build tool or the ModuleForge that
            built it is on that one's own entry, with its hashes. The project's sourceProvenance setting decides what the
            block holds, so the SBOM says no more than the manifest does
          - moduleforge:buildRecordSHA256, the SHA256 of that block. It's over the block's text, from its @{ to its }, as
            UTF-8 with LF line endings, so a module has the same one before and after it's signed
          - what the module needs when it runs, with the scope 'required', and which module needs which
          - the author and licence each of them, and the module itself, gives in its manifest, where it gives one. A
            licence is its address, marked as declared, as nothing has read what's there
          - what only built and tested it, such as Pester and ModuleForge, with the scope 'excluded', which is CycloneDX's word for a
            component that isn't there at runtime. A scanner can leave them out by it
          - each file in the module, with its SHA256. For a .NET assembly under bin/, its name and version, and who its
            signature names, too. Nothing records where what's in bin/ came from, so its origin is 'unknown'

        A module from PSGallery has a package URL, which is how a scanner looks it up. One from another feed has only
        the feed's name, as its address can name an organisation. The released module has none either: a NuGet package
        URL without an address means nuget.org, where another package could have the same name.

        The hash of a dependency is of its files as they were installed, not of a package, so it's a property,
        moduleforge:contentSHA256, not one of CycloneDX's own hashes, which a tool would compare with a download.

        Nothing in the package runs or is loaded: the manifest and any assembly are read as data. Needs only
        PowerShell 7: it does not import or depend on ModuleForge.

    .EXAMPLE
        ./scripts/signing/New-MFReleaseSbom.ps1 -PackagePath $package.FullName -ModuleName MyModule -Path (Join-Path $env:RUNNER_TEMP 'handover/bom.json')

        Writes bom.json for the package.

    .OUTPUTS
        [PSCustomObject] - Path, SHA256, Dependencies, BuildTools and BinFiles, the last three as counts

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #The .nupkg being released: the signed one, when the release is signed
    [Parameter(Mandatory)]
    [string]$PackagePath,
    #The module's name, whose .psd1 is at the root of the package
    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z0-9_][A-Za-z0-9_.-]*$')]
    [string]$ModuleName,
    #Where to write it, such as bom.json in the folder handed to the release job
    [Parameter(Mandatory)]
    [string]$Path
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem, System.Reflection.Metadata, System.Security.Cryptography.Pkcs

$hashOf = { param([byte[]]$Bytes) [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLower() }
#A property of ModuleForge's own. CycloneDX has names like these for what the format has no field for
$property = { param([string]$Name, [string]$Value) [ordered]@{ name = "moduleforge:$Name"; value = $Value } }

#A licence, as its manifest declares it. The address is its name too, as CycloneDX wants one and a manifest has none
$toLicense = {
    param([string]$Address)
    $uri = $null
    if([uri]::TryCreate($Address, [UriKind]::Absolute, [ref]$uri) -and $uri.Scheme -in 'https', 'http')
    {
        [ordered]@{ license = [ordered]@{ acknowledgement = 'declared'; name = $uri.AbsoluteUri; url = $uri.AbsoluteUri } }
    }
}

function Get-MFAssemblyDetail
{
    #What a .NET assembly says about itself, read from its bytes. Nothing for any other file
    PARAM([byte[]]$Bytes)
    $stream = [IO.MemoryStream]::new($Bytes, $false)
    $reader = [Reflection.PortableExecutable.PEReader]::new($stream)
    try{
        if(!$reader.HasMetadata){ return }
        $metadata = [Reflection.Metadata.PEReaderExtensions]::GetMetadataReader($reader)
        if(!$metadata.IsAssembly){ return }
        $name = $metadata.GetAssemblyDefinition().GetAssemblyName()
        #The signature, where there is one, is at the end of the file: eight bytes of header, then the signature itself
        $signer = $null
        $table = $reader.PEHeaders.PEHeader.CertificateTableDirectory
        if($table.Size -gt 8 -and $table.RelativeVirtualAddress + $table.Size -le $Bytes.Length)
        {
            $length = [BitConverter]::ToInt32($Bytes, $table.RelativeVirtualAddress)
            if($length -gt 8 -and $length -le $table.Size)
            {
                try{
                    $cms = [Security.Cryptography.Pkcs.SignedCms]::new()
                    $cms.Decode([byte[]]$Bytes[($table.RelativeVirtualAddress + 8)..($table.RelativeVirtualAddress + $length - 1)])
                    $signer = $cms.SignerInfos[0].Certificate.Subject
                }catch{
                    Write-Verbose "The signature of $($name.Name) can't be read, so its signer is left out: $($_.Exception.Message)"
                }
            }
        }
        [PSCustomObject]@{ Name = $name.Name; Version = "$($name.Version)"; Signer = $signer }
    }catch [BadImageFormatException]{
        Write-Verbose 'Not a file .NET made'
    }finally{
        $reader.Dispose()
        $stream.Dispose()
    }
}

$package = Get-Item -LiteralPath $PackagePath
$working = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfSbom_$([guid]::NewGuid())"
$null = New-Item -ItemType Directory -Path $working
$zip = [IO.Compression.ZipFile]::OpenRead($package.FullName)
try{
    $manifestEntry = $zip.GetEntry("$ModuleName.psd1")
    if(!$manifestEntry){ throw "$($package.Name) has no $ModuleName.psd1" }
    $manifestPath = Join-Path -Path $working -ChildPath 'manifest.psd1'
    [IO.Compression.ZipFileExtensions]::ExtractToFile($manifestEntry, $manifestPath)
    $manifest = Import-PowerShellDataFile -LiteralPath $manifestPath
    #The ModuleForge block as it's written, for its hash. Parsed, not run
    $blockText = $null
    $level = [Management.Automation.Language.Parser]::ParseFile($manifestPath, [ref]$null, [ref]$null).Find({ param($Ast) $Ast -is [Management.Automation.Language.HashtableAst] }, $false)
    foreach($key in 'PrivateData', 'ModuleForge')
    {
        $pair = $level.KeyValuePairs | Where-Object { "$($_.Item1.Value)" -eq $key } | Select-Object -First 1
        $level = if($pair){ $pair.Item2.Find({ param($Ast) $Ast -is [Management.Automation.Language.HashtableAst] }, $false) }
    }
    if($level){ $blockText = $level.Extent.Text -replace '\r\n', "`n" }

    #Every file of the module's, in the order and way New-MFReleaseIdentity.ps1 has them, so both give one ContentSHA256
    $files = [Collections.Generic.SortedDictionary[string,string]]::new([StringComparer]::Ordinal)
    $assemblies = @{}
    foreach($entry in $zip.Entries)
    {
        $name = $entry.FullName.Replace('\', '/')
        if($name.EndsWith('/') -or $name -in "$ModuleName.nuspec", '[Content_Types].xml', '_rels/.rels' -or $name -match '^package/services/metadata/core-properties/[^/]+\.psmdcp$'){ continue }
        $memory = [IO.MemoryStream]::new()
        $stream = $entry.Open()
        try{ $stream.CopyTo($memory) }finally{ $stream.Dispose() }
        $bytes = $memory.ToArray()
        $memory.Dispose()
        $files.Add($name, (& $hashOf $bytes))
        if($name -like 'bin/*'){ $assemblies[$name] = Get-MFAssemblyDetail -Bytes $bytes }
    }
}finally{
    $zip.Dispose()
    Remove-Item -LiteralPath $working -Recurse -Force -ErrorAction SilentlyContinue
}
$lines = foreach($name in $files.Keys){ "$($files[$name])  $name" }
$contentHash = & $hashOf ([Text.Encoding]::UTF8.GetBytes((($lines -join "`n") + "`n")))

$version = "$($manifest.ModuleVersion)$(if($manifest.PrivateData.PSData.Prerelease){ "-$($manifest.PrivateData.PSData.Prerelease)" })"
$record = $manifest.PrivateData.ModuleForge
$recorded = @($record.Dependencies | Where-Object { $_ })
$tools = @($record.BuildToolDependencies | Where-Object { $_ })
if($null -eq $record -or !$record.ContainsKey('Dependencies'))
{
    Write-Warning "$ModuleName's manifest has no record of what it was built with, so the SBOM lists only the module and its files. ModuleForge 1.6 and newer records it"
}

$toComponent = {
    param([object]$Entry, [string]$Scope, [string]$Role)
    $component = [ordered]@{
        type = 'library'
        'bom-ref' = "$($Entry.Name)@$($Entry.Version)"
        name = $Entry.Name
        version = "$($Entry.Version)"
        scope = $Scope
    }
    if($Entry.Author){ $component.authors = @([ordered]@{ name = $Entry.Author }) }
    $licenses = @(& $toLicense $Entry.LicenseUri)
    if($licenses){ $component.licenses = $licenses }
    #PSGallery only: see the description
    if($Entry.RepositoryUri -like 'https://www.powershellgallery.com/*')
    {
        $component.purl = "pkg:nuget/$([uri]::EscapeDataString($Entry.Name))@$([uri]::EscapeDataString("$($Entry.Version)"))?repository_url=$($Entry.RepositoryUri)"
    }
    $component.properties = @(
        & $property 'role' $Role
        if($Entry.Repository){ & $property 'repository' $Entry.Repository }
        if($Entry.RepositoryUri){ & $property 'repositoryUri' $Entry.RepositoryUri }
        foreach($hash in 'psd1SHA256', 'psm1SHA256', 'contentSHA256'){ if($Entry[$hash]){ & $property $hash $Entry[$hash] } }
        #Asked for by the project, or there because something it asked for needs it
        if($null -ne $Entry.Direct){ & $property 'direct' "$([bool]$Entry.Direct)".ToLower() }
        if($Entry.ContainsKey('Installed') -and !$Entry.Installed){ & $property 'recorded' 'by name and version asked for, as it wasn''t installed where the module was built' }
    )
    $component
}
#ModuleForge built the module, so it's a build tool too. The manifest records it apart, with no repository, as it can't tell
if($record.Version){ $tools += @{ Name = 'ModuleForge'; Version = $record.Version; Psd1SHA256 = $record.Psd1SHA256; Psm1SHA256 = $record.Psm1SHA256 } }

#The rest of the block, each value as a property named for where it is. The dependencies are components instead, and so is
#ModuleForge, whose version and hashes would read as the module's own here
$toBuildProperty = {
    param([Collections.IDictionary]$Block, [string]$Prefix)
    foreach($key in $Block.Keys | Where-Object { $Prefix -or $_ -notin 'Version', 'Psd1SHA256', 'Psm1SHA256', 'Dependencies', 'BuildToolDependencies' } | Sort-Object)
    {
        $value = $Block[$key]
        if($value -is [Collections.IDictionary]){ & $toBuildProperty $value "$Prefix$key." }
        elseif($null -ne $value -and "$value"){ & $property "build:$Prefix$key" ($value -join ', ') }
    }
}

$components = [Collections.Generic.List[object]]::new()
$graph = [Collections.Generic.List[object]]::new()
$refs = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$mainRef = "$ModuleName@$version"
$null = $refs.Add($mainRef)
foreach($set in @{ Entries = $recorded; Scope = 'required'; Role = 'dependency' }, @{ Entries = $tools; Scope = 'excluded'; Role = 'build tool' })
{
    foreach($entry in $set.Entries)
    {
        #A reference has to be the only one of its name. A module that's needed at runtime comes first, and stays
        if(!$refs.Add("$($entry.Name)@$($entry.Version)")){ continue }
        $components.Add((& $toComponent $entry $set.Scope $set.Role))
    }
}
#What the manifest asks for by name. The rest came with one of those
$asked = @(foreach($module in @($manifest.RequiredModules) + @($manifest.PrivateData.PSData.ExternalModuleDependencies) | Where-Object { $_ }){ if($module -is [Collections.IDictionary]){ "$($module.ModuleName)" }else{ "$module" } })
$graph.Add([ordered]@{ ref = $mainRef; dependsOn = @($recorded | Where-Object { $_.Name -in $asked } | ForEach-Object { "$($_.Name)@$($_.Version)" } | Select-Object -Unique) })
foreach($entry in $recorded + $tools)
{
    $ref = "$($entry.Name)@$($entry.Version)"
    if($graph.ref -ccontains $ref){ continue }
    #Only what's in the list can be pointed to
    $graph.Add([ordered]@{ ref = $ref; dependsOn = @($entry.DependsOn | Where-Object { $_ -and $refs.Contains("$_") } | Select-Object -Unique) })
}

$main = [ordered]@{
    type = 'library'
    'bom-ref' = $mainRef
    name = $ModuleName
    version = $version
}
if($manifest.Author){ $main.authors = @([ordered]@{ name = "$($manifest.Author)" }) }
if($manifest.Description){ $main.description = "$($manifest.Description)" }
$licenses = @(& $toLicense $manifest.PrivateData.PSData.LicenseUri)
if($licenses){ $main.licenses = $licenses }
$main.hashes = @([ordered]@{ alg = 'SHA-256'; content = (Get-FileHash -LiteralPath $package.FullName -Algorithm SHA256).Hash.ToLower() })
$main.properties = @(
    & $property 'package' $package.Name
    & $property 'psd1SHA256' $files["$ModuleName.psd1"]
    if($files.ContainsKey("$ModuleName.psm1")){ & $property 'psm1SHA256' $files["$ModuleName.psm1"] }
    & $property 'contentSHA256' $contentHash
    if($blockText){ & $property 'buildRecordSHA256' (& $hashOf ([Text.Encoding]::UTF8.GetBytes($blockText))) }
    if($record){ & $toBuildProperty $record }
)
$main.components = @(foreach($name in $files.Keys)
{
    $component = [ordered]@{ type = 'file'; 'bom-ref' = "$mainRef/$name"; name = $name }
    $assembly = $assemblies[$name]
    if($assembly){ $component.version = $assembly.Version }
    $component.hashes = @([ordered]@{ alg = 'SHA-256'; content = $files[$name] })
    if($assemblies.ContainsKey($name))
    {
        $component.properties = @(
            & $property 'origin' 'unknown'
            if($assembly){ & $property 'assembly' $assembly.Name }
            if($assembly.Signer){ & $property 'signedBy' "$($assembly.Signer), as the signature says. Not verified" }
        )
    }
    $component
})

$bom = [ordered]@{
    '$schema' = 'http://cyclonedx.org/schema/bom-1.6.schema.json'
    bomFormat = 'CycloneDX'
    specVersion = '1.6'
    serialNumber = "urn:uuid:$([guid]::NewGuid())"
    version = 1
    metadata = [ordered]@{
        timestamp = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
        lifecycles = @([ordered]@{ phase = 'build' })
        tools = [ordered]@{ components = @([ordered]@{ type = 'application'; name = 'ModuleForge New-MFReleaseSbom' }) }
        component = $main
    }
    components = $components.ToArray()
    dependencies = $graph.ToArray()
}
$fullPath = [IO.Path]::GetFullPath($Path, (Get-Location).ProviderPath)
$null = New-Item -ItemType Directory -Path (Split-Path -Path $fullPath -Parent) -Force
[IO.File]::WriteAllText($fullPath, ($bom | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
[PSCustomObject]@{
    Path = $fullPath
    SHA256 = (Get-FileHash -LiteralPath $fullPath -Algorithm SHA256).Hash.ToLower()
    Dependencies = @($components | Where-Object { $_.scope -eq 'required' }).Count
    BuildTools = @($components | Where-Object { $_.scope -eq 'excluded' }).Count
    BinFiles = $assemblies.Count
}
