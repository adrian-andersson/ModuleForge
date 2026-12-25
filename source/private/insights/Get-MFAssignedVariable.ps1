function Get-MFAssignedVariable
{

    <#
        .SYNOPSIS
            Find the variables a piece of code sets, each with where in the file it has its value from.

        .DESCRIPTION
            Reads assignments, foreach loops and parameters. $a.b = 1 and $a['b'] = 1 change what's in $a, so they don't count
            as setting it.

        .EXAMPLE
            $statements | Get-MFAssignedVariable

            #### DESCRIPTION
            Gives each variable the statements set, once for each time it's set.

        .OUTPUTS
            [PSCustomObject] - Name, From, the place in the file it has its value from, Inner, true for a loop's variable or a
            parameter, and Node, where it's set. For +=, which reads it first, Node is empty and From is past the end of any file

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The code, from the PowerShell parser
        [Parameter(Mandatory, ValueFromPipeline)]
        [Management.Automation.Language.Ast]$Ast
    )
    begin{
        $sets = { $args[0] -is [Management.Automation.Language.AssignmentStatementAst] -or $args[0] -is [Management.Automation.Language.ForEachStatementAst] -or $args[0] -is [Management.Automation.Language.ParameterAst] }
    }
    process{
        $setters = @($Ast.FindAll($sets, $true))
        Write-Verbose "Found $($setters.Count) places that set a variable from line $($Ast.Extent.StartLineNumber)"
        foreach($setter in $setters)
        {
            Write-Verbose "Reading what line $($setter.Extent.StartLineNumber) sets"
            $inner = if($setter -is [Management.Automation.Language.ParameterAst]){ $setter.Name }elseif($setter -is [Management.Automation.Language.ForEachStatementAst]){ $setter.Variable }
            if($inner)
            {
                [PSCustomObject]@{ Name = $inner.VariablePath.UserPath; From = $setter.Extent.StartOffset; Inner = $true; Node = $inner }
                continue
            }
            #One variable, or several with commas between, any of them with a type
            $targets = if($setter.Left -is [Management.Automation.Language.ArrayLiteralAst]){ $setter.Left.Elements }else{ $setter.Left }
            $reads = $setter.Operator -ne 'Equals'
            foreach($target in $targets)
            {
                while($target -is [Management.Automation.Language.AttributedExpressionAst]){ $target = $target.Child }
                if($target -isnot [Management.Automation.Language.VariableExpressionAst]){ continue }
                [PSCustomObject]@{ Name = $target.VariablePath.UserPath; From = $(if($reads){ [int]::MaxValue }else{ $setter.Extent.EndOffset }); Inner = $false; Node = $(if(!$reads){ $target }) }
            }
        }
    }
}