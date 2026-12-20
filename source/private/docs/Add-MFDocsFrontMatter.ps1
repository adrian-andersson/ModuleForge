function Add-MFDocsFrontMatter
{
    <#
        .SYNOPSIS
            Gives every docs section outside the functions folder Just The Docs front matter and index pages, where missing

        .DESCRIPTION
            Walks each folder in the docs folder, other than the functions folder, that holds markdown at any depth,
            and each folder directly inside it that holds markdown, stamping pages and writing index pages through
            Add-MFDocsSectionFrontMatter. Pages and index pages that already have Just The Docs front matter are left
            as they are.

            Just The Docs shows at most three levels in its sidebar, so folders deeper than that are left out, with
            a warning.

        .EXAMPLE
            Add-MFDocsFrontMatter -DocsPath ./docs -FunctionsFolder 'functions'

            #### DESCRIPTION
            Stamps every section of ./docs, other than ./docs/functions, which Write-MFModuleDocs writes itself

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #The docs folder
        [Parameter(Mandatory)]
        [string]$DocsPath,
        #The folder of function pages, which is left alone
        [Parameter()]
        [string]$FunctionsFolder = 'functions'
    )
    process{
        write-verbose 'StampAllDocs: scanning docs folder'
        $otherDirs = Get-ChildItem -LiteralPath $DocsPath -Directory | Where-Object {$_.Name -ne $FunctionsFolder}

        foreach($sectionDir in $otherDirs)
        {
            # Skip directories that contain no markdown content at any depth
            $allMd = @(Get-ChildItem $sectionDir.FullName -Filter '*.md' -Recurse -ErrorAction SilentlyContinue)
            if($allMd.Count -eq 0)
            {
                write-verbose "StampAllDocs: skipping '$($sectionDir.Name)'  - no markdown files"
                continue
            }

            $sectionTitle = ConvertTo-MFNavTitle -FolderName $sectionDir.Name
            $childSubDirs = @(Get-ChildItem $sectionDir.FullName -Directory -ErrorAction SilentlyContinue |
                                Where-Object {@(Get-ChildItem $_.FullName -Filter '*.md' -ErrorAction SilentlyContinue).Count -gt 0})
            Add-MFDocsSectionFrontMatter -SectionPath $sectionDir.FullName -Title $sectionTitle -SubDirs $childSubDirs

            # Process depth-2 subdirectories (grandchildren in JTD terms)
            foreach($subDir in $childSubDirs)
            {
                # Warn about depth-3+ folders  - JTD renders at most 3 sidebar levels
                if(Get-ChildItem $subDir.FullName -Directory -ErrorAction SilentlyContinue)
                {
                    write-warning "StampAllDocs: '$($subDir.Name)' has sub-folders beyond depth 2  - JTD renders at most 3 sidebar levels. These will not be auto-stamped."
                }
                Add-MFDocsSectionFrontMatter -SectionPath $subDir.FullName -Title (ConvertTo-MFNavTitle -FolderName $subDir.Name) -Parent $sectionTitle
            }
        }
    }
}
