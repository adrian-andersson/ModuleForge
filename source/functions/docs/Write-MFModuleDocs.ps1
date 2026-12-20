function Write-MFModuleDocs
{

    <#
        .SYNOPSIS
            Generates and updates function documentation using Microsoft.PowerShell.PlatyPS, and creates an index for module functions.

        .DESCRIPTION
            Automates documentation generation based on module functions, leveraging Microsoft.PowerShell.PlatyPS
            to create Markdown help files. Injects Just The Docs front matter into every generated page so the
            Jekyll sidebar renders a proper navigation hierarchy without manual editing.

            Needs Microsoft.PowerShell.PlatyPS 1.0 or newer. The older platyPS 0.14 module is no longer used.

            PlatyPS front matter that changes with the machine or the day, ms.date and Locale, is dropped, so
            regenerating the docs only changes pages whose help actually changed.

            The -StampAllDocs switch extends that treatment to the entire docs folder: it scans every
            subdirectory, creates parent index pages with child link lists, and non-destructively injects
            front matter into any page that does not already carry a 'layout:' field. Pages with existing
            Just The Docs front matter are never modified.

        .EXAMPLE
            Write-MFModuleDocs -ModuleName 'MyCustomModule' -IncludeChangeLog

            #### DESCRIPTION
            Builds documentation for MyCustomModule and includes a full Git-based changelog alongside
            function help files.

        .EXAMPLE
            Write-MFModuleDocs -ModuleName 'MyCustomModule' -StampAllDocs -IncludeChangeLog

            #### DESCRIPTION
            Generates function docs, stamps all existing docs pages with Just The Docs front matter,
            and produces a changelog. Ideal for a CI pipeline docs update step.

        .EXAMPLE
            Write-MFModuleDocs -ModuleName 'MyCustomModule' -SkipIndex

            #### DESCRIPTION
            Generates function documentation without updating index.md.

        .EXAMPLE
            Write-MFModuleDocs -ModuleName 'MyCustomModule' -LlmsTxt

            #### DESCRIPTION
            Also writes docs/llms.txt, listing every function with its synopsis, and docs/llms-full.txt, with every
            function page in one file, for AI assistants to read.

        .INPUTS
            [string] - ModulePath is accepted as pipeline input or via direct assignment.

        .NOTES
            Author: Adrian Andersson

    #>

    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification='Plural Docs reflects a short form of documentation')]
    PARAM(
        #The root path where documentation should be stored. Defaults to the current directory.
        [Parameter(ValueFromPipeline,ValueFromPipelineByPropertyName)]
        [alias('Path')]
        [string]$ModulePath = $(get-item .).fullname,
        #The name of the PowerShell module for which documentation should be generated.
        [Parameter(Mandatory)]
        [alias('module')]
        [ValidateScript({ Get-Module -Name $_ -ErrorAction SilentlyContinue })]
        [string]$ModuleName,
        #Specify the docs folder. All files and index.md will be created here and in subfolders. Defaults to 'docs'.
        [Parameter()]
        [alias('docsPath')]
        [string]$DocsFolder = 'docs',
        #Subfolder within DocsFolder where function documentation is stored. Defaults to 'functions'.
        [Parameter()]
        [alias('functionsPath')]
        [string]$FunctionsFolder = 'functions',
        #If specified, retrieves and includes a Markdown changelog based on Git commit history.
        [Parameter()]
        [switch]$IncludeChangeLog,
        #If specified, skips creating or updating the index.md homepage.
        [Parameter()]
        [switch]$SkipIndex,
        #If specified, scans all subdirectories of the docs folder and non-destructively injects
        #Just The Docs front matter into pages that do not already have a 'layout:' field.
        #Creates parent index pages with child link lists where none exist.
        [Parameter()]
        [switch]$StampAllDocs,
        #If specified, also writes llms.txt and llms-full.txt to the docs folder, for AI assistants: a list of every
        #function with its synopsis and the other pages, and every function page in one file
        [Parameter()]
        [switch]$LlmsTxt
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        #Use the copy already loaded if there is one, as a workflow imports the version it pinned. Otherwise the newest installed
        $platyPs = (get-module -Name Microsoft.PowerShell.PlatyPS|Sort-Object -Property version -Descending|select-object -first 1)
        if(!$platyPs)
        {
            $platyPs = (get-module -Name Microsoft.PowerShell.PlatyPS -ListAvailable|Sort-Object -Property version -Descending|select-object -first 1)
        }
        if($platyPs -and $platyPs.Version -ge [version]'1.0.0')
        {
            write-verbose "Build Function Documentation with Microsoft.PowerShell.PlatyPS Version $($platyPs.version)"
            Import-Module $platyPs -ErrorAction Stop
        }else{
            throw "This function relies on module Microsoft.PowerShell.PlatyPS 1.0.0 or newer. Please install it from the PSGallery. The older platyPS module is no longer supported"
        }

        $module = (get-module -Name $ModuleName|Sort-Object -Property version -Descending|select-object -first 1)
        if($module)
        {
            write-verbose "Build Function Documentation for Module $ModuleName - version: $($module.version)"
        }else{
            throw "Module is not pre-loaded. Please import the module first"
        }
    }

    process{
        write-verbose "In path $ModulePath"
        $DocsFullPath = join-path -Path $ModulePath -ChildPath $DocsFolder
        write-verbose "DocsFullPath: $($DocsFullPath)"
        if(!(test-path $DocsFullPath))
        {
            write-verbose 'Need to make docs folder as it does not exist'
            $null = New-Item -ItemType Directory -Path $DocsFullPath
        }

        # Phase 0 - snapshot all existing front matter before any writes.
        # Stores a flat key->value dictionary per page so that hand-crafted fields
        # (nav_order, custom titles, etc.) survive regeneration. Keys are
        # forward-slash relative paths from DocsFullPath (e.g. 'functions/index.md').
        $frontMatterCache = @{}
        $existingMdFiles  = Get-ChildItem $DocsFullPath -Filter '*.md' -Recurse -ErrorAction SilentlyContinue
        foreach($existingFile in $existingMdFiles)
        {
            $existingContent = Get-Content $existingFile.FullName -Raw -ErrorAction SilentlyContinue
            if($existingContent -and $existingContent -match '(?s)^---\r?\n(.*?)\r?\n---')
            {
                $fmDict = [ordered]@{}
                foreach($fmLine in ($Matches[1] -split '\r?\n'))
                {
                    if($fmLine -match '^([\w][\w_ -]*):\s*(.+)$')
                    {
                        $fmDict[$Matches[1].Trim()] = $Matches[2].Trim()
                    }
                }
                $relPath = $existingFile.FullName.Substring($DocsFullPath.Length).TrimStart([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar).Replace('\','/')
                $frontMatterCache[$relPath] = $fmDict
            }
        }
        write-verbose "Front matter snapshot: $($frontMatterCache.Count) pages cached"

        $functionsFullPath = join-path -Path $DocsFullPath -ChildPath $FunctionsFolder
        if(!(test-path $functionsFullPath))
        {
            write-verbose 'Need to make functions folder as it does not exist'
            $null = New-Item -ItemType Directory -Path $functionsFullPath
        }else{
            write-verbose 'Recreating Functions Folder'
            try{
                remove-item -LiteralPath $functionsFullPath -ErrorAction Stop -Force -Recurse
            }catch{
                throw 'Error cleaning up existing functions folder'
            }
            $null = New-Item -ItemType Directory -Path $functionsFullPath
        }

        # Generate raw function docs via PlatyPS
        write-verbose 'Create markdown help from module help'
        $null = New-MarkdownCommandHelp -ModuleInfo $module -OutputFolder $functionsFullPath -Force

        # PlatyPS writes into a subfolder named after the module. Move the pages up into the functions folder
        $platyModuleFolder = join-path -Path $functionsFullPath -ChildPath $module.Name
        if(test-path $platyModuleFolder)
        {
            Get-ChildItem $platyModuleFolder -Filter '*.md' | Move-Item -Destination $functionsFullPath -Force
            remove-item -LiteralPath $platyModuleFolder -Recurse -Force
        }

        #PlatyPS writes nothing, without an error, if a function of the same name is loaded outside the module.
        #Stop rather than publish an empty functions section
        $generatedPages = @(Get-ChildItem $functionsFullPath -Filter '*.md')
        $exportedCount = @($module.ExportedFunctions.Keys).Count
        if($generatedPages.Count -eq 0 -and $exportedCount -gt 0)
        {
            throw "PlatyPS generated no pages for the $exportedCount functions $($module.Name) exports. Check no function of the same name is loaded outside the module, such as by dot-sourcing"
        }
        if($generatedPages.Count -lt $exportedCount)
        {
            write-warning "PlatyPS generated $($generatedPages.Count) pages for the $exportedCount functions $($module.Name) exports"
        }

        # Turn every generated function page into a Just The Docs page
        $functionsNavTitle = ConvertTo-MFNavTitle -FolderName $FunctionsFolder
        write-verbose "Injecting JTD front matter into function pages (parent: '$functionsNavTitle')"

        foreach($funcFile in (Get-ChildItem $functionsFullPath -Filter '*.md' | Where-Object {$_.Name -ne 'index.md'}))
        {
            Write-Verbose "Adding front matter to $($funcFile.Name)"
            $rawContent = Get-Content $funcFile.FullName -Raw
            ConvertTo-MFFunctionDocPage -Content $rawContent -Parent $functionsNavTitle -FallbackTitle $funcFile.BaseName | Out-File $funcFile.FullName -Force
        }

        # Create the functions/index.md parent page with a full child link list
        write-verbose "Creating $FunctionsFolder parent index page"
        $funcMdFiles    = Get-ChildItem $functionsFullPath -Filter '*.md' | Where-Object {$_.Name -ne 'index.md'}
        $funcChildLinks = Get-MFChildLinkList -MdFiles $funcMdFiles -SubDirs @()

        # Restore any hand-crafted front matter fields from the snapshot
        $funcIndexCacheKey = "$FunctionsFolder/index.md"
        $savedFuncFm = if($frontMatterCache.Contains($funcIndexCacheKey)){ $frontMatterCache[$funcIndexCacheKey] }else{ @{} }

        $funcIndexLines = [System.Collections.Generic.List[string]]::new()
        $funcIndexLines.Add('---')
        $funcIndexLines.Add('layout: default')
        $funcIndexLines.Add("title: $functionsNavTitle")
        $funcIndexLines.Add('has_children: true')
        $funcIndexLines.Add("permalink: /$FunctionsFolder/")
        if($savedFuncFm.Contains('nav_order')){ $funcIndexLines.Add("nav_order: $($savedFuncFm['nav_order'])") }
        $funcIndexLines.Add('---')
        $funcIndexLines.Add('')
        $funcIndexLines.Add("# $functionsNavTitle")
        $funcIndexLines.Add('')
        $funcIndexLines.Add("Reference documentation for all exported $ModuleName functions.")
        $funcIndexLines.Add('')
        foreach($link in $funcChildLinks){ $funcIndexLines.Add($link) }
        $funcIndexLines -join "`n" | Out-File (join-path $functionsFullPath 'index.md') -Force

        # Changelog - prepend JTD front matter, restoring nav_order from the snapshot if present
        if($IncludeChangeLog)
        {
            write-verbose 'Creating changelog file'
            $changeLog = get-mfGitChangeLog -all
            write-verbose "ChangeLog: `n$($changeLog)"
            if($changeLog)
            {
                $changeLogPath    = join-path $DocsFullPath -ChildPath 'changeLog.md'
                $savedClFm        = if($frontMatterCache.Contains('changeLog.md')){ $frontMatterCache['changeLog.md'] }else{ @{} }
                $changeLogNavOrder = if($savedClFm.Contains('nav_order')){ $savedClFm['nav_order'] }else{ 2 }
                $changeLogFm      = "---`nlayout: default`ntitle: Change Log`nnav_order: $changeLogNavOrder`n---`n`n"
                $changeLogBody    = if($changeLog -is [array]){ $changeLog -join "`n" }else{ $changeLog.ToString() }
                $changeLogFm + $changeLogBody | Out-File $changeLogPath -Force
            }else{
                write-warning 'changeLog notes were not captured as none existed, or something went wrong'
            }
        }

        # StampAllDocs  - walk every subdirectory except the functions folder and non-destructively
        # inject JTD front matter + create parent index pages wherever they are missing.
        if($StampAllDocs)
        {
            Add-MFDocsFrontMatter -DocsPath $DocsFullPath -FunctionsFolder $FunctionsFolder
        }

        # Version string  - include prerelease label when present
        $moduleVersion = $module.Version.ToString()
        if($module.PrivateData.PSData.Prerelease)
        {
            $moduleVersion += "-$($module.PrivateData.PSData.Prerelease)"
        }

        # Build the homepage (index.md)  - version-stamped intro with auto-discovered sections table
        if($SkipIndex)
        {
            write-verbose 'Skipping Index File'
        }else{
            write-verbose 'Creating homepage index'
            Write-MFDocsHomePage -DocsPath $DocsFullPath -ModuleName $ModuleName -Version $moduleVersion -Description $module.Description -IncludeChangeLog:$IncludeChangeLog
        }

        if($LlmsTxt)
        {
            write-verbose 'Writing llms.txt and llms-full.txt'
            Write-MFLlmsTxt -DocsPath $DocsFullPath -ModuleName $ModuleName -Version $moduleVersion -Description $module.Description -FunctionsFolder $FunctionsFolder
        }
    }

}
