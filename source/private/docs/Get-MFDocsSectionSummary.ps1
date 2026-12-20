function Get-MFDocsSectionSummary
{
    <#
        .SYNOPSIS
            Returns the first line of plain text after a docs page's H1 heading, to describe its section

        .DESCRIPTION
            Skips the page's front matter and everything up to its H1 heading, then returns the first line that isn't
            blank, a heading, a list item or a table row. Returns an empty string when there's no such line, or no
            page.

        .EXAMPLE
            Get-MFDocsSectionSummary -IndexPath ./docs/guides/index.md

            #### DESCRIPTION
            Returns the line that introduces the Guides section, for the docs homepage's sections table

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The section's index.md
        [Parameter(Mandatory)]
        [string]$IndexPath
    )
    process{
        write-verbose "Reading the summary from $IndexPath"
        if(!(test-path -LiteralPath $IndexPath)){ return '' }
        $fmCount = 0
        $inFm    = $false
        $pastH1  = $false
        foreach($sLine in (Get-Content -LiteralPath $IndexPath))
        {
            if($sLine -match '^---')
            {
                $fmCount++
                $inFm = $fmCount -lt 2
                continue
            }
            if($inFm){ continue }
            if($sLine -match '^# '){ $pastH1 = $true; continue }
            if($pastH1 -and $sLine.Trim() -ne '' -and $sLine -notmatch '^[#\-\|]')
            {
                return $sLine.Trim()
            }
        }
        ''
    }
}
