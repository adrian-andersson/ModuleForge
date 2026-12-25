function Get-MFFunctionTerm
{

    <#
        .SYNOPSIS
            Read what each function in a file does, as counted terms and words, for Find-MFSimilarFunction to compare and search.

        .DESCRIPTION
            Reads the file without running it. A function's terms are the commands it calls, their parameters, the members
            and types it uses, the words in its strings, and the words of its noun, synopsis and description. Variable names
            are left out, as two people writing the same thing choose different ones.

            Its words, for searching, are only those of its name, synopsis and description, short ones included.

        .EXAMPLE
            Get-MFFunctionTerm -Path ./source/private/Get-Thing.ps1 -Source Private

            #### DESCRIPTION
            Reads Get-Thing, and gives its name, file, line, summary, parameters, the commands it calls, its terms with their
            counts, and its words with their weights.

        .OUTPUTS
            [PSCustomObject] - Name, Source, Path, Line, Summary, Parameters, one line each, Calls, a set of command names,
            Terms, a hashtable of counts, Words, a hashtable of weights, and Pieces, a set of numbers, empty without -PieceId

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The function's file, as a full path
        [Parameter(Mandatory)]
        [string]$Path,
        #Where the function is, Public or Private, for the result
        [Parameter(Mandatory)]
        [ValidateSet('Public', 'Private')]
        [string]$Source,
        #Read the structure of the code too, for Measure-MFFunctionOverlap, numbering its pieces with this. Give the same
        #hashtable for every file in the module, empty at first
        [Parameter()]
        [hashtable]$PieceId
    )
    begin{
        #In a search, a word in the name or synopsis says more about what a function does than one in its description
        $nameWeight = 3
    }
    process{
        Write-Verbose "Reading the functions in $Path"
        $tokens = $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
        foreach($function in $ast.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -and $args[0].Parent -isnot [Management.Automation.Language.FunctionMemberAst] }, $false))
        {
            Write-Verbose "Reading $($function.Name)"
            $nodes = @($function.Body.FindAll({ $true }, $true))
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
            $help = $function.GetHelpContent()
            $summary = "$($help.Synopsis)".Trim()
            foreach($word in Get-MFSearchWord -Text ($function.Name -split '-', 2)[-1], $summary, "$($help.Description)"){ $terms["help:$word"] = 1 + [int]$terms["help:$word"] }
            $pieces = [Collections.Generic.HashSet[int]]::new()
            if($null -ne $PieceId){ $pieces.UnionWith([int[]]@(Get-MFFunctionPiece -Function $function -Id $PieceId)) }
            $words = @{}
            foreach($word in Get-MFSearchWord -Text $function.Name, $summary -ForSearch){ $words[$word] = $nameWeight + [int]$words[$word] }
            foreach($word in Get-MFSearchWord -Text "$($help.Description)" -ForSearch){ $words[$word] = 1 + [int]$words[$word] }
            [PSCustomObject]@{
                Name = $function.Name
                Source = $Source
                Path = $Path
                Line = $function.Extent.StartLineNumber
                Summary = $summary
                Parameters = @(Get-MFFunctionParameter -Function $function)
                Calls = $calls
                Terms = $terms
                Words = $words
                Pieces = $pieces
            }
        }
    }
}