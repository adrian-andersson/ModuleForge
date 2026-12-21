using namespace System.Management.Automation.Language

#Methods that return a value, by the collection they're on. Called as a statement of their own, the value becomes output.
#List and ArrayList differ: ArrayList.Add returns the new index, List.Add returns nothing, but List.Remove returns whether it removed
$script:MFReturningMethod = @{
    ArrayList     = @('Add')
    List          = @('Remove')
    HashSet       = @('Add','Remove')
    SortedSet     = @('Add','Remove')
    Dictionary    = @('Remove','TryAdd')
    StringBuilder = @('Append','AppendLine','AppendFormat','AppendJoin','Insert','Remove','Replace','Clear')
}
#The collection a type name is, from its last part, such as System.Collections.Generic.List[string]
$script:MFCollectionName = '(?i)(?:^|[.\[])(?<kind>ArrayList|List|HashSet|SortedSet|Dictionary|StringBuilder)(?:\[|`|$)'
#Commands that run a script block once per item, by every name they're called
$script:MFPerItem = @{
    'ForEach-Object' = 'ForEach-Object'; '%' = 'ForEach-Object'; 'foreach' = 'ForEach-Object'
    'Where-Object' = 'Where-Object'; '?' = 'Where-Object'; 'where' = 'Where-Object'
}

function Get-MFPitfallScope
{
    #The function a node is in, or the file, for variables: a variable set in one function isn't the one read in another
    [CmdletBinding()]
    PARAM([Ast]$Ast)
    $parent = $Ast.Parent
    while($parent -and $parent -isnot [FunctionDefinitionAst] -and $null -ne $parent.Parent){ $parent = $parent.Parent }
    $parent
}

function Get-MFPitfallCollectionKind
{
    #Which collection an expression makes: [Type]::new(), a cast, New-Object, or a method that returns the StringBuilder
    [CmdletBinding()]
    PARAM([Ast]$Ast, [hashtable]$Known = @{})
    if($Ast -is [CommandExpressionAst]){ $Ast = $Ast.Expression }
    if($Ast -is [PipelineAst] -and $Ast.PipelineElements.Count -eq 1){ $Ast = $Ast.PipelineElements[0] }
    if($Ast -is [CommandExpressionAst]){ $Ast = $Ast.Expression }
    $typeName = $null
    if($Ast -is [InvokeMemberExpressionAst] -and $Ast.Static -and $Ast.Expression -is [TypeExpressionAst] -and "$($Ast.Member.Value)" -eq 'new')
    {
        $typeName = $Ast.Expression.TypeName.FullName
    }
    elseif($Ast -is [ConvertExpressionAst])
    {
        $typeName = $Ast.Type.TypeName.FullName
    }
    elseif($Ast -is [CommandAst] -and $Ast.GetCommandName() -eq 'New-Object')
    {
        $elements = @($Ast.CommandElements | Select-Object -Skip 1)
        for($index = 0; $index -lt $elements.Count; $index++)
        {
            $element = $elements[$index]
            if($element -is [CommandParameterAst])
            {
                if($element.ParameterName -like 'T*' -and $index + 1 -lt $elements.Count){ $typeName = "$($elements[$index + 1].Extent.Text)".Trim('''"'); break }
                $index++
                continue
            }
            $typeName = "$($element.Extent.Text)".Trim('''"')
            break
        }
    }
    elseif($Ast -is [InvokeMemberExpressionAst] -and !$Ast.Static)
    {
        #A chained call, such as $builder.Append('a').Append('b'), is still the StringBuilder
        $inner = Get-MFPitfallCollectionKind -Ast $Ast.Expression -Known $Known
        if($inner -eq 'StringBuilder' -and "$($Ast.Member.Value)" -in $script:MFReturningMethod.StringBuilder){ return 'StringBuilder' }
    }
    elseif($Ast -is [VariableExpressionAst])
    {
        return $Known["$($Ast.VariablePath.UserPath)"]
    }
    if($typeName -and $typeName -match $script:MFCollectionName){ $Matches.kind }
}

function Measure-MFPitfallOutputLeak
{
    <#
        .SYNOPSIS
            A collection method whose return value becomes the function's output.

        .DESCRIPTION
            ArrayList.Add returns the new item's index, HashSet.Add and List.Remove return true or false, and
            StringBuilder.Append returns the StringBuilder. Called as a statement of its own, the value is output, so
            the function returns more than it means to: numbers, booleans or a StringBuilder before its real result.
            Only variables this rule can see the type of are checked: made with ::new(), a cast, New-Object, or a
            typed parameter. Class methods are left alone, as only their return value is output.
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

        #Each scope's variables that hold a collection, from what's assigned to them and their type
        $known = @{}
        $setKind = {
            param($Scope, [string]$Name, $Kind)
            if(!$Kind){ return }
            if(!$known.ContainsKey($Scope)){ $known[$Scope] = @{} }
            $known[$Scope][$Name] = $Kind
        }
        foreach($parameter in $ScriptBlockAst.FindAll({ $args[0] -is [ParameterAst] }, $true))
        {
            foreach($type in @($parameter.Attributes | Where-Object { $_ -is [TypeConstraintAst] }))
            {
                if($type.TypeName.FullName -match $script:MFCollectionName){ & $setKind (Get-MFPitfallScope -Ast $parameter) $parameter.Name.VariablePath.UserPath $Matches.kind }
            }
        }
        foreach($assignment in $ScriptBlockAst.FindAll({ $args[0] -is [AssignmentStatementAst] }, $true))
        {
            $scope = Get-MFPitfallScope -Ast $assignment
            $left = $assignment.Left
            if($left -is [ConvertExpressionAst] -and $left.Child -is [VariableExpressionAst])
            {
                if($left.Type.TypeName.FullName -match $script:MFCollectionName){ & $setKind $scope $left.Child.VariablePath.UserPath $Matches.kind }
            }
            elseif($left -is [VariableExpressionAst])
            {
                $scopeKnown = if($known.ContainsKey($scope)){ $known[$scope] }else{ @{} }
                & $setKind $scope $left.VariablePath.UserPath (Get-MFPitfallCollectionKind -Ast $assignment.Right -Known $scopeKnown)
            }
        }

        $calls = $ScriptBlockAst.FindAll({ $args[0] -is [InvokeMemberExpressionAst] -and !$args[0].Static }, $true)
        foreach($call in $calls)
        {
            #Only a call that's a statement on its own: nothing assigned, cast, piped or redirected
            $statement = $call.Parent
            if($statement -isnot [CommandExpressionAst] -or $statement.Redirections.Count -gt 0){ continue }
            $pipeline = $statement.Parent
            if($pipeline -isnot [PipelineAst] -or $pipeline.PipelineElements.Count -ne 1){ continue }
            if($pipeline.Parent -isnot [NamedBlockAst] -and $pipeline.Parent -isnot [StatementBlockAst]){ continue }
            #A class method only outputs what it returns. Its body is a function whose parent is the method
            $owner = $call.Parent
            while($owner -and $owner -isnot [FunctionDefinitionAst]){ $owner = $owner.Parent }
            if($owner -and $owner.Parent -is [FunctionMemberAst]){ continue }

            $scope = Get-MFPitfallScope -Ast $call
            $scopeKnown = if($known.ContainsKey($scope)){ $known[$scope] }else{ @{} }
            $kind = Get-MFPitfallCollectionKind -Ast $call.Expression -Known $scopeKnown
            $method = "$($call.Member.Value)"
            if(!$kind -or $method -notin $script:MFReturningMethod[$kind]){ continue }
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "$($call.Extent.Text) returns a value from $kind.$method, and as a statement of its own, that value is output, mixed into what the function returns. Put `$null = before it, or [void]"
                Extent   = $call.Extent
                RuleName = 'Measure-MFPitfallOutputLeak'
                Severity = 'Warning'
            }
        }
    }
}

function Get-MFPitfallPerItemBlock
{
    #The per-item command or method a script block is given to, such as ForEach-Object or .Where(), or nothing
    [CmdletBinding()]
    PARAM([ScriptBlockAst]$ScriptBlock)
    $expression = $ScriptBlock.Parent
    if($expression -isnot [ScriptBlockExpressionAst]){ return }
    $user = $expression.Parent
    if($user -is [CommandAst])
    {
        $name = "$($user.GetCommandName())"
        if($script:MFPerItem.ContainsKey($name)){ return $script:MFPerItem[$name] }
    }
    elseif($user -is [InvokeMemberExpressionAst] -and "$($user.Member.Value)" -in 'ForEach','Where')
    {
        return ".$($user.Member.Value)()"
    }
}

function Measure-MFPitfallPipelineBreak
{
    <#
        .SYNOPSIS
            break or continue in a ForEach-Object or Where-Object script block.

        .DESCRIPTION
            ForEach-Object's script block isn't a loop, so break and continue don't act on it. They act on the nearest
            loop around the whole pipeline, or, with none, stop the script or function that's running, with no error.
            A break or continue inside a loop or switch within the script block is fine, as is one with a label.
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
        $statements = $ScriptBlockAst.FindAll({ ($args[0] -is [BreakStatementAst] -or $args[0] -is [ContinueStatementAst]) -and !$args[0].Label }, $true)
        foreach($statement in $statements)
        {
            $parent = $statement.Parent
            $user = $null
            while($parent)
            {
                if($parent -is [LoopStatementAst] -or $parent -is [SwitchStatementAst] -or $parent -is [FunctionDefinitionAst]){ break }
                if($parent -is [ScriptBlockAst])
                {
                    $user = Get-MFPitfallPerItemBlock -ScriptBlock $parent
                    break
                }
                $parent = $parent.Parent
            }
            if(!$user){ continue }
            $keyword = if($statement -is [BreakStatementAst]){ 'break' }else{ 'continue' }
            $instead = if($keyword -eq 'continue'){ 'To move to the next item, use return' }else{ 'To stop early, use a foreach loop instead, where break works as expected' }
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "$keyword in a $user script block doesn't act on it: it acts on the nearest loop around the pipeline, or, with none, stops the whole script or function without an error. $instead"
                Extent   = $statement.Extent
                RuleName = 'Measure-MFPitfallPipelineBreak'
                Severity = 'Warning'
            }
        }
    }
}

function Measure-MFPitfallPipelineReturn
{
    <#
        .SYNOPSIS
            return with a value in a ForEach-Object script block.

        .DESCRIPTION
            return in ForEach-Object's script block ends that item, not the function: the value is output, and the next
            item runs. A bare return, to skip an item, is the usual way to do that, so only a return with a value is
            reported, where the function looks as if it returns early.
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
        foreach($statement in $ScriptBlockAst.FindAll({ $args[0] -is [ReturnStatementAst] -and $args[0].Pipeline }, $true))
        {
            $parent = $statement.Parent
            while($parent -and $parent -isnot [ScriptBlockAst]){ $parent = $parent.Parent }
            if(!$parent){ continue }
            $user = Get-MFPitfallPerItemBlock -ScriptBlock $parent
            if($user -notin 'ForEach-Object','.ForEach()'){ continue }
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "return in a $user script block ends only this item: its value is output, and the next item runs, so the function doesn't return here. To return from the function, use a foreach loop. To take only the first item, use Select-Object -First 1"
                Extent   = $statement.Extent
                RuleName = 'Measure-MFPitfallPipelineReturn'
                Severity = 'Information'
            }
        }
    }
}

function Get-MFPitfallLiteralClass
{
    #The [ ] classes in a -like or -match pattern that look like text meant literally: with a repeated character, which
    #a class never needs, or, in a wildcard, a space or #. An unclosed [ in a wildcard is returned too, as it can't match
    [CmdletBinding()]
    PARAM([string]$Pattern, [switch]$Regex)
    $escape = if($Regex){ '\' }else{ '`' }
    $index = 0
    while($index -lt $Pattern.Length)
    {
        $character = $Pattern[$index]
        if("$character" -eq $escape){ $index += 2; continue }
        if($character -ne '['){ $index++; continue }
        $close = -1
        $scan = $index + 1
        #A ] straight after [ or [^ is part of the class
        if($scan -lt $Pattern.Length -and $Regex -and $Pattern[$scan] -eq '^'){ $scan++ }
        if($scan -lt $Pattern.Length -and $Pattern[$scan] -eq ']'){ $scan++ }
        while($scan -lt $Pattern.Length)
        {
            if("$($Pattern[$scan])" -eq $escape){ $scan += 2; continue }
            if($Pattern[$scan] -eq ']'){ $close = $scan; break }
            $scan++
        }
        if($close -lt 0)
        {
            if(!$Regex){ $Pattern.Substring($index) }
            return
        }
        $class = $Pattern.Substring($index, $close - $index + 1)
        $content = $class.Substring(1, $class.Length - 2)
        #An escape is one character, however it's written, such as \u2753 or \p{L}, so it's left out with what it escapes
        $plain = if($Regex){ ($content -replace '\\(u[0-9A-Fa-f]{4}|x[0-9A-Fa-f]{2}|[pP]\{[^}]*\}|c.|.)', '') -replace '^\^', '' }else{ $content -replace '`.', '' }
        $letters = @($plain.ToCharArray() | Where-Object { $_ -ne '-' })
        $repeated = @($letters | Group-Object -CaseSensitive | Where-Object Count -gt 1).Count -gt 0
        $wildcardText = !$Regex -and $plain -match '[ #]'
        if($repeated -or $wildcardText){ $class }
        $index = $close + 1
    }
}

function Measure-MFPitfallWildcardBracket
{
    <#
        .SYNOPSIS
            Square brackets in a -like or -match pattern that look meant as text.

        .DESCRIPTION
            -like and -match read [ ] as a set of characters to match one of, so '*[ERROR]*' matches any text with an
            E, R or O in it, and '*[#12]*' any with a #, 1 or 2, not the text in the brackets. Only literal patterns are
            checked, and only brackets that look like text: with a repeated character, which a set never needs, or, in
            a wildcard, a space or #. An unclosed [ in a wildcard is reported too, as the pattern is then invalid.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst]$ScriptBlockAst
    )
    begin{
        $likeOperators = 'Ilike','Clike','Inotlike','Cnotlike'
        $matchOperators = 'Imatch','Cmatch','Inotmatch','Cnotmatch'
    }
    process{
        if($null -ne $ScriptBlockAst.Parent){ return }
        $comparisons = $ScriptBlockAst.FindAll({ $args[0] -is [BinaryExpressionAst] -and $args[0].Right -is [StringConstantExpressionAst] }, $true)
        foreach($comparison in $comparisons)
        {
            $operator = "$($comparison.Operator)"
            $regex = $operator -in $matchOperators
            if(!$regex -and $operator -notin $likeOperators){ continue }
            $pattern = $comparison.Right.Value
            foreach($class in @(Get-MFPitfallLiteralClass -Pattern $pattern -Regex:$regex))
            {
                $name = '-' + ($operator -replace '^[IC]', '').ToLower()
                $message = if(!$class.EndsWith(']'))
                {
                    "'$pattern' has a [ with no ], which $name can't read, so it fails. To match a [ as text, write ``["
                }
                elseif($regex)
                {
                    "'$pattern' has $class, which $name reads as any one of the characters in it, not that text. To match the text, escape the brackets as \[ and \], or use [regex]::Escape()"
                }
                else
                {
                    "'$pattern' has $class, which $name reads as any one of the characters in it, not that text. To match the text, escape the brackets as ``[ and ``], or use .Contains() or [WildcardPattern]::Escape()"
                }
                [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                    Message  = $message
                    Extent   = $comparison.Right.Extent
                    RuleName = 'Measure-MFPitfallWildcardBracket'
                    Severity = 'Warning'
                }
            }
        }
    }
}

function Measure-MFPitfallCountOnOutput
{
    <#
        .SYNOPSIS
            .Count on a command's output that isn't wrapped in @().

        .DESCRIPTION
            A command that returns one object returns the object, not a list of one, so .Count counts that object, such
            as a hashtable's keys, and with Set-StrictMode, one result or none fails, on Windows PowerShell 5.1 and
            PowerShell 7 alike. @() always makes a list. Reported for (Get-Thing).Count, and for $things.Count where
            every value given to $things in that function is a command's output.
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
        $isCommandOutput = {
            param($Statement)
            #New-Object always returns the one object it makes, so its .Count is the object's own
            $Statement -is [PipelineAst] -and $Statement.PipelineElements.Count -gt 0 -and $Statement.PipelineElements[0] -is [CommandAst] -and
                !($Statement.PipelineElements.Count -eq 1 -and $Statement.PipelineElements[0].GetCommandName() -eq 'New-Object')
        }
        #Each scope's variables, and whether every value given to them is a command's output
        $fromCommand = @{}
        foreach($assignment in $ScriptBlockAst.FindAll({ $args[0] -is [AssignmentStatementAst] }, $true))
        {
            $left = $assignment.Left
            $typed = $left -is [ConvertExpressionAst]
            if($typed){ $left = $left.Child }
            if($left -isnot [VariableExpressionAst]){ continue }
            $key = '{0}|{1}' -f (Get-MFPitfallScope -Ast $assignment).Extent.StartOffset, $left.VariablePath.UserPath
            $isCommand = !$typed -and "$($assignment.Operator)" -eq 'Equals' -and (& $isCommandOutput $assignment.Right)
            $fromCommand[$key] = if($fromCommand.ContainsKey($key)){ $fromCommand[$key] -and $isCommand }else{ $isCommand }
        }
        #A foreach loop's variable, or a parameter, gets its value elsewhere
        foreach($other in $ScriptBlockAst.FindAll({ $args[0] -is [ForEachStatementAst] -or $args[0] -is [ParameterAst] }, $true))
        {
            $variable = if($other -is [ForEachStatementAst]){ $other.Variable }else{ $other.Name }
            $fromCommand['{0}|{1}' -f (Get-MFPitfallScope -Ast $other).Extent.StartOffset, $variable.VariablePath.UserPath] = $false
        }

        $counts = $ScriptBlockAst.FindAll({ $args[0] -is [MemberExpressionAst] -and !$args[0].Static -and "$($args[0].Member.Value)" -eq 'Count' }, $true)
        foreach($count in $counts)
        {
            $target = $count.Expression
            $what = $null
            if($target -is [ParenExpressionAst] -and (& $isCommandOutput $target.Pipeline))
            {
                $what = $target.Extent.Text
            }
            elseif($target -is [VariableExpressionAst])
            {
                $key = '{0}|{1}' -f (Get-MFPitfallScope -Ast $count).Extent.StartOffset, $target.VariablePath.UserPath
                if($fromCommand[$key]){ $what = "$($target.Extent.Text), set from a command's output," }
            }
            if(!$what){ continue }
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "$what isn't wrapped in @(), so with one result .Count counts that object, such as a hashtable's keys, and with Set-StrictMode one result or none fails. Wrap the command in @(), such as @(Get-Thing).Count"
                Extent   = $count.Extent
                RuleName = 'Measure-MFPitfallCountOnOutput'
                Severity = 'Warning'
            }
        }
    }
}
Export-ModuleMember -Function Measure-*
