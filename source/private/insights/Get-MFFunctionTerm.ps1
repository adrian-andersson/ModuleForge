function Get-MFFunctionTerm
{

    <#
        .SYNOPSIS
            Read what a function does, as counted terms and words, for Find-MFSimilarFunction to compare and search.

        .DESCRIPTION
            A function's terms are the commands it calls, their parameters, the members
            and types it uses, the words in its strings, and the words of its noun, synopsis and description. Variable names
            are left out, as two people writing the same thing choose different ones.

            Its words, for searching, are only those of its name, synopsis and description, short ones included.

        .EXAMPLE
            Get-MFSourceFunction -Root $root | Get-MFFunctionTerm

            #### DESCRIPTION
            Reads each function of a project, and gives its name, file, line, summary, parameters, the commands it calls, its terms with their
            counts, and its words with their weights.

        .OUTPUTS
            [PSCustomObject] - Name, Source, File, Line, Summary, Parameters, one line each, Calls, a set of command names,
            Terms, a hashtable of counts, Words, a hashtable of weights, and Pieces, a set of numbers, empty without -PieceId

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The function, from Get-MFSourceFunction
        [Parameter(Mandatory, ValueFromPipeline)]
        [PSCustomObject]$Function,
        #Read the structure of the code too, for Measure-MFFunctionOverlap, numbering its pieces with this. Give the same
        #hashtable for every function in the module, empty at first
        [Parameter()]
        [hashtable]$PieceId
    )
    begin{
        #In a search, a word in the name or synopsis says more about what a function does than one in its description
        $nameWeight = 3
    }
    process{
        $ast = $Function.Ast
        Write-Verbose "Reading $($ast.Name)"
        $nodes = @($ast.Body.FindAll({ $true }, $true))
        #A command run from a variable has no name to read
        $names = @($nodes.Where({ $_ -is [Management.Automation.Language.CommandAst] }).ForEach({ $_.GetCommandName() }).Where({ $_ }))
        $calls = [Collections.Generic.HashSet[string]]::new([string[]]$names, [StringComparer]::OrdinalIgnoreCase)
        $texts = [Collections.Generic.List[string]]::new()
        $found = foreach($node in $nodes)
        {
            switch($node.GetType().Name)
            {
                'CommandParameterAst' { "parameter:-$($node.ParameterName)" }
                { $_ -in 'MemberExpressionAst', 'InvokeMemberExpressionAst' } { if($node.Member -is [Management.Automation.Language.StringConstantExpressionAst]){ "member:.$($node.Member.Value)" } }
                'TypeExpressionAst' { "type:[$($node.TypeName.Name)]" }
                { $_ -in 'StringConstantExpressionAst', 'ExpandableStringExpressionAst' } { $texts.Add($node.Value) }
            }
        }
        $terms = @{}
        foreach($term in @($names.ForEach({ "command:$_" })) + @($found) + @((Get-MFSearchWord -Text $texts).ForEach({ "text:$_" }))){ $key = "$term".ToLowerInvariant(); $terms[$key] = 1 + [int]$terms[$key] }
        $help = $ast.GetHelpContent()
        $summary = "$($help.Synopsis)".Trim()
        foreach($word in Get-MFSearchWord -Text ($ast.Name -split '-', 2)[-1], $summary, "$($help.Description)"){ $terms["help:$word"] = 1 + [int]$terms["help:$word"] }
        $pieces = [Collections.Generic.HashSet[int]]::new()
        if($null -ne $PieceId){ $pieces.UnionWith([int[]]@(Get-MFFunctionPiece -Function $ast -Id $PieceId)) }
        $words = @{}
        foreach($word in Get-MFSearchWord -Text $ast.Name, $summary -ForSearch){ $words[$word] = $nameWeight + [int]$words[$word] }
        foreach($word in Get-MFSearchWord -Text "$($help.Description)" -ForSearch){ $words[$word] = 1 + [int]$words[$word] }
        [PSCustomObject]@{
            Name = $ast.Name
            Source = $Function.Source
            File = $Function.File
            Line = $Function.Line
            Summary = $summary
            Parameters = @(Get-MFFunctionParameter -Function $ast)
            Calls = $calls
            Terms = $terms
            Words = $words
            Pieces = $pieces
        }
    }
}