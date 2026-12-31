<#
    .SYNOPSIS
        Makes a module's package ready to sign: marks it as signed, and makes each file read the same on every machine.

    .DESCRIPTION
        A release that's signed has this run on its package before signing, as both have to be in the files a signature
        covers. The version stays as it is.

        It adds a Signed tag to the package in three places, so a search of a feed shows which versions are signed:
          - the manifest's tags
          - the .nuspec, which a feed reads
          - the package's own properties, which hold the tags again
        The manifest is edited in place, so its comments and layout stay, then read back, and it stops if anything but
        the tags differs.

        It also adds a byte order mark to a file that will be signed, where it has characters outside ASCII, such as an
        emoji or an accent, and no mark. Without one, Windows guesses how to read the file when it signs it or checks its
        signature, and usually takes the machine's own code page. So a file signed on one machine can read as
        HashMismatch on another. The mark says the file is UTF-8, so every machine reads the same text.

        Every other file is copied as it is, byte for byte.

        The same package always gives the same files, so a job that never had the signing key can run this again on the
        package that was built, and compare.

        The manifest is read as data, so nothing in it runs. Needs only PowerShell: it does not import or depend on
        ModuleForge.

    .EXAMPLE
        ./scripts/signing/Initialize-MFPackageSigning.ps1 -PackagePath ./built/MyModule.1.7.0.nupkg -ModuleName MyModule -Destination ./ready

        Writes ./ready/MyModule.1.7.0.nupkg, ready to sign.

    .OUTPUTS
        [PSCustomObject] - the new package's PackagePath and SHA256, Changed, each file that differs, and MarkAdded, those
        that were given a byte order mark

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #The package that was built, a .nupkg. It's left as it is
    [Parameter(Mandatory)]
    [string]$PackagePath,
    #The module's name, as moduleForgeConfig.xml has it
    [Parameter(Mandatory)]
    [string]$ModuleName,
    #The folder to write the copy in, under the same name. It's made if it's missing
    [Parameter(Mandatory)]
    [string]$Destination
)

$source = Get-Item -LiteralPath $PackagePath -ErrorAction Stop

$utf8 = [Text.UTF8Encoding]::new($false, $true)
$readBytes = {
    param([IO.Compression.ZipArchiveEntry]$Entry)
    $stream = $Entry.Open()
    $memory = [IO.MemoryStream]::new()
    try{ $stream.CopyTo($memory); , $memory.ToArray() }finally{ $memory.Dispose(); $stream.Dispose() }
}
#Text without its byte order mark, and whether it had one, so it's written back the same way
$readText = {
    param([IO.Compression.ZipArchiveEntry]$Entry)
    $bytes = & $readBytes $Entry
    $mark = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    [PSCustomObject]@{ Text = $utf8.GetString($bytes, $(if($mark){ 3 }else{ 0 }), $bytes.Length - $(if($mark){ 3 }else{ 0 })); Mark = $mark }
}
#A hashtable in a manifest as PowerShell parses it, and the value of one of its keys
$valueOf = {
    param($Table, [string]$Key)
    foreach($pair in $Table.KeyValuePairs){ if("$($pair.Item1.Value)" -eq $Key){ return $pair.Item2.PipelineElements[0].Expression } }
}

$editManifest = {
    param([string]$Text)
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($Text, [ref]$null, [ref]$errors)
    $top = $ast.Find({ param($node) $node -is [Management.Automation.Language.HashtableAst] }, $false)
    if($errors -or !$top){ throw "$ModuleName.psd1 isn't a manifest this script can read" }
    $privateData = & $valueOf $top 'PrivateData'
    $psData = if($privateData){ & $valueOf $privateData 'PSData' }
    if($psData -isnot [Management.Automation.Language.HashtableAst]){ throw "$ModuleName.psd1 has no PrivateData.PSData, where its tags go" }

    $tagsNode = & $valueOf $psData 'Tags'
    #A new first entry, on a line of its own, just inside the table's @{
    if(!$tagsNode){ return $Text.Insert($psData.Extent.StartOffset + 2, "`n        Tags = @('Signed')") }
    $tags = @($tagsNode.FindAll({ param($node) $node -is [Management.Automation.Language.StringConstantExpressionAst] }, $true) | ForEach-Object { $_.Value })
    if('Signed' -in $tags){ return $Text }
    $with = "@($(($tags + 'Signed' | ForEach-Object { "'$($_.Replace("'", "''"))'" }) -join ', '))"
    $Text.Remove($tagsNode.Extent.StartOffset, $tagsNode.Extent.EndOffset - $tagsNode.Extent.StartOffset).Insert($tagsNode.Extent.StartOffset, $with)
}

#A manifest as data, without its tags, to show nothing else changed
$withoutTags = {
    param([string]$Text, [string]$Path)
    [IO.File]::WriteAllText($Path, $Text, $utf8)
    $data = Import-PowerShellDataFile -LiteralPath $Path -ErrorAction Stop
    $data.PrivateData.PSData.Remove('Tags')
    #Sorted, as a hashtable's order isn't kept
    $sorted = {
        param($Value)
        if($Value -is [Collections.IDictionary]){ $ordered = [ordered]@{}; foreach($key in $Value.Keys | Sort-Object){ $ordered["$key"] = & $sorted $Value[$key] }; $ordered }
        elseif($Value -is [array]){ , @($Value | ForEach-Object { & $sorted $_ }) }
        else{ $Value }
    }
    & $sorted $data | ConvertTo-Json -Depth 20 -Compress
}

#The tag, in an element of an XML file that lists them. What an element holds is escaped, so a < is always the file's own
$addKeyword = {
    param([string]$Text, [string]$Element, [string]$Before)
    $found = [regex]::Match($Text, "<$Element>(?<value>[^<]*)</$Element>")
    if($found.Success -and 'Signed' -cin ($found.Groups['value'].Value -split '\s+')){ return $Text }
    if($found.Success){ return $Text.Remove($found.Index, $found.Length).Insert($found.Index, "<$Element>$("$($found.Groups['value'].Value) Signed".Trim())</$Element>") }
    $at = $Text.LastIndexOf($Before)
    if($at -lt 0){ throw "There's nowhere for <$Element> in the package's own files" }
    $Text.Insert($at, "  <$Element>Signed</$Element>`n  ")
}

$null = New-Item -ItemType Directory -Path $Destination -Force
$target = Join-Path -Path (Resolve-Path -LiteralPath $Destination).ProviderPath -ChildPath $source.Name
if($target -eq $source.FullName){ throw 'The copy would replace the package it''s made from. Give another -Destination' }
$working = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfPrepare-$([guid]::NewGuid().ToString('n'))"
$null = New-Item -ItemType Directory -Path $working
try{
    $draft = Join-Path -Path $working -ChildPath 'copy.nupkg'
    Copy-Item -LiteralPath $source.FullName -Destination $draft
    $zip = [IO.Compression.ZipFile]::Open($draft, [IO.Compression.ZipArchiveMode]::Update)
    try{
        $manifestEntry = $zip.GetEntry("$ModuleName.psd1")
        $nuspecEntry = $zip.GetEntry("$ModuleName.nuspec")
        if(!$manifestEntry -or !$nuspecEntry){ throw "$($source.Name) doesn't have $ModuleName.psd1 and $ModuleName.nuspec" }
        $propertyEntry = @($zip.Entries | Where-Object { $_.FullName -match '^package/services/metadata/core-properties/[^/]+\.psmdcp$' })

        $manifest = & $readText $manifestEntry
        $manifestPath = Join-Path -Path $working -ChildPath 'manifest.psd1'
        $newManifest = & $editManifest $manifest.Text
        if((& $withoutTags $manifest.Text $manifestPath) -cne (& $withoutTags $newManifest $manifestPath)){ throw "Adding a tag to $ModuleName.psd1 changed something else in it, so nothing was written" }

        $changes = [ordered]@{ $manifestEntry.FullName = [PSCustomObject]@{ Text = $newManifest; Mark = $manifest.Mark } }
        $nuspec = & $readText $nuspecEntry
        $changes[$nuspecEntry.FullName] = [PSCustomObject]@{ Text = & $addKeyword $nuspec.Text 'tags' '</metadata>'; Mark = $nuspec.Mark }
        foreach($entry in $propertyEntry)
        {
            $property = & $readText $entry
            $changes[$entry.FullName] = [PSCustomObject]@{ Text = & $addKeyword $property.Text 'keywords' '</coreProperties>'; Mark = $property.Mark }
        }

        #A signature covers the file's text, not its bytes, and without a mark Windows can read that in the machine's code page
        $markAdded = foreach($name in & (Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFSigningFile.ps1') -PackagePath $source.FullName -ModuleName $ModuleName)
        {
            $bytes = & $readBytes $zip.GetEntry($name)
            #One character for each byte, so this finds any outside ASCII, then UTF-8's mark or UTF-16's
            $raw = [Text.Encoding]::Latin1.GetString($bytes)
            if($raw -cnotmatch '[^\x00-\x7F]' -or $raw -cmatch '\A(\xEF\xBB\xBF|\xFF\xFE|\xFE\xFF)'){ continue }
            if(!$changes.Contains($name))
            {
                try{ $text = $utf8.GetString($bytes) }catch{ throw "$name has characters outside ASCII but isn't UTF-8, so its signature would depend on the machine that checks it. Save it as UTF-8, then build a new release" }
                $changes[$name] = [PSCustomObject]@{ Text = $text; Mark = $false }
            }
            $changes[$name].Mark = $true
            $name
        }

        foreach($name in $changes.Keys)
        {
            $old = $zip.GetEntry($name)
            $written = $old.LastWriteTime
            $old.Delete()
            $new = $zip.CreateEntry($name, [IO.Compression.CompressionLevel]::Optimal)
            $new.LastWriteTime = $written
            $stream = $new.Open()
            try{
                $bytes = [Text.UTF8Encoding]::new($changes[$name].Mark).GetPreamble() + $utf8.GetBytes($changes[$name].Text)
                $stream.Write($bytes, 0, $bytes.Length)
            }finally{
                $stream.Dispose()
            }
            Write-Verbose "Changed $name"
        }
    }finally{
        $zip.Dispose()
    }
    Move-Item -LiteralPath $draft -Destination $target -Force -ErrorAction Stop
}finally{
    Remove-Item -LiteralPath $working -Recurse -Force -ErrorAction SilentlyContinue
}

[PSCustomObject]@{
    PackagePath = $target
    SHA256 = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLower()
    Changed = @($changes.Keys)
    MarkAdded = @($markAdded)
}
