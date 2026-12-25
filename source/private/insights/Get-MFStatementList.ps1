function Get-MFStatementList
{

    <#
        .SYNOPSIS
            Give the statements of a function in the order they're written, block by block, numbered to compare with others.

        .DESCRIPTION
            Each list is the statements of one block, such as an if's or a loop's, so a run of them could be moved out
            together. A statement on its own, such as the value of a field, is a list of one.

            Messages from Write-Verbose and Write-Debug are left out, as they differ between copies and aren't worth moving.

        .EXAMPLE
            Get-MFStatementList -Function $function -Id $ids

            #### DESCRIPTION
            Gives the lists of a function from Get-MFSourceFunction, and adds the parts not seen before to $ids.

        .OUTPUTS
            [PSCustomObject] - for each list, Function, the one given, and Statements, each with its Node, and its Number,
            Size and Names from Get-MFCodeNumber

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The function, from Get-MFSourceFunction
        [Parameter(Mandatory, ValueFromPipeline)]
        [PSCustomObject]$Function,
        #The number of each part found so far. Give the same hashtable for every function, empty at first
        [Parameter(Mandatory)]
        [hashtable]$Id
    )
    begin{
        $isMessage = { param($Node) $Node -is [Management.Automation.Language.PipelineAst] -and $Node.PipelineElements[0] -is [Management.Automation.Language.CommandAst] -and $Node.PipelineElements[0].GetCommandName() -in 'Write-Verbose', 'Write-Debug' }
    }
    process{
        $body = $Function.Ast.Body
        foreach($block in $body.BeginBlock, $body.ProcessBlock, $body.EndBlock)
        {
            if(!$block){ continue }
            Write-Verbose "Reading the statements of $($Function.Name)"
            $code = Get-MFCodeNumber -Block $block -Id $Id
            $lists = [ordered]@{}
            for($i = 0; $i -lt $code.Nodes.Count; $i++)
            {
                $node = $code.Nodes[$i]
                #A command is part of its pipeline, which is the statement
                if($node -isnot [Management.Automation.Language.StatementAst] -or $node -is [Management.Automation.Language.CommandBaseAst] -or (& $isMessage $node)){ continue }
                $inBlock = $node.Parent -is [Management.Automation.Language.StatementBlockAst] -or $node.Parent -is [Management.Automation.Language.NamedBlockAst]
                $owner = if($inBlock){ $node.Parent }else{ $node }
                if(!$lists.Contains($owner)){ $lists[$owner] = [Collections.Generic.List[object]]::new() }
                $lists[$owner].Add([PSCustomObject]@{ Node = $node; Number = $code.Numbers[$i]; Size = $code.Sizes[$i]; Names = $code.Names[$i] })
            }
            foreach($list in $lists.Values){ [PSCustomObject]@{ Function = $Function; Statements = @($list | Sort-Object -Property { $_.Node.Extent.StartOffset }) } }
        }
    }
}