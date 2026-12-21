using namespace System.Management.Automation.Language

#Commands that only report to streams hidden by default, so a catch holding nothing else hides the error
$script:MFQuietCommand = @('Write-Verbose','Write-Debug','Write-Information')
#Commands that rarely write an error worth catching, so a try needn't stop on them. Push-Location and Pop-Location
#are in a try so its finally can restore the location, not for its catch
$script:MFNoStopNeeded = '^(Write|Out|Format|Select|Where|ForEach|Sort|Group|Measure|Tee|Join|Split|ConvertTo|Add-Member$|New-Object$|Get-Date$|Get-Variable$|Set-Variable$|Test-Path$|Start-Sleep$|Push-Location$|Pop-Location$)'
#Verbs of commands that only look, so dropping their errors is a check whether something's there
$script:MFQueryVerb = '^(Get|Test|Find|Resolve|Search|Select|Measure|Compare|Read|Import|ConvertFrom|Wait)-'
#Values of -ErrorAction that drop errors without a word: by name, or by the number they stand for
$script:MFSilentValue = '^(SilentlyContinue|Ignore|0|4)$'

function Get-MFErrorHygieneAction
{
    #The value a command's -ErrorAction is given, in any of its written forms: -ErrorAction Stop, -EA:Stop, -ErrorAct 'Stop'
    [CmdletBinding()]
    PARAM([CommandAst]$Command)
    $elements = $Command.CommandElements
    for($index = 1; $index -lt $elements.Count; $index++)
    {
        $element = $elements[$index]
        if($element -isnot [CommandParameterAst]){ continue }
        $name = $element.ParameterName
        if($name -ine 'EA' -and !('ErrorAction'.StartsWith($name, [StringComparison]::OrdinalIgnoreCase) -and $name.Length -ge 6)){ continue }
        $value = if($element.Argument){ $element.Argument }elseif($index + 1 -lt $elements.Count){ $elements[$index + 1] }
        if($value){ return ("$($value.Extent.Text)".Trim('''"') -replace '^\[(System\.Management\.Automation\.)?ActionPreference\]::', '') }
    }
}

function Get-MFErrorHygieneComment
{
    #The file's comments, for whether a line, or the one above it, says why
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][ScriptBlockAst]$ScriptBlockAst)
    $tokens = $null
    $parseErrors = $null
    if($ScriptBlockAst.Extent.File -and (Test-Path -LiteralPath $ScriptBlockAst.Extent.File))
    {
        $null = [Parser]::ParseFile($ScriptBlockAst.Extent.File, [ref]$tokens, [ref]$parseErrors)
    }else{
        $null = [Parser]::ParseInput($ScriptBlockAst.Extent.Text, [ref]$tokens, [ref]$parseErrors)
    }
    $tokens.Where{ $_.Kind -eq [TokenKind]::Comment }
}

function Measure-MFErrorHygieneQuietCatch
{
    <#
        .SYNOPSIS
            A catch that only writes verbose, debug or information messages, or skips on, so the error goes unseen.

        .DESCRIPTION
            An empty catch is lint's PSAvoidUsingEmptyCatchBlock. One holding only Write-Verbose, Write-Debug or
            Write-Information hides the error just as well, as those streams aren't shown unless asked for, and so does
            one that only continues, breaks or returns with no value. A catch that does anything else, such as rethrow,
            write an error or warning, return a value, or set a variable a caller checks, is taken as handling it. So is
            a verbose message that includes the error, such as $_.Exception.Message: it records a fallback chosen on
            purpose, which -Verbose then shows.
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
        foreach($catch in $ScriptBlockAst.FindAll({ $args[0] -is [CatchClauseAst] }, $true))
        {
            $statements = @($catch.Body.Statements)
            #Empty is lint's to report
            if($statements.Count -lt 1){ continue }
            $quiet = @($statements | Where-Object {
                $statement = $_
                if($statement -is [ContinueStatementAst] -or $statement -is [BreakStatementAst]){ return $true }
                if($statement -is [ReturnStatementAst]){ return !$statement.Pipeline }
                if($statement -is [PipelineAst] -and $statement.PipelineElements.Count -eq 1 -and $statement.PipelineElements[0] -is [CommandAst])
                {
                    #A message that includes the error records a fallback chosen on purpose, so it isn't quiet
                    $command = $statement.PipelineElements[0]
                    $recordsError = $command.Extent.Text -match '\$(_|PSItem)\b|\$Error\['
                    return "$($command.GetCommandName())" -in $script:MFQuietCommand -and !$recordsError
                }
                $false
            })
            if($quiet.Count -ne $statements.Count){ continue }
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "This catch drops the error: it only moves on, or writes a message without the error in it. Rethrow it, write it with Write-Error or Write-Warning, or, if falling back is the point, include the error in the verbose message, such as `$_.Exception.Message, so -Verbose shows what failed"
                Extent   = $catch.Extent
                RuleName = 'Measure-MFErrorHygieneQuietCatch'
                Severity = 'Warning'
            }
        }
    }
}

function Measure-MFErrorHygieneTryWithoutStop
{
    <#
        .SYNOPSIS
            A try whose commands' errors never reach its catch.

        .DESCRIPTION
            Most cmdlet errors are non-terminating: they're written and the command carries on, so catch never sees them.
            Only -ErrorAction Stop on the command, or $ErrorActionPreference = 'Stop', makes them terminating. Reports a
            try with a catch, holding commands with no -ErrorAction, where the function or script never sets
            $ErrorActionPreference to Stop. Commands that rarely write errors worth catching, such as Write-*,
            Select-Object and Join-Path, are left out, as are Push-Location and Pop-Location, there for the finally. A command given any other -ErrorAction is taken as deliberate.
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
        #Whether a scope sets $ErrorActionPreference to Stop. For the file, only outside its functions, as one function
        #setting it doesn't change another
        $preferenceSet = {
            param([Ast]$Scope, [switch]$OutsideFunctions)
            @($Scope.FindAll({
                $args[0] -is [AssignmentStatementAst] -and $args[0].Left -is [VariableExpressionAst] -and
                ($args[0].Left.VariablePath.UserPath -replace '^\w+:', '') -eq 'ErrorActionPreference' -and $args[0].Right.Extent.Text -match 'Stop'
            }, $true) | Where-Object {
                if(!$OutsideFunctions){ return $true }
                $parent = $_.Parent
                while($parent -and $parent -isnot [FunctionDefinitionAst]){ $parent = $parent.Parent }
                !$parent
            }).Count -gt 0
        }
        $fileStops = & $preferenceSet $ScriptBlockAst -OutsideFunctions
        foreach($try in $ScriptBlockAst.FindAll({ $args[0] -is [TryStatementAst] -and $args[0].CatchClauses.Count -gt 0 }, $true))
        {
            if($fileStops){ break }
            $function = $try.Parent
            while($function -and $function -isnot [FunctionDefinitionAst]){ $function = $function.Parent }
            if($function -and (& $preferenceSet $function)){ continue }

            $unstopped = @($try.Body.FindAll({ $args[0] -is [CommandAst] }, $true) | Where-Object {
                $name = "$($_.GetCommandName())"
                $name -match '^\w+-\w+$' -and $name -notmatch $script:MFNoStopNeeded -and !(Get-MFErrorHygieneAction -Command $_)
            })
            if($unstopped.Count -lt 1){ continue }
            $names = @($unstopped | ForEach-Object { $_.GetCommandName() } | Select-Object -Unique)
            $listed = if($names.Count -gt 3){ ($names[0..2] -join ', ') + " and $($names.Count - 3) more" }else{ $names -join ', ' }
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "This try has no -ErrorAction Stop on $listed, so their errors, which are usually non-terminating, are written and skipped past rather than caught. Add -ErrorAction Stop to each, or set `$ErrorActionPreference = 'Stop' in the function. Then check the catch does what's meant, now that it runs, and change any test that expected the error to be skipped past"
                Extent   = $unstopped[0].Extent
                RuleName = 'Measure-MFErrorHygieneTryWithoutStop'
                Severity = 'Warning'
            }
        }
    }
}

function Measure-MFErrorHygieneSilentNoReason
{
    <#
        .SYNOPSIS
            -ErrorAction SilentlyContinue or Ignore on a command that changes something, with no comment saying why.

        .DESCRIPTION
            Dropping errors is sometimes right, such as removing a file that may already be gone, but it's a decision,
            so a comment on the line, or the line above, should say why. A command that only looks, such as Get-Item,
            Test-Path or Resolve-Path, is a check whether something exists, and is left alone. $ErrorActionPreference
            set to SilentlyContinue is reported the same way.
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
        $commentLines = [System.Collections.Generic.HashSet[int]]::new()
        foreach($comment in (Get-MFErrorHygieneComment -ScriptBlockAst $ScriptBlockAst))
        {
            for($line = $comment.Extent.StartLineNumber; $line -le $comment.Extent.EndLineNumber; $line++){ $null = $commentLines.Add($line) }
        }
        $explained = { param([IScriptExtent]$Extent) $commentLines.Contains($Extent.StartLineNumber) -or $commentLines.Contains($Extent.StartLineNumber - 1) -or $commentLines.Contains($Extent.EndLineNumber) }

        foreach($command in $ScriptBlockAst.FindAll({ $args[0] -is [CommandAst] }, $true))
        {
            $action = Get-MFErrorHygieneAction -Command $command
            if(!$action -or $action -notmatch $script:MFSilentValue){ continue }
            #A command that only looks, such as Get-Item or Test-Path, is a check whether something's there, and says why itself
            if("$($command.GetCommandName())" -match $script:MFQueryVerb){ continue }
            if(& $explained $command.Extent){ continue }
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "$($command.GetCommandName()) drops its errors with -ErrorAction $action, and nothing says why. Add a comment on the line, or the line above, saying why the errors don't matter here"
                Extent   = $command.Extent
                RuleName = 'Measure-MFErrorHygieneSilentNoReason'
                Severity = 'Information'
            }
        }
        foreach($assignment in $ScriptBlockAst.FindAll({
            $args[0] -is [AssignmentStatementAst] -and $args[0].Left -is [VariableExpressionAst] -and ($args[0].Left.VariablePath.UserPath -replace '^\w+:', '') -eq 'ErrorActionPreference'
        }, $true))
        {
            $value = "$($assignment.Right.Extent.Text)".Trim('''"') -replace '^\[(System\.Management\.Automation\.)?ActionPreference\]::', ''
            if($value -notmatch $script:MFSilentValue -or (& $explained $assignment.Extent)){ continue }
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "`$ErrorActionPreference is set to $value, so every error after it is dropped, and nothing says why. Add a comment on the line, or the line above, saying why the errors don't matter here"
                Extent   = $assignment.Extent
                RuleName = 'Measure-MFErrorHygieneSilentNoReason'
                Severity = 'Information'
            }
        }
    }
}
Export-ModuleMember -Function Measure-*
