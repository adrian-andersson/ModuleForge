function Set-MFFunctionAlias
{
    <#
        .SYNOPSIS
            Adds an alias to a function in a script's text, or takes one away

        .DESCRIPTION
            Works on the text, and writes nothing. The alias goes in the function's own [Alias()] attribute, which the build
            exports, beside any that are there. A function with no param block has nowhere for one, so nothing is returned.

        .EXAMPLE
            Set-MFFunctionAlias -Text $text -Function Get-Widget -Add Get-Thing

            #### DESCRIPTION
            The text, with [Alias('Get-Thing')] above Get-Widget's param block.

        .EXAMPLE
            Set-MFFunctionAlias -Text $text -Function Get-Thing -Remove Get-Thing

            #### DESCRIPTION
            The text without that alias, such as when a function goes back to a name that had become its alias.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Returns text, and changes nothing. Rename-MFFunction writes it')]
    [OutputType([string])]
    PARAM(
        #The script's text
        [Parameter(Mandatory)]
        [string]$Text,
        #The function's name
        [Parameter(Mandatory)]
        [string]$Function,
        #The alias to add
        [Parameter(Mandatory, ParameterSetName = 'Add')]
        [string]$Add,
        #The alias to take away
        [Parameter(Mandatory, ParameterSetName = 'Remove')]
        [string]$Remove
    )
    process{
        Write-Verbose "Changing the aliases of $Function"
        $tokens = $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseInput($Text, [ref]$tokens, [ref]$errors)
        $definition = $ast.Find({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -and $args[0].Name -eq $Function }, $false)
        $paramBlock = $definition.Body.ParamBlock
        if(!$paramBlock){ return }
        $attribute = @($paramBlock.Attributes).Where({ $_.TypeName.Name -match '^(System\.Management\.Automation\.)?Alias(Attribute)?$' }, 'First')[0]
        $names = @($attribute.PositionalArguments)

        if($Remove)
        {
            $kept = @($names.Where({ $_.Value -ne $Remove }).ForEach({ $_.Extent.Text }))
            if($kept.Count -eq $names.Count){ return $Text }
            if($kept)
            {
                $start = $names[0].Extent.StartOffset
                return $Text.Remove($start, $names[-1].Extent.EndOffset - $start).Insert($start, ($kept -join ', '))
            }
            #The only one, so the attribute goes, with its line when it's alone on it
            $before = [regex]::Match($Text.Substring(0, $attribute.Extent.StartOffset), '(?<=\n)[ \t]*$')
            $after = [regex]::Match($Text.Substring($attribute.Extent.EndOffset), '^[ \t]*\r?\n')
            $start = $attribute.Extent.StartOffset
            $end = $attribute.Extent.EndOffset
            if($before.Success -and $after.Success){ $start = $before.Index; $end += $after.Length }
            return $Text.Remove($start, $end - $start)
        }

        $quoted = "'$Add'"
        if($names){ return $Text.Insert($names[-1].Extent.EndOffset, ", $quoted") }
        #On a line of its own, below any other attributes, or beside param when the function is all on one line
        $start = $paramBlock.Extent.StartOffset
        $indent = [regex]::Match($Text.Substring(0, $start), '(?<=^|\n)[ \t]*$')
        $lineEnd = if($Text.Contains("`r`n")){ "`r`n" }else{ "`n" }
        $Text.Insert($start, "[Alias($quoted)]$(if($indent.Success){ "$lineEnd$($indent.Value)" })")
    }
}
