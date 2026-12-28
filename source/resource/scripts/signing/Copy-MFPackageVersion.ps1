<#
    .SYNOPSIS
        Copies a module's package at another version, changing the version and nothing else that matters.

    .DESCRIPTION
        Simple Signing runs this before signing. A feed holds one package for each version, so a signed copy of a release
        that's already in the feed needs a version of its own.

        It changes the package in three places:
          - the manifest: its version and prerelease, a Signed tag, and SignedFrom, the release this is a copy of, beside
            what ModuleForge recorded when it was built
          - the .nuspec, which a feed reads: its version, and the same tag, so a search shows which versions are signed
          - the package's own properties, which hold the version and tags again
        The manifest is edited in place, so its comments and layout stay, then read back, and it stops if anything but
        those values differs.

        It also adds a byte order mark to a file that will be signed, where it has characters outside ASCII, such as an
        emoji or an accent, and no mark. Without one, Windows guesses how to read the file when it signs it or checks its
        signature, and usually takes the machine's own code page. So a file signed on one machine can read as
        HashMismatch on another. The mark says the file is UTF-8, so every machine reads the same text.

        Every other file is copied as it is, byte for byte.

        The same package and version always give the same files, so a job that never had the signing key can run this
        again on the package that was released, and compare.

        The manifest is read as data, so nothing in it runs. Needs only PowerShell: it does not import or depend on
        ModuleForge.

    .EXAMPLE
        ./scripts/signing/Copy-MFPackageVersion.ps1 -PackagePath ./MyModule.1.7.0.nupkg -ModuleName MyModule -Version 1.7.1 -SignedFrom v1.7.0 -Destination ./renumbered

        Writes ./renumbered/MyModule.1.7.1.nupkg, ready to sign.

    .OUTPUTS
        [PSCustomObject] - the new package's PackagePath, SHA256 and Version, Changed, each file that differs, and
        MarkAdded, those that were given a byte order mark

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #The package to copy, a .nupkg. It's left as it is
    [Parameter(Mandatory)]
    [string]$PackagePath,
    #The module's name, as moduleForgeConfig.xml has it
    [Parameter(Mandatory)]
    [string]$ModuleName,
    #The copy's version, such as 1.7.1, or 1.7.0-prev004 for a copy of a prerelease
    [Parameter(Mandatory)]
    [string]$Version,
    #The tag of the release this is a copy of, such as v1.7.0
    [Parameter(Mandatory)]
    [ValidatePattern('^v[0-9A-Za-z.-]+$')]
    [string]$SignedFrom,
    #The folder to write the copy in. It's made if it's missing
    [Parameter(Mandatory)]
    [string]$Destination
)

$source = Get-Item -LiteralPath $PackagePath -ErrorAction Stop
$semver = $Version -as [semver]
if(!$semver -or "$semver" -cne $Version -or $semver.BuildLabel){ throw "Version '$Version' isn't a semantic version a package can have" }
$newNumber = "$($semver.Major).$($semver.Minor).$($semver.Patch)"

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
    param([string]$Text, [string]$From)
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($Text, [ref]$null, [ref]$errors)
    $top = $ast.Find({ param($node) $node -is [Management.Automation.Language.HashtableAst] }, $false)
    if($errors -or !$top){ throw "$ModuleName.psd1 isn't a manifest this script can read" }
    #Each change is where it starts, how much it replaces, and what goes there. Made from the end, so none moves another
    $edits = [Collections.Generic.List[object]]::new()
    $replace = { param($Node, [string]$With) $edits.Add([PSCustomObject]@{ At = $Node.Extent.StartOffset; Length = $Node.Extent.EndOffset - $Node.Extent.StartOffset; With = $With }) }
    #A new first entry in a hashtable, on a line of its own, just inside its @{
    $insert = { param($Table, [string]$Line) $edits.Add([PSCustomObject]@{ At = $Table.Extent.StartOffset + 2; Length = 0; With = "`n        $Line" }) }

    $versionNode = & $valueOf $top 'ModuleVersion'
    if(!$versionNode){ throw "$ModuleName.psd1 has no ModuleVersion" }
    & $replace $versionNode "'$newNumber'"

    $privateData = & $valueOf $top 'PrivateData'
    $psData = if($privateData){ & $valueOf $privateData 'PSData' }
    if($psData -isnot [Management.Automation.Language.HashtableAst]){ throw "$ModuleName.psd1 has no PrivateData.PSData, where its tags and prerelease go" }
    $labelNode = & $valueOf $psData 'Prerelease'
    if([bool]$labelNode -ne [bool]$semver.PreReleaseLabel){ throw "$ModuleName.psd1 $(if($labelNode){ 'is' }else{ 'isn''t' }) a prerelease, and $Version $(if($labelNode){ 'isn''t' }else{ 'is' }), so it can't be a copy of it" }
    if($labelNode){ & $replace $labelNode "'$($semver.PreReleaseLabel)'" }

    $tagsNode = & $valueOf $psData 'Tags'
    if($tagsNode)
    {
        $tags = @($tagsNode.FindAll({ param($node) $node -is [Management.Automation.Language.StringConstantExpressionAst] }, $true) | ForEach-Object { $_.Value })
        & $replace $tagsNode "@($(($tags + 'Signed' | ForEach-Object { "'$($_.Replace("'", "''"))'" }) -join ', '))"
    }else{
        & $insert $psData "Tags = @('Signed')"
    }
    #Beside what the build recorded, where there's a record
    $record = & $valueOf $privateData 'ModuleForge'
    if($record -is [Management.Automation.Language.HashtableAst]){ & $insert $record "SignedFrom = '$From'" }

    foreach($edit in $edits | Sort-Object -Property At -Descending){ $Text = $Text.Remove($edit.At, $edit.Length).Insert($edit.At, $edit.With) }
    $Text
}

#A manifest as data, with what this script may change taken out, to show nothing else did
$withoutChanges = {
    param([string]$Text, [string]$Path)
    [IO.File]::WriteAllText($Path, $Text, $utf8)
    $data = Import-PowerShellDataFile -LiteralPath $Path -ErrorAction Stop
    $data.Remove('ModuleVersion')
    foreach($key in 'Prerelease', 'Tags'){ $data.PrivateData.PSData.Remove($key) }
    if($data.PrivateData.ModuleForge -is [Collections.IDictionary]){ $data.PrivateData.ModuleForge.Remove('SignedFrom') }
    #Sorted, as a hashtable's order isn't kept
    $sorted = {
        param($Value)
        if($Value -is [Collections.IDictionary]){ $ordered = [ordered]@{}; foreach($key in $Value.Keys | Sort-Object){ $ordered["$key"] = & $sorted $Value[$key] }; $ordered }
        elseif($Value -is [array]){ , @($Value | ForEach-Object { & $sorted $_ }) }
        else{ $Value }
    }
    & $sorted $data | ConvertTo-Json -Depth 20 -Compress
}

#One element of an XML file, which has to be there once. What it holds is escaped, so a < is always the file's own
$setElement = {
    param([string]$Text, [string]$FileName, [string]$Element, [string]$From, [string]$To)
    $pattern = "<$Element>$([regex]::Escape($From))</$Element>"
    if([regex]::Matches($Text, "<$Element>").Count -ne 1 -or $Text -cnotmatch $pattern){ throw "$FileName doesn't have <$Element>$From</$Element> once, so its version can't be changed safely" }
    $Text.Replace("<$Element>$From</$Element>", "<$Element>$To</$Element>")
}
$addKeyword = {
    param([string]$Text, [string]$Element, [string]$Before)
    $found = [regex]::Match($Text, "<$Element>(?<value>[^<]*)</$Element>")
    if($found.Success){ return $Text.Remove($found.Index, $found.Length).Insert($found.Index, "<$Element>$("$($found.Groups['value'].Value) Signed".Trim())</$Element>") }
    $at = $Text.LastIndexOf($Before)
    if($at -lt 0){ throw "There's nowhere for <$Element> in the package's own files" }
    $Text.Insert($at, "  <$Element>Signed</$Element>`n  ")
}

$null = New-Item -ItemType Directory -Path $Destination -Force
$target = Join-Path -Path (Resolve-Path -LiteralPath $Destination).ProviderPath -ChildPath "$ModuleName.$Version.nupkg"
if($target -eq $source.FullName){ throw 'The copy would replace the package it''s made from. Give another -Destination' }
$working = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfVersion-$([guid]::NewGuid().ToString('n'))"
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
        [IO.File]::WriteAllText($manifestPath, $manifest.Text, $utf8)
        $before = Import-PowerShellDataFile -LiteralPath $manifestPath -ErrorAction Stop
        $label = $before.PrivateData.PSData.Prerelease
        $oldVersion = "$($before.ModuleVersion)$(if($label){ "-$label" })"
        $newManifest = & $editManifest $manifest.Text $SignedFrom
        if((& $withoutChanges $manifest.Text $manifestPath) -cne (& $withoutChanges $newManifest $manifestPath)){ throw "Changing the version of $ModuleName.psd1 changed something else in it, so nothing was written" }

        $changes = [ordered]@{ $manifestEntry.FullName = [PSCustomObject]@{ Text = $newManifest; Mark = $manifest.Mark } }
        $nuspec = & $readText $nuspecEntry
        $text = & $setElement $nuspec.Text $nuspecEntry.FullName 'version' $oldVersion $Version
        $changes[$nuspecEntry.FullName] = [PSCustomObject]@{ Text = & $addKeyword $text 'tags' '</metadata>'; Mark = $nuspec.Mark }
        foreach($entry in $propertyEntry)
        {
            $property = & $readText $entry
            $text = & $setElement $property.Text $entry.FullName 'version' $oldVersion $Version
            $changes[$entry.FullName] = [PSCustomObject]@{ Text = & $addKeyword $text 'keywords' '</coreProperties>'; Mark = $property.Mark }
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
    Version = $Version
    Changed = @($changes.Keys)
    MarkAdded = @($markAdded)
}
