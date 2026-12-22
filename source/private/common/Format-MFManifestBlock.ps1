function Format-MFManifestBlock
{

    <#
        .SYNOPSIS
            Write a nested, ordered hashtable as text for a module manifest.

        .DESCRIPTION
            New-ModuleManifest writes a nested hashtable in custom PrivateData as the text 'System.Collections.Hashtable',
            losing its values, and writes the keys of a hashtable in no particular order. Build-MFProject uses this to
            write its build provenance as a readable section instead: a manifest key holding a hashtable, with nested
            hashtables for groups, in the order given.

            Values are written as single-quoted strings, escaped as PowerShell escapes them, so the manifest stays data
            whatever a value holds: the plain apostrophe and the typographic quotes PowerShell also reads as one are
            doubled. Empty values are left out.

            A true or false value is written as $true or $false. A list is written by Format-MFManifestList, as blocks
            when every item is a dictionary, or as strings on one line. An empty list is written as @(), not left out.

        .OUTPUTS
            [string] - The manifest text, one line per entry, indented by -Indent

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The manifest key the block is written under
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z][A-Za-z0-9]*$')]
        [string]$Name,
        #The values to write, in order. A value that is itself a dictionary becomes a nested block, and a list of them a list of blocks
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Data,
        #The indent of the key, to match the lines around it
        [Parameter()]
        [string]$Indent = ''
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        $inner = "$Indent    "
        $lines = [System.Collections.Generic.List[string]]::new()
        $lines.Add("$Indent$Name = @{")
        foreach($key in $Data.Keys)
        {
            if($key -notmatch '^[A-Za-z][A-Za-z0-9]*$')
            {
                throw "Manifest keys must be letters and numbers, starting with a letter: '$key'"
            }
            $value = $Data[$key]
            if($value -is [System.Collections.IDictionary])
            {
                if($value.Count -ge 1)
                {
                    (Format-MFManifestBlock -Name $key -Data $value -Indent $inner) -split "`n" | ForEach-Object { $lines.Add($_) }
                }
            }elseif($value -is [bool]){
                $lines.Add("$inner$key = `$$("$value".ToLower())")
            }elseif($value -is [System.Collections.IEnumerable] -and $value -isnot [string]){
                (Format-MFManifestList -Name $key -Item @($value) -Indent $inner) -split "`n" | ForEach-Object { $lines.Add($_) }
            }elseif(![string]::IsNullOrEmpty("$value")){
                #PowerShell's own escaping, as it ends a single-quoted string at four characters, not one: the plain
                #apostrophe and three typographic quotes. Doubling only the plain one let a value with a typographic
                #quote end its string, and write keys of its own into the manifest
                $lines.Add("$inner$key = '$([System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent("$value"))'")
            }
        }
        $lines.Add("$Indent}")
        $lines -join "`n"
    }
}
