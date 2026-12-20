function ConvertTo-MFFunctionDocPage
{
    <#
        .SYNOPSIS
            Turns a function page as PlatyPS writes it into one for a Just The Docs site

        .DESCRIPTION
            Returns the page with:

            - Just The Docs front matter first, layout, title and parent, then PlatyPS's own front matter, less title,
              which clashes, and ms.date and Locale, which change with the day and the machine and would otherwise
              rewrite every page on every run
            - its title taken from its H1 heading, or -FallbackTitle when it has none
            - the -ProgressAction parameter section removed, as PowerShell 7 adds it to every function
            - the default parameter set's heading, __AllParameterSets, made readable

        .EXAMPLE
            ConvertTo-MFFunctionDocPage -Content (Get-Content -Raw ./docs/functions/Get-Thing.md) -Parent 'Functions' -FallbackTitle 'Get-Thing'

            #### DESCRIPTION
            Returns Get-Thing's page with front matter that puts it under Functions in the site's navigation

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The page as PlatyPS wrote it
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Content,
        #The navigation title of the folder the page sits in
        [Parameter(Mandatory)]
        [string]$Parent,
        #The title to use when the page has no H1 heading, usually the file's name
        [Parameter(Mandatory)]
        [string]$FallbackTitle
    )
    process{
        write-verbose "Converting the $FallbackTitle page for Just The Docs"
        #PlatyPS front matter to drop: title clashes with the JTD title, and ms.date and Locale change with the
        #day and the machine, which would rewrite every page on every run
        $droppedPlatyKeys = 'title','ms.date','Locale'

        # Parse and normalise the existing PlatyPS front matter
        $existingFm  = ''
        $bodyContent = $Content
        if($Content -match '(?s)^---\r?\n(.*?)\r?\n---\r?\n')
        {
            #Take both from $Matches first, as the -match in the filter below replaces it
            $bodyContent = $Content.Substring($Matches[0].Length)
            $platyFmLines = ($Matches[1] -replace '\r\n', "`n") -split "`n"
            $existingFm  = ($platyFmLines | Where-Object {
                !($_ -match '^([^:]+):' -and $Matches[1].Trim() -in $droppedPlatyKeys)
            }) -join "`n"
        }

        # Derive the page title from the H1 heading
        $pageTitle = $FallbackTitle
        if($bodyContent -match '(?m)^# (.+)')
        {
            $pageTitle = $Matches[1].Trim()
        }

        # Strip the ProgressAction parameter section line-by-line
        $bodyLines        = $bodyContent -split '(?:\r?\n)'
        $filteredLines    = [System.Collections.Generic.List[string]]::new()
        $inProgressAction = $false
        foreach($line in $bodyLines)
        {
            if($line -match '^### -ProgressAction')
            {
                $inProgressAction = $true
                continue
            }
            if($inProgressAction -and $line -match '^### ')
            {
                $inProgressAction = $false
            }
            if($line -match '^### __AllParameterSets\s*$')
            {
                $line = '### All parameter sets'
            }
            if(-not $inProgressAction){ $filteredLines.Add($line) }
        }
        $cleanBody = $filteredLines -join "`n"

        # Build merged front matter: JTD fields first, then original PlatyPS fields
        $jtdFields = "layout: default`ntitle: $pageTitle`nparent: $Parent"
        $mergedFm  = if($existingFm){"$jtdFields`n$existingFm"}else{$jtdFields}

        "---`n$mergedFm`n---`n$cleanBody"
    }
}
