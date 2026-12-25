function Get-MFCodeNumber
{

    <#
        .SYNOPSIS
            Number every part of a block of code, so that two parts with the same number have the same structure.

        .DESCRIPTION
            Every statement, expression and block is a part, made of the parts inside it. Two are the same when they run the
            same commands, parameters, operators, members and types in the same shape. Variable names and values are left
            out, so a copy with its names changed is still a copy.

            The numbers are kept in -Id, which everything to be compared has to share.

        .EXAMPLE
            Get-MFCodeNumber -Block $function.Body.EndBlock -Id $ids

            #### DESCRIPTION
            Numbers the code in a function's end block, and adds the parts not seen before to $ids.

        .OUTPUTS
            [PSCustomObject] - four lists in the same order: Nodes, the parts from the PowerShell parser, Numbers, Sizes, how
            many parts each is made of, itself included, and Names, how many of those are a command, parameter, operator,
            member or type

        .NOTES
            Author: Adrian Andersson
            The idea is from the --similarity option of jscpd, https://github.com/kucherenko/jscpd. The code isn't
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The code, from the PowerShell parser
        [Parameter(Mandatory)]
        [Management.Automation.Language.Ast]$Block,
        #The number of each part found so far. A plain hashtable, as any other kind is copied rather than added to
        [Parameter(Mandatory)]
        [hashtable]$Id
    )
    begin{
        #The property that says what each kind of part does, which is kept. Other kinds are only their kind
        $says = @{ CommandAst = 'CommandElements'; CommandParameterAst = 'ParameterName'; BinaryExpressionAst = 'Operator'; UnaryExpressionAst = 'TokenKind'; AssignmentStatementAst = 'Operator'; TypeExpressionAst = 'TypeName'; MemberExpressionAst = 'Member'; InvokeMemberExpressionAst = 'Member' }
        #Values are all alike, a number or a string
        $alike = @{ StringConstantExpressionAst = 'value'; ConstantExpressionAst = 'value'; ExpandableStringExpressionAst = 'value' }
    }
    process{
        $nodes = @($Block.FindAll({ $true }, $true))
        Write-Verbose "Numbering $($nodes.Count) parts, with $($Id.Count) known"
        $numbers = [int[]]::new($nodes.Count)
        $sizes = [int[]]::new($nodes.Count)
        $names = [int[]]::new($nodes.Count)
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
        $sizeInside = @{}
        $namesInside = @{}
        #FindAll gives a part before those inside it, so backwards reads what's inside first
        for($i = $nodes.Count - 1; $i -ge 0; $i--)
        {
            $node = $nodes[$i]
            $text = "$($kinds[$i])($($inside[$node]))"
            if(!$Id[$text]){ $Id[$text] = $Id.Count + 1 }
            $numbers[$i] = $Id[$text]
            $sizes[$i] = 1 + $sizeInside[$node]
            $names[$i] = [int]!$kinds[$i].EndsWith(':') + $namesInside[$node]
            $inside[$node.Parent] += "$($Id[$text]),"
            $sizeInside[$node.Parent] += $sizes[$i]
            $namesInside[$node.Parent] += $names[$i]
        }
        [PSCustomObject]@{ Nodes = $nodes; Numbers = $numbers; Sizes = $sizes; Names = $names }
    }
}