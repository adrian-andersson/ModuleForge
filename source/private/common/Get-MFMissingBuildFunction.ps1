function Get-MFMissingBuildFunction
{

    <#
        .SYNOPSIS
            Finds source functions that are missing from a built module

        .DESCRIPTION
            Parses every script the build takes from the source functions, public and private folders, separately from
            the build's own analysis, and checks each top-level function is defined in the built module. Public functions
            (in the functions or public folder) must also be in FunctionsToExport.

            Returns one object per problem, so nothing returned means the build is complete.
            Build-MFProject uses it to fail a build that would otherwise ship without a function.

        ------------
        .EXAMPLE
            Get-MFMissingBuildFunction -SourcePath .\source -ModuleFile .\build\myModule\myModule.psm1 -FunctionsToExport 'Get-Thing'

            Function    File             Problem
            --------    ----             -------
            Set-Thing   Set-Thing.ps1    Not exported

        .OUTPUTS
            [PSCustomObject] - Function, File and Problem for each function missing from the build

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #Path to the source folder
        [Parameter(Mandatory)]
        [string]$SourcePath,
        #Path to the built .psm1, and to any file it loads that has functions in it
        [Parameter(Mandatory)]
        [string[]]$ModuleFile,
        #The function names the manifest will export
        [Parameter()]
        [AllowEmptyCollection()]
        [string[]]$FunctionsToExport = @()
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="

        #Top-level functions only. FindAll without nested script blocks leaves out functions defined inside other functions
        $getTopLevelFunctionName = {
            param([string]$ScriptPath)
            $parseTokens = $null
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($ScriptPath, [ref]$parseTokens, [ref]$parseErrors)
            $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false).Name
        }
    }
    process{
        [array]$builtFunctions = foreach($builtFile in $ModuleFile)
        {
            if(!(Test-Path -LiteralPath $builtFile))
            {
                throw "Unable to find the built module at: $builtFile"
            }
            write-verbose "Reading functions from the built module: $builtFile"
            & $getTopLevelFunctionName $builtFile
        }

        foreach($folder in 'functions','public','private')
        {
            $folderPath = Join-Path -Path $SourcePath -ChildPath $folder
            if(!(Test-Path -LiteralPath $folderPath))
            {
                write-verbose "$folderPath not found. Skipping"
                continue
            }
            #The same file list the build uses, so .mfignore and skipped files are left out here too
            $sourceFiles = Get-MFFolderItems -Path $folderPath -PSScriptsOnly
            foreach($sourceFile in $sourceFiles)
            {
                write-verbose "Checking functions from $($sourceFile.Name)"
                foreach($functionName in (& $getTopLevelFunctionName $sourceFile.Path))
                {
                    if($functionName -notin $builtFunctions)
                    {
                        [PSCustomObject]@{
                            Function = $functionName
                            File     = $sourceFile.Name
                            Problem  = 'Not in the module'
                        }
                    }elseif($folder -in 'functions','public' -and $functionName -notin $FunctionsToExport){
                        [PSCustomObject]@{
                            Function = $functionName
                            File     = $sourceFile.Name
                            Problem  = 'Not exported'
                        }
                    }
                }
            }
        }
    }
}
