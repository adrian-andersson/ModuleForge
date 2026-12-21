function Format-MFManifestList
{
    <#
        .SYNOPSIS
            Write a list as text for a module manifest: a list of blocks, or a list of strings on one line.

        .DESCRIPTION
            Format-MFManifestBlock uses this for a value that is a list. When every item is a dictionary, each is
            written as a block of its own inside @( ), as Format-MFManifestBlock writes one, without a key. Otherwise
            the items are written on one line as single-quoted strings, escaped as PowerShell escapes them, so the
            manifest stays data whatever an item holds.

            An empty list is written as @(), not left out, so a reader can tell a list with nothing in it from a list
            that was never written. A list that mixes dictionaries and plain values, or holds a list, is refused.

        .OUTPUTS
            [string] - The manifest text, one line per entry, indented by -Indent

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The manifest key the list is written under
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z][A-Za-z0-9]*$')]
        [string]$Name,
        #The items, in order
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Item,
        #The indent of the key, to match the lines around it
        [Parameter()]
        [string]$Indent = ''
    )
    process{
        $blocks = @($Item | Where-Object { $_ -is [System.Collections.IDictionary] })
        $lists = @($Item | Where-Object { $_ -isnot [System.Collections.IDictionary] -and $_ -is [System.Collections.IEnumerable] -and $_ -isnot [string] })
        if($lists.Count -or ($blocks.Count -and $blocks.Count -ne $Item.Count))
        {
            throw "The list in '$Name' mixes blocks and plain values, or holds a list, which a manifest block can't be written from"
        }
        if($blocks.Count -eq 0)
        {
            $quoted = foreach($value in $Item){ "'$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent("$value"))'" }
            return "$Indent$Name = @($($quoted -join ', '))"
        }
        write-verbose "Writing $Name as a list of $($blocks.Count) blocks"
        $inner = "$Indent    "
        $lines = [System.Collections.Generic.List[string]]::new()
        $lines.Add("$Indent$Name = @(")
        foreach($block in $blocks)
        {
            if($block.Count -eq 0)
            {
                $lines.Add("$inner@{}")
                continue
            }
            #Written as a block is, then without the key a block starts with
            $blockLines = @((Format-MFManifestBlock -Name 'Item' -Data $block -Indent $inner) -split "`n")
            $blockLines[0] = "$inner@{"
            $lines.AddRange([string[]]$blockLines)
        }
        $lines.Add("$Indent)")
        $lines -join "`n"
    }
}
