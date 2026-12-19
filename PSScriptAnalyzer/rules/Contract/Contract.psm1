using namespace System.Management.Automation.Language

function Get-MFContractFunction
{
    #The file's own functions, not nested ones or class methods, which NestedFunctions and classes cover
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][ScriptBlockAst]$ScriptBlockAst)
    $ScriptBlockAst.FindAll({ $args[0] -is [FunctionDefinitionAst] -and !$args[0].IsFilter -and !$args[0].IsWorkflow }, $true) | Where-Object {
        $_.Parent -is [NamedBlockAst] -and $_.Parent.Parent -eq $ScriptBlockAst
    }
}

function Measure-MFContractCmdletBinding
{
    <#
        .SYNOPSIS
            A function without [CmdletBinding()].

        .DESCRIPTION
            [CmdletBinding()] makes a function work like a cmdlet: -Verbose, -ErrorAction, -WhatIf when it supports
            it, and the other common parameters, so a caller can control it the way they control any command. Without
            it, -Verbose is an error, and the function's Write-Verbose messages can't be turned on for it alone. Only a
            file's own functions are checked, not filters, nested functions or class methods.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst]$ScriptBlockAst
    )
    process{
        #Called for every script block in a file. Only the file's top level is searched, so nothing is reported twice
        if($null -ne $ScriptBlockAst.Parent){ return }
        foreach($function in (Get-MFContractFunction -ScriptBlockAst $ScriptBlockAst))
        {
            $paramBlock = $function.Body.ParamBlock
            $bound = $paramBlock -and @($paramBlock.Attributes | Where-Object { $_.TypeName.Name -in 'CmdletBinding','System.Management.Automation.CmdletBinding','CmdletBindingAttribute' }).Count -gt 0
            if($bound){ continue }
            $how = if($function.Parameters){ 'Move its parameters into a param() block, and put [CmdletBinding()] above it' }else{ 'Add [CmdletBinding()] above its param() block' }
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "'$($function.Name)' has no [CmdletBinding()], so it doesn't take -Verbose, -ErrorAction and the other common parameters every cmdlet does. $how"
                Extent   = $function.Extent
                RuleName = 'Measure-MFContractCmdletBinding'
                Severity = 'Warning'
            }
        }
    }
}

function Measure-MFContractPipelineProcess
{
    <#
        .SYNOPSIS
            A function that takes pipeline input but has no process block.

        .DESCRIPTION
            Code outside a process block runs once, after the whole pipeline, so a parameter that takes ValueFromPipeline
            or ValueFromPipelineByPropertyName only ever holds the last item piped: 1,2,3 | Get-Thing handles 3. The
            process block runs once for each item. Every function under source is checked, nested ones included.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst]$ScriptBlockAst
    )
    process{
        if($null -ne $ScriptBlockAst.Parent){ return }
        foreach($function in $ScriptBlockAst.FindAll({ $args[0] -is [FunctionDefinitionAst] -and !$args[0].IsFilter }, $true))
        {
            if($function.Body.ProcessBlock){ continue }
            $parameters = @(if($function.Body.ParamBlock){ $function.Body.ParamBlock.Parameters }else{ $function.Parameters })
            $piped = @($parameters | Where-Object { $_ } | Where-Object {
                @($_.Attributes | Where-Object {
                    $_ -is [AttributeAst] -and $_.TypeName.Name -eq 'Parameter' -and @($_.NamedArguments | Where-Object {
                        $_.ArgumentName -in 'ValueFromPipeline','ValueFromPipelineByPropertyName' -and ($_.ExpressionOmitted -or "$($_.Argument)" -ne '$false')
                    }).Count -gt 0
                }).Count -gt 0
            })
            if($piped.Count -lt 1){ continue }
            $names = ($piped | ForEach-Object { "-$($_.Name.VariablePath.UserPath)" }) -join ', '
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "'$($function.Name)' takes $names from the pipeline, but has no process block, so it only handles the last item piped to it. Put the code that handles each item in a process{} block"
                Extent   = $function.Extent
                RuleName = 'Measure-MFContractPipelineProcess'
                Severity = 'Warning'
            }
        }
    }
}
Export-ModuleMember -Function Measure-*
