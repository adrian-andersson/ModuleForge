<#
    .SYNOPSIS
        Lists the files in a module's package that signing covers: the manifest, and the scripts the manifest names.

    .DESCRIPTION
        Invoke-MFPackageSigning.ps1 signs these files and Test-MFPackageSignature.ps1 checks them, so both ask this
        rather than each working it out.

        The list is the manifest, and what it names in RootModule, ScriptsToProcess, TypesToProcess, FormatsToProcess
        and NestedModules, where that is a file PowerShell checks the signature of: .ps1, .psm1, .psd1 or .ps1xml.
        Those are the files an import loads, so under the AllSigned execution policy each needs a signature. An
        assembly is left out, as signing one is its own build's job.

        Nothing else in the package is listed. Files under resource/ aren't tested, linted or scanned as the module's
        code is, so a signature would vouch for something nothing checked. A manifest that names a file there, or
        under bin/, or outside the package, is an error, as is one that names a file the package doesn't have.

        The manifest is read as data, so nothing in it runs. Needs only PowerShell: it does not import or depend on
        ModuleForge.

    .EXAMPLE
        ./scripts/signing/Get-MFSigningFile.ps1 -PackagePath ./MyModule.1.2.0.nupkg -ModuleName MyModule

        MyModule.psd1, MyModule.psm1 and MyModule.Validators.ps1, for a module with validators.

    .OUTPUTS
        [string] - each file's name in the package, with / between folders, the manifest first

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([string])]
PARAM(
    #The package to read, a .nupkg
    [Parameter(Mandatory)]
    [string]$PackagePath,
    #The module's name, as moduleForgeConfig.xml has it
    [Parameter(Mandatory)]
    [string]$ModuleName
)

$package = Get-Item -LiteralPath $PackagePath -ErrorAction Stop
$manifestName = "$ModuleName.psd1"
$zip = [IO.Compression.ZipFile]::OpenRead($package.FullName)
try{
    $entryNames = @($zip.Entries | ForEach-Object { $_.FullName })
    $manifestEntry = $zip.GetEntry($manifestName)
    if(!$manifestEntry){ throw "$($package.Name) has no $manifestName" }
    #Import-PowerShellDataFile reads from disk only
    $folder = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfSigningFile-$([guid]::NewGuid().ToString('n'))"
    $null = New-Item -ItemType Directory -Path $folder
    try{
        $manifestPath = Join-Path -Path $folder -ChildPath 'manifest.psd1'
        [IO.Compression.ZipFileExtensions]::ExtractToFile($manifestEntry, $manifestPath)
        $manifest = Import-PowerShellDataFile -LiteralPath $manifestPath -ErrorAction Stop
    }finally{
        Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
    }
}finally{
    $zip.Dispose()
}

$named = foreach($key in 'RootModule', 'ScriptsToProcess', 'TypesToProcess', 'FormatsToProcess', 'NestedModules')
{
    foreach($value in @($manifest[$key]) | Where-Object { $_ })
    {
        #A nested module can be a table naming an installed module, which isn't in the package
        if($value -is [string]){ [PSCustomObject]@{ Key = $key; Name = $value } }
    }
}

$files = [Collections.Generic.List[string]]::new()
$files.Add($manifestName)
foreach($item in $named)
{
    if($item.Name -notmatch '\.(ps1|psm1|psd1|ps1xml)$')
    {
        Write-Verbose "$($item.Key) names $($item.Name), which isn't a script file, so it isn't signed"
        continue
    }
    $name = $item.Name.Replace('\', '/') -replace '^(\./)+', ''
    if($name -match '^/|^[A-Za-z]:|(^|/)\.\.(/|$)'){ throw "The manifest's $($item.Key) names $($item.Name), which is outside the package, so it can't be signed" }
    if($name -match '^(resource|bin)/'){ throw "The manifest's $($item.Key) names $($item.Name). Nothing under resource/ or bin/ is signed, as those files aren't tested, linted or scanned" }
    #The name as the package has it, as Windows doesn't mind its case and a zip does
    $entry = $entryNames | Where-Object { $_ -ieq $name } | Select-Object -First 1
    if(!$entry){ throw "The manifest's $($item.Key) names $($item.Name), but $($package.Name) doesn't have it" }
    if(!$files.Contains($entry)){ $files.Add($entry) }
}
$files
