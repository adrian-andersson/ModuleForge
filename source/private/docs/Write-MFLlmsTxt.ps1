function Write-MFLlmsTxt
{
    <#
        .SYNOPSIS
            Writes llms.txt and llms-full.txt to a docs folder, so AI assistants can read a module's docs in one go.

        .DESCRIPTION
            llms.txt follows the format at llmstxt.org: the module's name, a one-line summary, then lists of links.
            It lists every function, with its synopsis, then the other docs pages. llms-full.txt holds every function
            page in full, without its front matter, as one file is easier for an AI assistant to read than many.

            Links are paths from the docs folder, such as functions/Get-Thing.md, so they work in the repository.

        .EXAMPLE
            Write-MFLlmsTxt -DocsPath ./docs -ModuleName MyModule -Version 1.2.0 -Description 'Does things'

            #### DESCRIPTION
            Writes docs/llms.txt and docs/llms-full.txt from the pages already in docs.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    PARAM(
        #The docs folder, with the function pages already written
        [Parameter(Mandatory)]
        [string]$DocsPath,
        #The module's name, for the heading
        [Parameter(Mandatory)]
        [string]$ModuleName,
        #The module's version, including any prerelease label
        [Parameter()]
        [string]$Version,
        #The module's description, for the summary line
        [Parameter()]
        [string]$Description,
        #The functions folder, inside the docs folder
        [Parameter()]
        [string]$FunctionsFolder = 'functions'
    )
    $docsFull = (Resolve-Path -Path $DocsPath -ErrorAction Stop).ProviderPath
    $functionsFull = Join-Path -Path $docsFull -ChildPath $FunctionsFolder
    $relative = { param($Path) $Path.Substring($docsFull.Length).TrimStart('\','/') -replace '\\','/' }
    #A page's text without its front matter, or PlatyPS's empty aliases section
    $body = {
        param($Path)
        $text = (Get-Content -Path $Path -Raw) -replace '\r\n', "`n"
        $text = $text -replace '(?s)^---\n.*?\n---\n', ''
        $text = $text -replace '(?s)## ALIASES\n.*?\{\{Insert list of aliases\}\}\n*', ''
        $text.Trim()
    }

    $functionPages = @(Get-ChildItem -Path $functionsFull -Filter '*.md' -ErrorAction SilentlyContinue | Where-Object Name -ne 'index.md' | Sort-Object Name)
    $otherPages = @(Get-ChildItem -Path $docsFull -Filter '*.md' -Recurse | Where-Object { !$_.FullName.StartsWith($functionsFull, [StringComparison]::OrdinalIgnoreCase) -and $_.Name -ne 'index.md' } | Sort-Object FullName)

    Write-Verbose "Listing $($functionPages.Count) function pages and $($otherPages.Count) other pages in llms.txt"
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("# $ModuleName")
    $lines.Add('')
    if($Description){ $lines.Add("> $(($Description -split '\r?\n' | Where-Object { $_.Trim() }) -join ' ')"); $lines.Add('') }
    if($Version){ $lines.Add("Module version: $Version. llms-full.txt has every function's help in one file."); $lines.Add('') }

    if($functionPages.Count -gt 0)
    {
        $lines.Add('## Functions')
        $lines.Add('')
        foreach($page in $functionPages)
        {
            $synopsis = ''
            if((& $body $page.FullName) -match '(?s)## SYNOPSIS\s*\n\s*(\S[^\n]*)'){ $synopsis = $Matches[1].Trim() }
            $entry = "- [$($page.BaseName)]($(& $relative $page.FullName))"
            if($synopsis){ $entry += ": $synopsis" }
            $lines.Add($entry)
        }
        $lines.Add('')
    }

    if($otherPages.Count -gt 0)
    {
        $lines.Add('## Docs')
        $lines.Add('')
        foreach($page in $otherPages)
        {
            $title = Get-MFH1FromFile -FilePath $page.FullName
            if(!$title){ $title = $page.BaseName }
            $lines.Add("- [$title]($(& $relative $page.FullName))")
        }
        $lines.Add('')
    }

    Write-Verbose 'Collecting every function page into llms-full.txt'
    $full = [System.Collections.Generic.List[string]]::new()
    $full.Add("# $ModuleName$(if($Version){ " $Version" })")
    $full.Add('')
    if($Description){ $full.Add($Description.Trim()); $full.Add('') }
    foreach($page in $functionPages)
    {
        #Each page's headings go down a level, under the module's heading. Not a # in a code block, which is a comment
        $inCode = $false
        foreach($line in ((& $body $page.FullName) -split "`n"))
        {
            if($line -match '^\s*```'){ $inCode = !$inCode }
            if(!$inCode -and $line -match '^#+ '){ $line = "#$line" }
            $full.Add($line)
        }
        $full.Add('')
    }

    $llmsPath = Join-Path -Path $docsFull -ChildPath 'llms.txt'
    $fullPath = Join-Path -Path $docsFull -ChildPath 'llms-full.txt'
    if($PSCmdlet.ShouldProcess($llmsPath, 'Write llms.txt'))
    {
        [System.IO.File]::WriteAllText($llmsPath, ($lines -join "`n").TrimEnd() + "`n")
    }
    if($PSCmdlet.ShouldProcess($fullPath, 'Write llms-full.txt'))
    {
        [System.IO.File]::WriteAllText($fullPath, ($full -join "`n").TrimEnd() + "`n")
    }
}
