using namespace System.Management.Automation.Language

#Functions that have grown past the point where they're easy to follow. No size or depth is where code turns wrong:
#these thresholds come from measuring real projects, where most functions sit well below them, and a finding is a
#prompt to check whether a function does more than one job, not a limit. What makes a change risky is state shared
#across many steps, which length and depth stand in for. Thresholds are fixed for now

#Lines of logic: not help, comments, the param block, blank lines or lines holding only braces or brackets
$script:MFComplexityMaxLines = 150
#ifs, loops, switches and trys inside each other. An elseif or a catch doesn't add a level
$script:MFComplexityMaxDepth = 4
$script:MFComplexityNestTypes = @([IfStatementAst], [LoopStatementAst], [SwitchStatementAst], [TryStatementAst])

function Get-MFComplexityFunction
{
    #The functions and class methods to measure: each one not inside another function, as an outer function's
    #size includes what's nested in it. Returns the function, and its name as a finding gives it
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][ScriptBlockAst]$ScriptBlockAst)
    foreach($function in $ScriptBlockAst.FindAll({ $args[0] -is [FunctionDefinitionAst] }, $true))
    {
        $member = if($function.Parent -is [FunctionMemberAst]){ $function.Parent }
        $parent = if($member){ $member.Parent }else{ $function.Parent }
        $nested = $false
        while($parent)
        {
            if($parent -is [FunctionDefinitionAst]){ $nested = $true; break }
            $parent = $parent.Parent
        }
        if($nested){ continue }
        [pscustomobject]@{
            Function = $function
            Name     = if($member){ "$($member.Parent.Name)::$($member.Name)" }else{ $function.Name }
        }
    }
}

function Measure-MFComplexityLength
{
    <#
        .SYNOPSIS
            A function or class method with more than 150 lines of logic. Check whether it does more than one job.

        .DESCRIPTION
            Counts the lines that hold code: not comment-based help or other comments, the param block, blank lines,
            lines holding only braces or brackets, or the lines inside a here-string. 150 lines of logic is well past
            where most functions sit: measured over 96 functions in four projects, half had 30 or fewer, and nine in
            ten had 85 or fewer.

            Length itself isn't the problem. A long function usually does several jobs one after another, sharing
            variables between them, so a change to one step can break another, and each step can only be tested
            through the whole. Moving each step to a private helper, in its own file with its own tests, makes each
            one readable and testable alone.

            If it is one job that's simply long, keep it, and say why:
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFComplexityLength', '', Justification = 'Why')]
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst]$ScriptBlockAst
    )
    process{
        #Called for every script block in a file. Only the file's top level is checked, so nothing is reported twice
        if($null -ne $ScriptBlockAst.Parent){ return }

        #A line holds logic if a token other than these starts on it. Only a token's first line counts, so the
        #lines inside a here-string or a block comment don't
        $notLogic = [TokenKind[]]('Comment','NewLine','LineContinuation','EndOfInput','LCurly','RCurly','LParen','RParen','LBracket','RBracket','AtCurly','AtParen','DollarParen','Semi')
        $tokens = $null
        $null = [Parser]::ParseInput($ScriptBlockAst.Extent.Text, [ref]$tokens, [ref]$null)
        $offset = $ScriptBlockAst.Extent.StartLineNumber - 1
        $logicLines = [System.Collections.Generic.HashSet[int]]::new()
        foreach($token in $tokens)
        {
            if($token.Kind -notin $notLogic){ $null = $logicLines.Add($token.Extent.StartLineNumber + $offset) }
        }
        #A param block's lines are the function's interface, not its logic, nested functions' included
        $paramLines = [System.Collections.Generic.HashSet[int]]::new()
        foreach($paramBlock in $ScriptBlockAst.FindAll({ $args[0] -is [ParamBlockAst] }, $true))
        {
            foreach($line in $paramBlock.Extent.StartLineNumber..$paramBlock.Extent.EndLineNumber){ $null = $paramLines.Add($line) }
        }

        foreach($item in Get-MFComplexityFunction -ScriptBlockAst $ScriptBlockAst)
        {
            $extent = $item.Function.Body.Extent
            $count = 0
            foreach($line in $extent.StartLineNumber..$extent.EndLineNumber)
            {
                if($logicLines.Contains($line) -and !$paramLines.Contains($line)){ $count++ }
            }
            if($count -le $script:MFComplexityMaxLines){ continue }

            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "'$($item.Name)' has $count lines of logic, more than $($script:MFComplexityMaxLines), not counting help, comments, its param block or lines holding only braces. A function this long often does several jobs that share variables, so a change to one step can break another, and each step can only be tested through the whole. Check whether its steps could be private helpers, each with its own tests. If it is one job, suppress this with a Justification saying so"
                Extent   = $item.Function.Extent
                RuleName = 'Measure-MFComplexityLength'
                Severity = 'Information'
            }
        }
    }
}

function Measure-MFComplexityNesting
{
    <#
        .SYNOPSIS
            Code nested more than 4 deep in ifs, loops, switches and trys. Flatten it, or move the inner part out.

        .DESCRIPTION
            Counts how deep ifs, loops (foreach, for, while, do), switches and trys sit inside each other in a
            function or class method. An elseif, an else or a catch is part of the statement it belongs to, so it
            doesn't add a level. Script blocks, such as one passed to ForEach-Object, don't add a level either, but
            the statements inside them do.

            Each level adds a condition to keep in mind to understand the line in the middle, and a test for each
            way to reach it. A function deeper than 4 is reported once, at its deepest statement.

            Code this deep can usually be flattened: return, continue or break early on the case that's
            handled, instead of wrapping the rest in an else, or filter a collection before the loop instead of
            testing each item inside it. Or move the inner part to a private helper, with its own tests.

            To keep it on purpose, add this to the function:
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFComplexityNesting', '', Justification = 'Why')]
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst]$ScriptBlockAst
    )
    process{
        #Called for every script block in a file. Only the file's top level is checked, so nothing is reported twice
        if($null -ne $ScriptBlockAst.Parent){ return }

        $isNest = {
            param($ast)
            foreach($type in $script:MFComplexityNestTypes){ if($ast -is $type){ return $true } }
            $false
        }
        foreach($item in Get-MFComplexityFunction -ScriptBlockAst $ScriptBlockAst)
        {
            $body = $item.Function.Body
            $deepest = $null
            $maxDepth = 0
            foreach($statement in $body.FindAll({ & $isNest $args[0] }, $true))
            {
                $depth = 1
                $parent = $statement.Parent
                while($parent -and $parent -ne $body)
                {
                    if(& $isNest $parent){ $depth++ }
                    $parent = $parent.Parent
                }
                if($depth -gt $maxDepth){ $maxDepth = $depth; $deepest = $statement }
            }
            if($maxDepth -le $script:MFComplexityMaxDepth){ continue }

            #Point at the deepest statement's first line, not the whole of it
            $firstLine = $deepest.Extent.Text -split '\r?\n' | Select-Object -First 1
            $extent = [ScriptExtent]::new(
                [ScriptPosition]::new($deepest.Extent.File, $deepest.Extent.StartLineNumber, $deepest.Extent.StartColumnNumber, $deepest.Extent.StartScriptPosition.Line),
                [ScriptPosition]::new($deepest.Extent.File, $deepest.Extent.StartLineNumber, $deepest.Extent.StartColumnNumber + $firstLine.Length, $deepest.Extent.StartScriptPosition.Line)
            )
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "'$($item.Name)' nests $maxDepth deep here, more than $($script:MFComplexityMaxDepth), in ifs, loops, switches and trys. Each level is another condition to keep in mind to follow this line, and another path to test. Returning or continuing early on the case that's handled, or filtering before the loop, usually flattens it, or move the inner part to a private helper with its own tests"
                Extent   = $extent
                RuleName = 'Measure-MFComplexityNesting'
                Severity = 'Information'
            }
        }
    }
}
Export-ModuleMember -Function Measure-*
