function Get-MFFunctionParameter
{

    <#
        .SYNOPSIS
            List a function's parameters with their types, as one line each, from its parsed source.

        .DESCRIPTION
            Gives each as it would be typed, such as -Text <string> (mandatory), so a reader can tell whether the function
            takes what they have. A parameter that's only mandatory in a parameter set names the set. One marked DontShow is
            left out, as it's not for callers.

        .EXAMPLE
            Get-MFFunctionParameter -Function $ast

            #### DESCRIPTION
            Lists the parameters of a function the PowerShell parser has read.

            #### OUTPUT
            -Text <string> (mandatory)
            -MaxLength <int>

        .OUTPUTS
            [string] - one for each parameter, in order

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The function, from the PowerShell parser
        [Parameter(Mandatory)]
        [Management.Automation.Language.FunctionDefinitionAst]$Function
    )
    begin{
        #[Parameter(Mandatory)] and [Parameter(Mandatory = $true)] both turn a switch on
        $isOn = { param($Attribute, [string]$Argument) [bool]($Attribute.NamedArguments | Where-Object ArgumentName -EQ $Argument | Where-Object { $_.ExpressionOmitted -or $_.Argument.Extent.Text -ne '$false' }) }
    }
    process{
        #A function has its parameters in a param block, or after its name
        $parameters = @($Function.Body.ParamBlock.Parameters) + @($Function.Parameters) | Where-Object { $_ }
        Write-Verbose "$($Function.Name) has $(@($parameters).Count) parameters"
        foreach($parameter in $parameters)
        {
            Write-Verbose "Reading $($parameter.Name)"
            $attributes = @($parameter.Attributes.Where({ $_ -is [Management.Automation.Language.AttributeAst] -and $_.TypeName.Name -in 'Parameter', 'ParameterAttribute' }))
            if($attributes.Where({ & $isOn $_ 'DontShow' })){ continue }
            $line = "-$($parameter.Name.VariablePath.UserPath)"
            $type = $parameter.Attributes.Where({ $_ -is [Management.Automation.Language.TypeConstraintAst] }, 'First')[0]
            if($type){ $line += " <$($type.TypeName.FullName)>" }
            $mandatory = @($attributes.Where({ & $isOn $_ 'Mandatory' }))
            $sets = @($mandatory.NamedArguments.Where({ $_.ArgumentName -eq 'ParameterSetName' }).ForEach({ $_.Argument.Extent.Text.Trim('''"') }))
            if($mandatory.Count -and $sets.Count -eq $mandatory.Count){ $line += " (mandatory in the $($sets -join ' and ') set$(if($sets.Count -gt 1){ 's' }))" }
            elseif($mandatory.Count){ $line += ' (mandatory)' }
            $line
        }
    }
}