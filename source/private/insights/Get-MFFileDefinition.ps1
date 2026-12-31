function Get-MFFileDefinition
{
    <#
        .SYNOPSIS
            Lists what a source file defines at its top: functions, their aliases, classes and enums

        .DESCRIPTION
            Reads the file's syntax without running it. A function inside another function isn't listed, and neither is one
            of two in an if, as neither is what the module always has.

        .EXAMPLE
            Get-MFFileDefinition -Path source/functions/Get-Thing.ps1

            #### DESCRIPTION
            What the file defines.

            #### OUTPUT
            Name         Kind     Function  Line
            ----         ----     --------  ----
            Get-Thing    Function Get-Thing    1
            Get-OldThing Alias    Get-Thing   14

        .OUTPUTS
            [PSCustomObject] - Name; Kind, Function, Alias, Class or Enum; Function, the function it is or is an alias of; and
            Line

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The file's full path
        [Parameter(Mandatory)]
        [string]$Path
    )
    process{
        Write-Verbose "Reading what $Path defines"
        $tokens = $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
        $statements = @($ast.BeginBlock.Statements; $ast.EndBlock.Statements)
        foreach($type in $statements.Where({ $_ -is [Management.Automation.Language.TypeDefinitionAst] }))
        {
            [PSCustomObject]@{ Name = $type.Name; Kind = $(if($type.IsEnum){ 'Enum' }else{ 'Class' }); Function = $null; Line = $type.Extent.StartLineNumber }
        }
        foreach($function in $statements.Where({ $_ -is [Management.Automation.Language.FunctionDefinitionAst] }))
        {
            $name = $function.Name -replace '^(global|script|local|private):', ''
            [PSCustomObject]@{ Name = $name; Kind = 'Function'; Function = $name; Line = $function.Extent.StartLineNumber }
            $aliases = @($function.Body.ParamBlock.Attributes).Where({ $_.TypeName.Name -match '^(System\.Management\.Automation\.)?Alias(Attribute)?$' })
            foreach($alias in $aliases.PositionalArguments.Where({ $_ -is [Management.Automation.Language.StringConstantExpressionAst] }))
            {
                [PSCustomObject]@{ Name = $alias.Value; Kind = 'Alias'; Function = $name; Line = $alias.Extent.StartLineNumber }
            }
        }
    }
}
