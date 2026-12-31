function Read-MFTextFile
{
    <#
        .SYNOPSIS
            Reads a file's text, and the encoding to write it back with

        .DESCRIPTION
            So a file that's changed keeps its byte order mark, or stays without one. A file that isn't valid UTF-8, such as an
            old one with an accent saved by Windows PowerShell, is read a byte to a character, so writing it back changes nothing
            but what was meant to change.

        .EXAMPLE
            $file = Read-MFTextFile -Path $path; [IO.File]::WriteAllText($path, $file.Text.Replace('a', 'b'), $file.Encoding)

            #### DESCRIPTION
            Changes a file, and keeps its encoding.

        .OUTPUTS
            [PSCustomObject] - Text and Encoding

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The file's full path
        [Parameter(Mandatory)]
        [string]$Path
    )
    process{
        Write-Verbose "Reading $Path"
        $reader = [IO.StreamReader]::new($Path, [Text.UTF8Encoding]::new($false, $true), $true)
        try{
            $text = $reader.ReadToEnd()
            $encoding = $reader.CurrentEncoding
        }catch [Text.DecoderFallbackException]{
            $encoding = [Text.Encoding]::Latin1
            $text = [IO.File]::ReadAllText($Path, $encoding)
        }finally{
            $reader.Dispose()
        }
        [PSCustomObject]@{ Text = $text; Encoding = $encoding }
    }
}
