function Get-MFFunctionPiece
{

    <#
        .SYNOPSIS
            Break a function's code into its nested pieces, as a set of numbers, so two functions can be compared by structure.

        .DESCRIPTION
            Every statement, expression and block is a piece, numbered by Get-MFCodeNumber, so two functions share a piece
            when they do the same thing in the same way, whatever their variables and values.

            The param and begin blocks aren't read, as they're much the same in every function.

        .EXAMPLE
            Get-MFFunctionPiece -Function $ast -Id $ids

            #### DESCRIPTION
            Gives the pieces of a function the PowerShell parser has read, and adds the new ones to $ids.

        .OUTPUTS
            [int] - the number of each distinct piece

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([int[]])]
    PARAM(
        #The function, from the PowerShell parser
        [Parameter(Mandatory)]
        [Management.Automation.Language.FunctionDefinitionAst]$Function,
        #The number of each piece found so far. Give the same one for every function in the module
        [Parameter(Mandatory)]
        [hashtable]$Id
    )
    begin{
        #In parts of the syntax tree. Smaller pieces, such as $a.Count, are in everything
        $smallestPiece = 4
    }
    process{
        $pieces = [Collections.Generic.HashSet[int]]::new()
        foreach($block in $Function.Body.ProcessBlock, $Function.Body.EndBlock)
        {
            if(!$block){ continue }
            $code = Get-MFCodeNumber -Block $block -Id $Id
            for($i = 0; $i -lt $code.Numbers.Count; $i++){ if($code.Sizes[$i] -ge $smallestPiece){ $null = $pieces.Add($code.Numbers[$i]) } }
        }
        Write-Verbose "$($Function.Name) has $($pieces.Count) distinct pieces"
        [int[]]$pieces
    }
}