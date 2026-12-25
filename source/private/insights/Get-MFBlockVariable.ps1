function Get-MFBlockVariable
{

    <#
        .SYNOPSIS
            Say which variables a block of code needs from the code around it, and which it gives back, for moving it out.

        .DESCRIPTION
            A block moved into a function needs a parameter for each variable it reads that was set outside it, and has to
            return each one it sets that the rest of the function reads.

            Automatic variables that are the same everywhere, such as $true and $_, aren't listed, and nor are script and global
            ones. $PSBoundParameters and $PSCmdlet are, as a new function has its own.

        .EXAMPLE
            Get-MFBlockVariable -Statement $statements -Function $ast

            #### DESCRIPTION
            Gives what the statements, which are part of $ast, need and give.

        .OUTPUTS
            [PSCustomObject] - Needs and Gives, each a list of variable names, without the $

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The statements of the block, one after the other, from the PowerShell parser
        [Parameter(Mandatory)]
        [Management.Automation.Language.StatementAst[]]$Statement,
        #The function they're in, from the PowerShell parser
        [Parameter(Mandatory)]
        [Management.Automation.Language.FunctionDefinitionAst]$Function
    )
    begin{
        $everywhere = '_', 'PSItem', 'true', 'false', 'null', 'Matches', 'Error', 'LASTEXITCODE', 'PWD', 'HOME', 'PSVersionTable', 'IsWindows', 'IsLinux', 'IsMacOS'
        $isVariable = { $args[0] -is [Management.Automation.Language.VariableExpressionAst] }
    }
    process{
        $start = $Statement[0].Extent.StartOffset
        $end = $Statement[-1].Extent.EndOffset
        Write-Verbose "Reading the variables of $($Statement.Count) statements of $($Function.Name)"
        $set = @($Statement | Get-MFAssignedVariable)
        $reads = @($Statement | ForEach-Object { $_.FindAll($isVariable, $true) } | Where-Object { $_.VariablePath.IsUnqualified -and $_ -notin $set.Node })
        $needs = $reads | Where-Object { $read = $_; !($set | Where-Object { $_.Name -eq $read.VariablePath.UserPath -and $_.From -le $read.Extent.StartOffset }) }
        $setAround = @($Function | Get-MFAssignedVariable)
        $readAround = @($Function.Body.FindAll($isVariable, $true) | Where-Object { ($_.Extent.EndOffset -le $start -or $_.Extent.StartOffset -ge $end) -and $_ -notin $setAround.Node })
        $sort = { param([string[]]$Variable) ,@($Variable | Where-Object { $_ -and $_ -notin $everywhere } | Sort-Object -Unique) }
        [PSCustomObject]@{
            Needs = & $sort @($needs.VariablePath.UserPath)
            Gives = & $sort @($set | Where-Object { !$_.Inner -and $_.Name -in $readAround.VariablePath.UserPath } | ForEach-Object Name)
        }
    }
}