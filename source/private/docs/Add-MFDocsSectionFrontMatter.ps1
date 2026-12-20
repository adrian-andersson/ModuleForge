function Add-MFDocsSectionFrontMatter
{
    <#
        .SYNOPSIS
            Gives a docs section's pages, and its index page, Just The Docs front matter where they have none

        .DESCRIPTION
            Stamps each markdown page directly in the folder that has no Just The Docs front matter, titled by its H1
            heading or its file name, under the section. Then writes the section's index.md, linking to those pages and
            to -SubDirs, unless one with Just The Docs front matter is already there.

            A page or index that already has front matter is never changed.

        .EXAMPLE
            Add-MFDocsSectionFrontMatter -SectionPath ./docs/guides -Title 'Guides'

            #### DESCRIPTION
            Stamps the pages in docs/guides under Guides, and writes docs/guides/index.md if it has no front matter

        .EXAMPLE
            Add-MFDocsSectionFrontMatter -SectionPath ./docs/guides/setup -Title 'Setup' -Parent 'Guides'

            #### DESCRIPTION
            Stamps the pages in docs/guides/setup under Setup, itself under Guides

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #The section's folder
        [Parameter(Mandatory)]
        [string]$SectionPath,
        #The section's navigation title
        [Parameter(Mandatory)]
        [string]$Title,
        #The navigation title of the section this one sits in, for a sub-section
        [Parameter()]
        [string]$Parent,
        #Sub-sections to link to from the index page
        [Parameter()]
        [object[]]$SubDirs = @()
    )
    process{
        write-verbose "StampAllDocs: section '$Title'$(if($Parent){ " (parent: '$Parent')" })"
        $mdFiles = @(Get-ChildItem -LiteralPath $SectionPath -Filter '*.md' | Where-Object {$_.Name -ne 'index.md'})

        # Non-destructively stamp the section's pages
        foreach($mdFile in $mdFiles)
        {
            if(Test-MFHasJtdFrontMatter -FilePath $mdFile.FullName)
            {
                write-verbose "StampAllDocs: skipping '$($mdFile.Name)'  - already has JTD front matter"
                continue
            }
            $h1        = Get-MFH1FromFile -FilePath $mdFile.FullName
            $pageTitle = if($h1){ $h1 }else{ $mdFile.BaseName }
            Add-MFJtdFrontMatter -FilePath $mdFile.FullName -Title $pageTitle -Parent $Title -GrandParent $Parent
            write-verbose "StampAllDocs: stamped '$($mdFile.Name)'"
        }

        # Create or update the section index.md (only when JTD front matter is absent)
        $indexPath = join-path $SectionPath 'index.md'
        if(!(test-path -LiteralPath $indexPath) -or !(Test-MFHasJtdFrontMatter -FilePath $indexPath))
        {
            $childLinks = Get-MFChildLinkList -MdFiles $mdFiles -SubDirs $SubDirs
            Write-MFSectionIndex -FilePath $indexPath -Title $Title -Parent $Parent -ChildLinks $childLinks
            write-verbose "StampAllDocs: wrote index for '$Title'"
        }else{
            write-verbose "StampAllDocs: skipping index for '$Title'  - already has JTD front matter"
        }
    }
}
