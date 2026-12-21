using namespace System.Management.Automation.Language

#Text New-MFFunction's template puts in a new function, to be replaced. Each is matched on a line of its own, trimmed
$script:MFTemplateText = @(
    '^One line on what \S+ does\.$'
    '^What it does in more detail: what it reads, what it changes, and what it returns\.$'
    '^What this example does\.$'
    '^What it returns\.$'
    '^#?Each parameter has a comment like this one above it, which becomes its help\. Such as:$'
)
#Markers left to come back to, in capitals as they're written: one that starts a comment line, or is followed by : or (,
#such as #TODO: or # FIXME(name). So a comment that mentions one, such as "remove the TODO", isn't one
$script:MFMarker = '(?m)(^\s*(<#|#)?\s*\b(?<marker>TODO|FIXME|HACK)\b)|\b(?<marker>TODO|FIXME|HACK)\s*[:(]'
#What a throw says when the work isn't done yet
$script:MFNotDone = '(?i)not\s+(yet\s+)?implemented|NotImplementedException|\bimplement\s+me\b|\bto\s?do\b|\bstub\b'
#Commands that only report, so a body of nothing else does no work
$script:MFReportOnly = @('Write-Verbose','Write-Debug','...')

function Get-MFPlaceholderToken
{
    #The file's tokens, for its comments, which the syntax tree leaves out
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

function Get-MFPlaceholderFunctionName
{
    #The function a node is in, for a message, or nothing for the script itself
    [CmdletBinding()]
    PARAM([Ast]$Ast)
    $parent = $Ast
    while($parent -and $parent -isnot [FunctionDefinitionAst]){ $parent = $parent.Parent }
    if($parent){ $parent.Name }
}

function Measure-MFPlaceholderNotImplemented
{
    <#
        .SYNOPSIS
            A throw that says the work isn't done.

        .DESCRIPTION
            throw 'Not implemented', a NotImplementedException, and the like, mark code to be written. It runs, and
            fails only when something calls it, so the gap can reach a release unnoticed.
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
        foreach($throw in $ScriptBlockAst.FindAll({ $args[0] -is [ThrowStatementAst] -and $args[0].Pipeline }, $true))
        {
            if($throw.Pipeline.Extent.Text -notmatch $script:MFNotDone){ continue }
            $name = Get-MFPlaceholderFunctionName -Ast $throw
            $where = if($name){ "'$name'" }else{ 'This script' }
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "$where throws that it isn't implemented. It fails only when called, so finish it from what the project says it should do, or take it out until it's ready. If nothing says what it should do, find out rather than make it up. Rewording the error leaves it unfinished"
                Extent   = $throw.Extent
                RuleName = 'Measure-MFPlaceholderNotImplemented'
                Severity = 'Warning'
            }
        }
    }
}

function Measure-MFPlaceholderComment
{
    <#
        .SYNOPSIS
            A TODO, FIXME or HACK comment.

        .DESCRIPTION
            A marker left to come back to. Listed so unfinished work is seen before a release, not found after it.
            Only the capitals, as they're written, starting a comment line or followed by : or (, so a comment that
            only mentions one isn't one.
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
        foreach($comment in (Get-MFPlaceholderToken -ScriptBlockAst $ScriptBlockAst))
        {
            $found = [regex]::Match($comment.Text, $script:MFMarker)
            if(!$found.Success){ continue }
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "A $($found.Groups['marker'].Value) comment marks work left to do. Do it, or say in the comment why it stays as it is. Removing the comment alone leaves the work undone"
                Extent   = $comment.Extent
                RuleName = 'Measure-MFPlaceholderComment'
                Severity = 'Information'
            }
        }
    }
}

function Measure-MFPlaceholderBody
{
    <#
        .SYNOPSIS
            A function that does nothing yet.

        .DESCRIPTION
            A function whose body is empty, or holds only Write-Verbose, Write-Debug, comments or ..., such as
            New-MFFunction's starting body. It runs without an error and returns nothing, so a caller can't tell it
            isn't written. Functions with a dynamicparam block are left alone.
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
        foreach($function in $ScriptBlockAst.FindAll({ $args[0] -is [FunctionDefinitionAst] }, $true))
        {
            $body = $function.Body
            if($body.DynamicParamBlock){ continue }
            $statements = @(foreach($block in $body.BeginBlock, $body.ProcessBlock, $body.EndBlock, $body.CleanBlock){ if($block){ $block.Statements } })
            $working = @($statements | Where-Object {
                $command = if($_ -is [PipelineAst] -and $_.PipelineElements.Count -eq 1){ $_.PipelineElements[0] }
                !($command -is [CommandAst] -and $command.GetCommandName() -in $script:MFReportOnly)
            })
            if($working.Count -gt 0){ continue }
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "'$($function.Name)' does nothing yet: its body is empty, or only writes verbose or debug messages. Write it from what the project says it should do, or take it out until it's ready. If nothing says what it should do, find out rather than make it up: made-up behaviour, like a placeholder return value, leaves it unfinished"
                Extent   = $function.Extent
                RuleName = 'Measure-MFPlaceholderBody'
                Severity = 'Warning'
            }
        }
    }
}

function Measure-MFPlaceholderHelp
{
    <#
        .SYNOPSIS
            Help that still holds New-MFFunction's template text.

        .DESCRIPTION
            New-MFFunction starts each function's help with text to replace, such as "One line on what it does". Left
            in, it's what Get-Help and the docs site show. Each comment is checked a line at a time, so a parameter's
            comment counts too.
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
        foreach($comment in (Get-MFPlaceholderToken -ScriptBlockAst $ScriptBlockAst))
        {
            $lines = @($comment.Text -split '\r?\n' | ForEach-Object { $_.Trim() })
            $template = @($lines | Where-Object { $line = $_; @($script:MFTemplateText | Where-Object { $line -match $_ }).Count -gt 0 })
            if($template.Count -lt 1){ continue }
            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "Help still holds New-MFFunction's template text, such as '$($template[0])'. Get-Help and the docs show it as written, so replace it with what the function does"
                Extent   = $comment.Extent
                RuleName = 'Measure-MFPlaceholderHelp'
                Severity = 'Warning'
            }
        }
    }
}
Export-ModuleMember -Function Measure-*
