function Get-MFFunctionPiece
{

    <#
        .SYNOPSIS
            Break a function's code into its nested pieces, as a set of numbers, so two functions can be compared by structure.

        .DESCRIPTION
            Every statement, expression and block is a piece, made of the pieces inside it. Two pieces are the same when they
            run the same commands, parameters, operators, members and types in the same shape. Variable names and values are
            left out, so a copy with its names changed is still a copy.

            Each distinct piece has one number, kept in -Id, which every function to be compared has to share.

            The param and begin blocks aren't read, as they're much the same in every function.

        .EXAMPLE
            Get-MFFunctionPiece -Function $ast -Id $ids

            #### DESCRIPTION
            Gives the pieces of a function the PowerShell parser has read, and adds the new ones to $ids.

        .OUTPUTS
            [int] - the number of each distinct piece

        .NOTES
            Author: Adrian Andersson
            The idea is from the --similarity option of jscpd, https://github.com/kucherenko/jscpd. The code isn't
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
        #The property that says what each kind of piece does, which is kept. Other kinds are only their kind
        $says = @{ CommandAst = 'CommandElements'; CommandParameterAst = 'ParameterName'; BinaryExpressionAst = 'Operator'; UnaryExpressionAst = 'TokenKind'; AssignmentStatementAst = 'Operator'; TypeExpressionAst = 'TypeName'; MemberExpressionAst = 'Member'; InvokeMemberExpressionAst = 'Member' }
        #Values are all alike, a number or a string
        $alike = @{ StringConstantExpressionAst = 'value'; ConstantExpressionAst = 'value'; ExpandableStringExpressionAst = 'value' }
    }
    process{
        $pieces = [Collections.Generic.HashSet[int]]::new()
        foreach($block in $Function.Body.ProcessBlock, $Function.Body.EndBlock)
        {
            if(!$block){ continue }
            $nodes = @($block.FindAll({ $true }, $true))
            Write-Verbose "Reading $($nodes.Count) parts of $($Function.Name)"
            $kinds = @(foreach($node in $nodes)
            {
                $type = $node.GetType().Name
                #The first of a command's elements is its name. A name that comes from a variable has no Value
                $named = if($says[$type]){ @($node.($says[$type]))[0] }
                if($named -is [Management.Automation.Language.Ast]){ $named = $named.Value }
                "$($alike[$type] ?? $type):$named"
            })
            #Plain hashtables, as a typed dictionary's methods take seven times as long here, and this runs for every part of
            #every function. They ignore case too, as PowerShell does
            $inside = @{}
            $sizes = @{}
            #FindAll gives a piece before those inside it, so backwards reads what's inside first
            for($i = $nodes.Count - 1; $i -ge 0; $i--)
            {
                $node = $nodes[$i]
                $text = $kinds[$i]
                $size = 1
                if($inside[$node])
                {
                    $text += "($($inside[$node]))"
                    $size += $sizes[$node]
                }
                if(!$Id[$text]){ $Id[$text] = $Id.Count + 1 }
                if($size -ge $smallestPiece){ $null = $pieces.Add($Id[$text]) }
                $inside[$node.Parent] += "$($Id[$text]),"
                $sizes[$node.Parent] += $size
            }
        }
        [int[]]$pieces
    }
}