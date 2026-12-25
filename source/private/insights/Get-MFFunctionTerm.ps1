function Get-MFFunctionTerm
{

    <#
        .SYNOPSIS
            Read what each function in a file does, as counted terms, for Find-MFSimilarFunction to compare.

        .DESCRIPTION
            Reads the file without running it. A function's terms are the commands it calls, their parameters, the members
            and types it uses, the words in its strings, and the words of its noun, synopsis and description. Variable names
            are left out, as two people writing the same thing choose different ones.

        .EXAMPLE
            Get-MFFunctionTerm -Path ./source/private/Get-Thing.ps1 -Source Private

            #### DESCRIPTION
            Reads Get-Thing, and gives its name, file, summary, the commands it calls, and its terms with their counts.

        .OUTPUTS
            [PSCustomObject] - Name, Source, Path, Summary, Calls, a set of command names, and Terms, a hashtable of counts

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
        [string]$Source
    )
    begin{
        #Words that say nothing about what a function does. Ones every function in the module has count for little anyway
        $commonWords = [Collections.Generic.HashSet[string]]::new([string[]]@('the','and','for','from','with','that','this','its','one','are','was','any','each','into','not','has','been','have','there','what','when','which','under','your','out','all','but','how','were','they','them','than','then','new','isn','aren','can','given'))
        #Each word of a text, Get-ThingName as three, in lower case, and without a plural or a verb's ending
        $readWords = {
            param([string]$Text)
            foreach($match in [regex]::Matches(($Text -creplace '([a-z0-9])([A-Z])', '$1 $2'), '[A-Za-z]{3,}'))
            {
                $word = $match.Value.ToLowerInvariant()
                if(!$commonWords.Contains($word)){ $word -replace '(ies)$', 'y' -replace '(?<=[a-z]{3})(ing|ed|es|s)$', '' }
            }
        }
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
            $found = foreach($node in $nodes)
            {
                switch($node.GetType().Name)
                {
                    'CommandParameterAst' { "parameter:-$($node.ParameterName)" }
                    { $_ -in 'MemberExpressionAst', 'InvokeMemberExpressionAst' } { if($node.Member -is [Management.Automation.Language.StringConstantExpressionAst]){ "member:.$($node.Member.Value)" } }
                    'TypeExpressionAst' { "type:[$($node.TypeName.Name)]" }
                    { $_ -in 'StringConstantExpressionAst', 'ExpandableStringExpressionAst' } { & $readWords $node.Value | ForEach-Object { "text:$_" } }
                }
            }
            $terms = @{}
            foreach($term in @($names.ForEach({ "command:$_" })) + @($found)){ $key = "$term".ToLowerInvariant(); $terms[$key] = 1 + [int]$terms[$key] }
            $help = $function.GetHelpContent()
            $summary = "$($help.Synopsis)".Trim()
            foreach($word in & $readWords "$(($function.Name -split '-', 2)[-1]) $summary $($help.Description)"){ $terms["help:$word"] = 1 + [int]$terms["help:$word"] }
            [PSCustomObject]@{ Name = $function.Name; Source = $Source; Path = $Path; Summary = $summary; Calls = $calls; Terms = $terms }
        }
    }
}