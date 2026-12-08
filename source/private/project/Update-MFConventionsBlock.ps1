function Update-MFConventionsBlock
{
    <#
        .SYNOPSIS
            Brings the Project facts block in a project's CONVENTIONS.md up to date with its settings

        .DESCRIPTION
            Rewrites the block between <!-- moduleforge:start --> and <!-- moduleforge:end --> in CONVENTIONS.md when it
            no longer matches what the project's settings give, keeping the rest of the file, its line endings and any
            byte order mark. Called by the commands that change what the block shows, such as Add-MFProjectWorkflow and
            Update-MFProject, so the block doesn't go out of date as soon as a project is set up.

            Does nothing when the project has no CONVENTIONS.md, or one with no ModuleForge block, as that's all the
            project's own. Returns a result only when it changed the file.

        .EXAMPLE
            Update-MFConventionsBlock -ModulePath C:\Projects\MyModule

            #### DESCRIPTION
            After turning on Build Test, lists it in the block's workflows.

            #### OUTPUT
            Path           Action
            ----           ------
            CONVENTIONS.md Updated

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([PSCustomObject])]
    PARAM(
        #Root path of the module
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #Module Config reference
        [Parameter()]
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
        $blockPattern = '(?s)<!-- moduleforge:start.*?<!-- moduleforge:end -->'
    }
    process{
        $root = (Resolve-Path -LiteralPath $ModulePath -ErrorAction Stop).ProviderPath
        $conventions = Join-Path -Path $root -ChildPath 'CONVENTIONS.md'
        if(!(Test-Path -LiteralPath $conventions -PathType Leaf))
        {
            write-verbose 'No CONVENTIONS.md, so nothing to update'
            return
        }
        $text = [IO.File]::ReadAllText($conventions)
        $current = [regex]::Match($text, $blockPattern)
        if(!$current.Success)
        {
            write-verbose 'CONVENTIONS.md has no ModuleForge block, so it''s all the project''s own'
            return
        }
        $block = ConvertTo-MFConventionsBlock -Facts (Get-MFProjectFacts -ModulePath $root -Catalog @(Get-MFTemplateCatalog -ResourceFolder $resourceFolder) -ConfigFile $ConfigFile)
        if(($current.Value -replace "`r`n", "`n").Trim() -ceq $block.Trim())
        {
            write-verbose 'The Project facts in CONVENTIONS.md are up to date'
            return
        }
        if($PSCmdlet.ShouldProcess('CONVENTIONS.md', 'Update the Project facts between the ModuleForge markers'))
        {
            $newline = if($text.Contains("`r`n")){ "`r`n" }else{ "`n" }
            $newBlock = $block -replace "`n", $newline
            #Keep a UTF-8 byte order mark if the file had one, as ReadAllText drops it
            $head = [byte[]]::new(3)
            $stream = [IO.File]::OpenRead($conventions)
            try{ $null = $stream.Read($head, 0, 3) }finally{ $stream.Dispose() }
            $encoding = [Text.UTF8Encoding]::new($head[0] -eq 0xEF -and $head[1] -eq 0xBB -and $head[2] -eq 0xBF)
            [IO.File]::WriteAllText($conventions, [regex]::Replace($text, $blockPattern, { $newBlock }), $encoding)
            [PSCustomObject]@{ Path = 'CONVENTIONS.md'; Action = 'Updated' }
        }
    }
}
