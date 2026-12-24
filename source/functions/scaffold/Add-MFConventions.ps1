function Add-MFConventions
{
    <#
        .SYNOPSIS
            Adds CONVENTIONS.md, the project's rules and facts for people and AI assistants, and an AGENTS.md pointing to it

        .DESCRIPTION
            Adds a CONVENTIONS.md to the project root: how the module is built, tested and released, with rules, samples and
            a definition of done, for contributors and for AI coding assistants to read before they change anything.

            The file is yours to change, apart from one block of Project facts between <!-- moduleforge:start --> and
            <!-- moduleforge:end -->, which ModuleForge writes from the project's settings: where functions and tests go,
            the CI and Project Rules in use, the commit prefixes, and the commands for each step. Update-MFProjectTemplate
            keeps that block up to date, and touches nothing else in the file.

            Also adds an AGENTS.md, which many AI tools read first, saying to read and follow CONVENTIONS.md. An AGENTS.md
            the project already has is left alone, with a warning if it doesn't mention CONVENTIONS.md.

            A CONVENTIONS.md the project already has keeps its text. Its block is brought up to date, or added at the end
            when it hasn't got one. -Force replaces the whole file with ModuleForge's.

            ModuleForge's own text changes between versions, and an upgrade never changes yours. -WriteNew writes it beside
            yours, as CONVENTIONS.md.new, when the two differ, to bring across what you want and then delete.

        .EXAMPLE
            Add-MFConventions

            #### DESCRIPTION
            Adds CONVENTIONS.md and AGENTS.md to the project in the current folder.

            #### OUTPUT
            Path           Action
            ----           ------
            CONVENTIONS.md Added
            AGENTS.md      Added

        .EXAMPLE
            Add-MFConventions -WriteNew

            #### DESCRIPTION
            After an upgrade, writes ModuleForge's current text beside the project's own, to compare.

            #### OUTPUT
            Path               Action
            ----               ------
            CONVENTIONS.md     Updated
            CONVENTIONS.md.new WroteNewBeside

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(SupportsShouldProcess)]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Conventions is one set of rules, as CONVENTIONS.md is one file')]
    [OutputType([PSCustomObject])]
    PARAM(
        #Root path of the module. Uses the current working directory by default
        [Parameter(ValueFromPipelineByPropertyName)]
        [alias('Path')]
        [string]$ModulePath = $(Get-Location).Path,
        #Replace an existing CONVENTIONS.md with ModuleForge's, rather than only bringing its block up to date
        [switch]$Force,
        #Write ModuleForge's current text beside a CONVENTIONS.md that differs from it, as CONVENTIONS.md.new, to compare
        [Parameter()]
        [switch]$WriteNew,
        #Module Config reference
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        if($mockPsScriptRoot)
        {
            #Assume we are in pester test, and use the $mockPsScriptRoot param
            write-verbose 'Assuming PSScriptRoot from $mockPsScriptRoot. This should only be done for testing'
            $resourceFolder = Join-Path -Path $mockPsScriptRoot -ChildPath 'resource'
        }else{
            $resourceFolder = Join-Path -Path $PSScriptRoot -ChildPath 'resource'
        }
        $conventionsFolder = Join-Path -Path $resourceFolder -ChildPath 'conventions'
        if(!(Test-Path -LiteralPath $conventionsFolder))
        {
            throw 'Unable to find the conventions templates in the ModuleForge module'
        }
        $blockPattern = '(?s)<!-- moduleforge:start.*?<!-- moduleforge:end -->'
    }
    process{
        $root = (Resolve-Path -LiteralPath $ModulePath -ErrorAction Stop).ProviderPath
        if(!(Test-Path -LiteralPath (Join-Path -Path $root -ChildPath $ConfigFile)))
        {
            throw "No ModuleForge config found in $root. Please check your module path"
        }
        $facts = Get-MFProjectFacts -ModulePath $root -Catalog @(Get-MFTemplateCatalog -ResourceFolder $resourceFolder) -ConfigFile $ConfigFile
        $block = ConvertTo-MFConventionsBlock -Facts $facts

        #CONVENTIONS.md: ModuleForge's, or the project's own with its block brought up to date
        $conventions = Join-Path -Path $root -ChildPath 'CONVENTIONS.md'
        $exists = Test-Path -LiteralPath $conventions -PathType Leaf
        $template = [IO.File]::ReadAllText((Join-Path -Path $conventionsFolder -ChildPath 'CONVENTIONS.md'))
        #Replace, not -replace, as the block and the module name are text, not patterns
        $latest = $template.Replace('{{ModuleName}}', $facts.ModuleName).Replace('{{ModuleForgeBlock}}', $block)
        $latest = ($latest -replace '\r?\n', "`n").TrimEnd() + "`n"
        if(!$exists -or $Force)
        {
            if($PSCmdlet.ShouldProcess('CONVENTIONS.md', $(if($exists){ 'Replace with ModuleForge''s' }else{ 'Add' })))
            {
                [IO.File]::WriteAllText($conventions, $latest)
                [PSCustomObject]@{ Path = 'CONVENTIONS.md'; Action = $(if($exists){ 'Replaced' }else{ 'Added' }) }
            }
        }else{
            $text = [IO.File]::ReadAllText($conventions)
            $newline = if($text.Contains("`r`n")){ "`r`n" }else{ "`n" }
            $newBlock = $block -replace "`n", $newline
            #Keep a UTF-8 byte order mark if the file had one, as ReadAllText drops it
            $head = [byte[]]::new(3)
            $stream = [IO.File]::OpenRead($conventions)
            try{ $null = $stream.Read($head, 0, 3) }finally{ $stream.Dispose() }
            $encoding = [Text.UTF8Encoding]::new($head[0] -eq 0xEF -and $head[1] -eq 0xBB -and $head[2] -eq 0xBF)
            $current = [regex]::Match($text, $blockPattern)
            if($current.Success -and ($current.Value -replace "`r`n", "`n").Trim() -ceq $block.Trim())
            {
                write-verbose 'CONVENTIONS.md and its Project facts are up to date'
            }elseif($current.Success){
                if($PSCmdlet.ShouldProcess('CONVENTIONS.md', 'Update the Project facts between the ModuleForge markers'))
                {
                    [IO.File]::WriteAllText($conventions, [regex]::Replace($text, $blockPattern, { $newBlock }), $encoding)
                    [PSCustomObject]@{ Path = 'CONVENTIONS.md'; Action = 'Updated' }
                }
            }else{
                if($PSCmdlet.ShouldProcess('CONVENTIONS.md', 'Add the Project facts at the end, keeping the rest'))
                {
                    [IO.File]::WriteAllText($conventions, $text.TrimEnd() + $newline + $newline + $newBlock + $newline, $encoding)
                    Write-Warning 'CONVENTIONS.md had no ModuleForge block, so the Project facts are added at the end. Move the block anywhere in the file, and Update-MFProjectTemplate keeps it up to date there'
                    [PSCustomObject]@{ Path = 'CONVENTIONS.md'; Action = 'BlockAdded' }
                }
            }
        }

        #ModuleForge's text beside the project's, when they differ in more than the block, which is up to date by now
        if($WriteNew -and $exists -and !$Force)
        {
            $own = ([IO.File]::ReadAllText($conventions) -replace '\r?\n', "`n" -replace $blockPattern, '').Trim()
            if($own -ceq ($latest -replace $blockPattern, '').Trim())
            {
                write-verbose 'CONVENTIONS.md already has ModuleForge''s current text'
            }elseif($PSCmdlet.ShouldProcess('CONVENTIONS.md.new', 'Write ModuleForge''s current text, to compare')){
                [IO.File]::WriteAllText("$conventions.new", $latest)
                [PSCustomObject]@{ Path = 'CONVENTIONS.md.new'; Action = 'WroteNewBeside' }
            }
        }

        #AGENTS.md: many AI tools read it first, so point it to CONVENTIONS.md, without changing one the project has
        $agents = Join-Path -Path $root -ChildPath 'AGENTS.md'
        if(!(Test-Path -LiteralPath $agents -PathType Leaf))
        {
            if($PSCmdlet.ShouldProcess('AGENTS.md', 'Add, pointing to CONVENTIONS.md'))
            {
                Copy-Item -LiteralPath (Join-Path -Path $conventionsFolder -ChildPath 'AGENTS.md') -Destination $agents
                [PSCustomObject]@{ Path = 'AGENTS.md'; Action = 'Added' }
            }
        }elseif([IO.File]::ReadAllText($agents) -notmatch 'CONVENTIONS\.md'){
            Write-Warning 'AGENTS.md is the project''s own, so it''s left as it is, but it doesn''t mention CONVENTIONS.md. Add a line such as: Read and follow CONVENTIONS.md'
        }
    }
}
