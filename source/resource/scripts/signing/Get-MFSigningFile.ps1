<#
    .SYNOPSIS
        Lists the files in a module's package that signing covers: the manifest, and the scripts an import loads.

    .DESCRIPTION
        Invoke-MFPackageSigning.ps1 signs these files and Test-MFPackageSignature.ps1 checks them, so both ask this
        rather than each working it out.

        The list is the manifest, and what it names in RootModule, ScriptsToProcess, TypesToProcess, FormatsToProcess
        and NestedModules, where that is a file PowerShell checks the signature of: .ps1, .psm1, .psd1 or .ps1xml. After
        the root module come the files beside it that it loads, as ModuleForge builds a module with validators: a line
        of its own for each, such as . "$PSScriptRoot/MyModule.Types.ps1". Those are the files an import loads, so under
        the AllSigned execution policy each needs a signature. An assembly is left out, as signing one is its own
        build's job.

        Nothing else in the package is listed. Files under resource/ aren't tested, linted or scanned as the module's
        code is, so a signature would vouch for something nothing checked. A manifest that names a file there, or
        under bin/, or outside the package, is an error, as is naming or loading a file the package doesn't have.

        The manifest and the root module are read, and nothing in them runs. Needs only PowerShell: it does not import
        or depend on ModuleForge.

    .EXAMPLE
        ./scripts/signing/Get-MFSigningFile.ps1 -PackagePath ./MyModule.1.2.0.nupkg -ModuleName MyModule

        MyModule.psd1, MyModule.psm1, MyModule.Types.ps1 and MyModule.Main.ps1, for a module with validators.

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
    #What the root module loads from its own folder. Parsed, as text that looks like such a line can be inside a string
    $loaded = @()
    $rootEntry = if("$($manifest.RootModule)" -like '*.psm1'){ $zip.Entries | Where-Object { $_.FullName -ieq ("$($manifest.RootModule)".Replace('\', '/') -replace '^(\./)+', '') } | Select-Object -First 1 }
    if($rootEntry)
    {
        $reader = [IO.StreamReader]::new($rootEntry.Open())
        try{ $rootText = $reader.ReadToEnd() }finally{ $reader.Dispose() }
        $ast = [Management.Automation.Language.Parser]::ParseInput($rootText, [ref]$null, [ref]$null)
        $loaded = @(foreach($statement in $ast.EndBlock.Statements)
        {
            $command = if($statement -is [Management.Automation.Language.PipelineAst] -and $statement.PipelineElements.Count -eq 1){ $statement.PipelineElements[0] }
            if($command -isnot [Management.Automation.Language.CommandAst] -or $command.InvocationOperator -ne 'Dot' -or $command.CommandElements.Count -ne 1){ continue }
            if($command.CommandElements[0].Extent.Text -match '^"\$PSScriptRoot[\\/](?<name>[A-Za-z0-9_.-]+\.ps1)"$'){ $Matches.name }
        })
    }
}finally{
    $zip.Dispose()
}

$named = foreach($key in 'RootModule', 'ScriptsToProcess', 'TypesToProcess', 'FormatsToProcess', 'NestedModules')
{
    foreach($value in @($manifest[$key]) | Where-Object { $_ })
    {
        #A nested module can be a table naming an installed module, which isn't in the package
        if($value -is [string]){ [PSCustomObject]@{ Key = "The manifest's $key"; Verb = 'names'; Name = $value } }
    }
    if($key -eq 'RootModule'){ foreach($value in $loaded){ [PSCustomObject]@{ Key = $manifest.RootModule; Verb = 'loads'; Name = $value } } }
}

$files = [Collections.Generic.List[string]]::new()
$files.Add($manifestName)
foreach($item in $named)
{
    if($item.Name -notmatch '\.(ps1|psm1|psd1|ps1xml)$')
    {
        Write-Verbose "$($item.Key) $($item.Verb) $($item.Name), which isn't a script file, so it isn't signed"
        continue
    }
    $name = $item.Name.Replace('\', '/') -replace '^(\./)+', ''
    if($name -match '^/|^[A-Za-z]:|(^|/)\.\.(/|$)'){ throw "$($item.Key) $($item.Verb) $($item.Name), which is outside the package, so it can't be signed" }
    if($name -match '^(resource|bin)/'){ throw "$($item.Key) $($item.Verb) $($item.Name). Nothing under resource/ or bin/ is signed, as those files aren't tested, linted or scanned" }
    #The name as the package has it, as Windows doesn't mind its case and a zip does
    $entry = $entryNames | Where-Object { $_ -ieq $name } | Select-Object -First 1
    if(!$entry){ throw "$($item.Key) $($item.Verb) $($item.Name), but $($package.Name) doesn't have it" }
    if(!$files.Contains($entry)){ $files.Add($entry) }
}
$files
