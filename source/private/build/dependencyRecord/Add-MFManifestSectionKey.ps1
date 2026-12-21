function Add-MFManifestSectionKey
{
    <#
        .SYNOPSIS
            Adds keys to a section of a manifest's PrivateData, as text, and checks the manifest then holds what it held, plus those keys

        .DESCRIPTION
            Takes a manifest's text, and gives it back with the keys in -Data written at the end of
            PrivateData.<Section>, at the indent the section's own keys have, keeping the manifest's line endings.
            Nothing else in the text is touched.

            The manifest is read as data, before and after, so nothing in it runs, and a manifest holding anything but
            data is refused. Before the new text is returned, it's read back: the keys must hold what was meant, and
            everything else exactly what it held. Otherwise it throws.

            Gives nothing when PrivateData has no such section, written out as @{ }. Throws when the section already
            has one of the keys.

        .EXAMPLE
            $newText = Add-MFManifestSectionKey -ManifestText $text -Section ModuleForge -Data $record -Source 'MyModule.1.2.0.nupkg'

            #### DESCRIPTION
            The manifest's text with the record's keys added to PrivateData.ModuleForge

        .OUTPUTS
            [string] - The manifest's new text. Nothing, when it has no such section

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The manifest, as text
        [Parameter(Mandatory)]
        [string]$ManifestText,
        #The key in PrivateData holding the section to add to
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z][A-Za-z0-9]*$')]
        [string]$Section,
        #The keys to add and their values, in order, as Format-MFManifestBlock writes them
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Data,
        #What the manifest is from, for the errors, such as the package's name
        [Parameter()]
        [string]$Source = 'the manifest'
    )
    process{
        $readManifest = {
            param([string]$Text)
            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseInput($Text, [ref]$null, [ref]$errors)
            if($errors)
            {
                throw "The manifest in $Source can't be read: $($errors[0].Message)"
            }
            $table = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.HashtableAst] }, $false)
            if(!$table)
            {
                throw "The manifest in $Source isn't a hashtable"
            }
            $table
        }
        #The hashtable a key holds, and the key, where it holds one written out as @{ }
        $findBlock = {
            param($Table, [string]$Key)
            foreach($pair in $Table.KeyValuePairs)
            {
                if($pair.Item1 -isnot [System.Management.Automation.Language.StringConstantExpressionAst] -or $pair.Item1.Value -ne $Key){ continue }
                $value = $pair.Item2
                if($value -is [System.Management.Automation.Language.PipelineAst] -and $value.PipelineElements.Count -eq 1 -and $value.PipelineElements[0] -is [System.Management.Automation.Language.CommandExpressionAst])
                {
                    $value = $value.PipelineElements[0].Expression
                }
                if($value -is [System.Management.Automation.Language.HashtableAst])
                {
                    [PSCustomObject]@{ Key = $pair.Item1; Table = $value }
                }
                return
            }
        }

        write-verbose "Reading the manifest in $Source as data"
        $root = & $readManifest $ManifestText
        $before = $root.SafeGetValue()
        $privateData = & $findBlock $root 'PrivateData'
        $found = if($privateData){ & $findBlock $privateData.Table $Section }
        if(!$found)
        {
            write-verbose "No PrivateData.$Section section, so nothing is added"
            return
        }
        $existing = @($found.Table.KeyValuePairs.ForEach{ "$($_.Item1.Extent.Text)".Trim("'", '"') } | Where-Object { $_ -in $Data.Keys })
        if($existing)
        {
            throw "The manifest in $Source already has $($existing -join ', ') in PrivateData.$Section"
        }

        #The new lines go before the brace that closes the section, at the indent its key has, one level in
        $keyStart = $found.Key.Extent.StartOffset
        $lineStart = if($keyStart -gt 0){ $ManifestText.LastIndexOf("`n", $keyStart - 1) + 1 }else{ 0 }
        $indent = $ManifestText.Substring($lineStart, $keyStart - $lineStart)
        if($indent -notmatch '^[ \t]*$'){ $indent = '        ' }
        $newline = if($ManifestText.Contains("`r`n")){ "`r`n" }else{ "`n" }
        $blockLines = @((Format-MFManifestBlock -Name $Section -Data $Data -Indent $indent) -split "`n")
        if($blockLines.Count -le 2)
        {
            throw "There is nothing to add to PrivateData.$Section in $Source"
        }
        $inner = $blockLines[1..($blockLines.Count - 2)] -join $newline
        $close = $found.Table.Extent.EndOffset - 1
        $braceLine = $close
        while($braceLine -gt 0 -and $ManifestText[$braceLine - 1] -in [char]' ', [char]"`t"){ $braceLine-- }
        write-verbose "Adding $($Data.Keys -join ', ') to PrivateData.$Section"
        $newText = if($braceLine -gt 0 -and $ManifestText[$braceLine - 1] -eq [char]"`n")
        {
            $ManifestText.Insert($braceLine, "$inner$newline")
        }else{
            $ManifestText.Insert($close, "$newline$inner$newline$indent")
        }

        #Read it back as data before it goes anywhere: the keys must be what was meant, and the rest what it was
        $after = (& $readManifest $newText).SafeGetValue()
        $afterSection = $after.PrivateData[$Section]
        $written = [ordered]@{}
        $meant = [ordered]@{}
        foreach($key in $Data.Keys)
        {
            if($afterSection.ContainsKey($key)){ $written[$key] = $afterSection[$key] }
            $afterSection.Remove($key)
            #What Format-MFManifestBlock leaves out: a value with no text, and a group with nothing in it
            $empty = $null -eq $Data[$key] -or ($Data[$key] -is [string] -and !$Data[$key]) -or ($Data[$key] -is [System.Collections.IDictionary] -and $Data[$key].Count -eq 0)
            if(!$empty){ $meant[$key] = $Data[$key] }
        }
        if((ConvertTo-MFComparableText -InputObject $written) -cne (ConvertTo-MFComparableText -InputObject $meant))
        {
            throw "What was added to PrivateData.$Section doesn't read back from the manifest in $Source as it was written"
        }
        if((ConvertTo-MFComparableText -InputObject $after) -cne (ConvertTo-MFComparableText -InputObject $before))
        {
            throw "Adding to PrivateData.$Section would change something else in the manifest in $Source"
        }
        $newText
    }
}
