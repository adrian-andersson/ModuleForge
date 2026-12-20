function Write-MFDocsHomePage
{
    <#
        .SYNOPSIS
            Writes the docs homepage, index.md, or updates the module version on one that's already there

        .DESCRIPTION
            On the first run, writes index.md with the module's name, version and description, a link to the change
            log, and a table of the docs folder's sections, each with the first line of its own index page.

            Once index.md exists, only its "> Module version:" line changes, so a homepage edited by hand keeps its
            sections table, links and wording.

        .EXAMPLE
            Write-MFDocsHomePage -DocsPath ./docs -ModuleName 'MyModule' -Version '1.2.0-prev003' -Description 'Does things'

            #### DESCRIPTION
            Writes ./docs/index.md for MyModule 1.2.0-prev003, or updates the version on the one already there

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #The docs folder
        [Parameter(Mandatory)]
        [string]$DocsPath,
        #The module's name, the homepage's heading
        [Parameter(Mandatory)]
        [string]$ModuleName,
        #The module's version, with any prerelease label
        [Parameter(Mandatory)]
        [string]$Version,
        #The module's description
        [Parameter()]
        [string]$Description,
        #Link to the change log
        [Parameter()]
        [switch]$IncludeChangeLog
    )
    process{
        $indexPath = join-path $DocsPath 'index.md'
        if(Test-Path -LiteralPath $indexPath)
        {
            # Homepage already exists - only update the version line to preserve the
            # hand-crafted sections table, root-level page links, and section names.
            $existingIndexContent = Get-Content -LiteralPath $indexPath -Raw
            $updatedIndexContent  = $existingIndexContent -replace '(?m)^> Module version:.*$', "> Module version: $Version"
            $updatedIndexContent | Out-File -LiteralPath $indexPath -Force -NoNewline
            write-verbose 'Homepage already exists - updated version line only'
            return
        }

        write-verbose 'Generating a new homepage'
        $indexLines = [System.Collections.Generic.List[string]]::new()
        $indexLines.Add('---')
        $indexLines.Add('layout: default')
        $indexLines.Add('title: Home')
        $indexLines.Add('nav_order: 1')
        $indexLines.Add('---')
        $indexLines.Add('')
        $indexLines.Add("# $ModuleName")
        $indexLines.Add('')
        $indexLines.Add("> Module version: $Version")
        $indexLines.Add('')

        if($Description)
        {
            $indexLines.Add($Description)
            $indexLines.Add('')
        }

        if($IncludeChangeLog)
        {
            $indexLines.Add('[Change Log](./changeLog.md)')
            $indexLines.Add('')
        }

        # Auto-discover sections from subdirectories of the docs folder
        $sectionDirs = Get-ChildItem -LiteralPath $DocsPath -Directory | Sort-Object Name
        if($sectionDirs)
        {
            $indexLines.Add('## Sections')
            $indexLines.Add('')
            $indexLines.Add('| Section | |')
            $indexLines.Add('| --- | --- |')

            foreach($sDir in $sectionDirs)
            {
                Write-Verbose "Adding section '$($sDir.Name)' to the docs index"
                $sDirTitle = ConvertTo-MFNavTitle -FolderName $sDir.Name
                $sDirDesc  = Get-MFDocsSectionSummary -IndexPath (join-path $sDir.FullName 'index.md')
                $indexLines.Add("| [$sDirTitle](./$($sDir.Name)/) | $sDirDesc |")
            }
        }

        $indexLines -join "`n" | Out-File -LiteralPath $indexPath -Force
    }
}
