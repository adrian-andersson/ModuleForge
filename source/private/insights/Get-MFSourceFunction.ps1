function Get-MFSourceFunction
{

    <#
        .SYNOPSIS
            Read every function in a project's source, public and private, without running it.

        .DESCRIPTION
            Reads the files the build would, so one it leaves out, such as a .skip.ps1 file, isn't there. Methods of classes
            aren't functions, and neither are functions inside another.

        .EXAMPLE
            Get-MFSourceFunction -Root $root

            #### DESCRIPTION
            Gives each function in the project at $root, with its syntax tree.

        .OUTPUTS
            [PSCustomObject] - Name, Source, Public or Private, Path, in full, File, from the project's root, Line, and Ast, the
            function from the PowerShell parser

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's root folder, from Get-MFProjectRoot
        [Parameter(Mandatory)]
        [string]$Root
    )
    begin{
        $folders = [ordered]@{ functions = 'Public'; public = 'Public'; private = 'Private' }
        $isFunction = { $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -and $args[0].Parent -isnot [Management.Automation.Language.FunctionMemberAst] }
    }
    process{
        foreach($folder in $folders.Keys)
        {
            $path = Join-Path -Path $Root -ChildPath 'source' -AdditionalChildPath $folder
            if(!(Test-Path -LiteralPath $path)){ continue }
            Write-Verbose "Reading the functions in $path"
            foreach($item in Get-MFFolderItems -Path $path -PSScriptsOnly)
            {
                $tokens = $errors = $null
                $ast = [Management.Automation.Language.Parser]::ParseFile($item.Path, [ref]$tokens, [ref]$errors)
                foreach($function in $ast.FindAll($isFunction, $false))
                {
                    [PSCustomObject]@{
                        Name = $function.Name
                        Source = $folders[$folder]
                        Path = $item.Path
                        File = [IO.Path]::GetRelativePath($Root, $item.Path).Replace('\', '/')
                        Line = $function.Extent.StartLineNumber
                        Ast = $function
                    }
                }
            }
        }
    }
}