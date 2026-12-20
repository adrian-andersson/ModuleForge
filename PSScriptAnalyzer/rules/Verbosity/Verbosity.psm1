using namespace System.Management.Automation.Language

#Code that runs for a while without saying what it's doing, so running it with -Verbose shows nothing. A message at
#each step costs a line, says what the code is doing when it runs, and reads as a comment when it doesn't. Thresholds
#come from measuring real projects, where most functions write a message, and are fixed for now

#Statements in a function or class method, counting those inside its ifs, loops and script blocks, but not its
#param block or the functions nested in it
$script:MFVerbosityMaxFunction = 10
#Statements in a loop's body, counting those nested inside it
$script:MFVerbosityMaxLoop = 15
#What counts as saying something. Write-Debug only shows with -Debug, and Write-Host isn't a message stream
$script:MFVerbosityWriters = @('Write-Verbose','Write-Information','Write-Warning','Write-Error','Write-Progress')

function Test-MFVerbosityInNested
{
    #Whether an AST node sits inside a function nested in $Within, so the nested function's code isn't counted twice
    [CmdletBinding()]
    [OutputType([bool])]
    PARAM([Parameter(Mandatory)][Ast]$Ast,[Parameter(Mandatory)][Ast]$Within)
    $parent = $Ast.Parent
    while($parent -and $parent -ne $Within)
    {
        if($parent -is [FunctionDefinitionAst]){ return $true }
        $parent = $parent.Parent
    }
    $false
}

function Get-MFVerbosityMeasure
{
    #A block's statements, and whether it writes a message, leaving out functions nested in it
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][Ast]$Ast)
    $statements = 0
    $says = $false
    foreach($node in $Ast.FindAll({ param($a) ($a -is [StatementAst] -and ($a.Parent -is [NamedBlockAst] -or $a.Parent -is [StatementBlockAst]) -and $a -isnot [FunctionDefinitionAst]) -or $a -is [CommandAst] }, $true))
    {
        if(Test-MFVerbosityInNested -Ast $node -Within $Ast){ continue }
        if($node -is [CommandAst])
        {
            if($node.GetCommandName() -in $script:MFVerbosityWriters){ $says = $true }
            #A command on its own is also a statement, already counted through its pipeline
            continue
        }
        $statements++
    }
    [pscustomobject]@{ Statements = $statements; Says = $says }
}

function Get-MFVerbosityFunction
{
    #Every function and class method in a file, with its name as a finding gives it
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][ScriptBlockAst]$ScriptBlockAst)
    foreach($function in $ScriptBlockAst.FindAll({ $args[0] -is [FunctionDefinitionAst] }, $true))
    {
        $member = if($function.Parent -is [FunctionMemberAst]){ $function.Parent }
        [pscustomobject]@{
            Function = $function
            Name     = if($member){ "$($member.Parent.Name)::$($member.Name)" }else{ $function.Name }
        }
    }
}

function Measure-MFVerbosityFunction
{
    <#
        .SYNOPSIS
            A function or class method with more than 10 statements that writes no message, so -Verbose shows nothing.

        .DESCRIPTION
            Counts the statements in a function or class method, including those inside its ifs, loops and script
            blocks, but not its param block or functions nested in it. If there are more than 10, and none of them
            is Write-Verbose, Write-Information, Write-Warning, Write-Error or Write-Progress, running it with
            -Verbose shows nothing at all, and whoever runs it can't tell what it did or where it stopped.

            Write-Debug doesn't count, as it only shows with -Debug, and Write-Host isn't a message stream: lint's
            PSAvoidUsingWriteHost reports it.

            A Write-Verbose at each step, saying what it's about to do and with what, is enough:
                Write-Verbose "Reading the settings from $Path"
            It also reads as a comment when the code doesn't run. A private helper's messages show when the function
            that called it runs with -Verbose.

            If it is better quiet, such as a small formatter called many times, say why:
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFVerbosityFunction', '', Justification = 'Why')]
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

        foreach($item in Get-MFVerbosityFunction -ScriptBlockAst $ScriptBlockAst)
        {
            $measure = Get-MFVerbosityMeasure -Ast $item.Function.Body
            if($measure.Says -or $measure.Statements -le $script:MFVerbosityMaxFunction){ continue }

            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "'$($item.Name)' has $($measure.Statements) statements, more than $($script:MFVerbosityMaxFunction), and writes no message, so running it with -Verbose shows nothing. Add a Write-Verbose at each step, saying what it's about to do and with what, such as the path or name it's working on. Write-Information, Write-Warning, Write-Error and Write-Progress count too"
                Extent   = $item.Function.Extent
                RuleName = 'Measure-MFVerbosityFunction'
                Severity = 'Information'
            }
        }
    }
}

function Measure-MFVerbosityLoop
{
    <#
        .SYNOPSIS
            A loop with more than 15 statements that writes no message, in a function that writes them elsewhere.

        .DESCRIPTION
            Counts the statements in a foreach, for, while or do loop's body, including those nested inside it. If
            there are more than 15, and none writes a message, -Verbose goes quiet while the loop runs, however many
            times it goes round, and doesn't say which item it was on when something went wrong.

            A function that writes no message at all is Measure-MFVerbosityFunction's finding, so its loops aren't
            reported as well. Of loops nested inside each other, only the outermost silent one is reported.

            A Write-Verbose at the start of the body, naming the item, is usually enough:
                Write-Verbose "Checking $($file.Name)"

            If a message per item would be noise, such as a loop over thousands of small items, say why:
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFVerbosityLoop', '', Justification = 'Why')]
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

        foreach($item in Get-MFVerbosityFunction -ScriptBlockAst $ScriptBlockAst)
        {
            $body = $item.Function.Body
            #A silent function is the other rule's finding
            if(!(Get-MFVerbosityMeasure -Ast $body).Says){ continue }

            $reported = [System.Collections.Generic.List[Ast]]::new()
            #FindAll gives outer loops before the loops inside them
            foreach($loop in $body.FindAll({ $args[0] -is [LoopStatementAst] }, $true))
            {
                if(Test-MFVerbosityInNested -Ast $loop -Within $body){ continue }
                $inReported = $false
                $parent = $loop.Parent
                while($parent -and $parent -ne $body)
                {
                    if($reported.Contains($parent)){ $inReported = $true; break }
                    $parent = $parent.Parent
                }
                if($inReported){ continue }

                $measure = Get-MFVerbosityMeasure -Ast $loop.Body
                if($measure.Says -or $measure.Statements -le $script:MFVerbosityMaxLoop){ continue }
                $reported.Add($loop)

                #Point at the loop's first line, not the whole of it
                $firstLine = $loop.Extent.Text -split '\r?\n' | Select-Object -First 1
                $extent = [ScriptExtent]::new(
                    [ScriptPosition]::new($loop.Extent.File, $loop.Extent.StartLineNumber, $loop.Extent.StartColumnNumber, $loop.Extent.StartScriptPosition.Line),
                    [ScriptPosition]::new($loop.Extent.File, $loop.Extent.StartLineNumber, $loop.Extent.StartColumnNumber + $firstLine.Length, $loop.Extent.StartScriptPosition.Line)
                )
                [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                    Message  = "A loop in '$($item.Name)' has $($measure.Statements) statements, more than $($script:MFVerbosityMaxLoop), and writes no message, so -Verbose goes quiet while it runs and doesn't say which item it was on. A Write-Verbose at the start of the body, naming the item, is usually enough"
                    Extent   = $extent
                    RuleName = 'Measure-MFVerbosityLoop'
                    Severity = 'Information'
                }
            }
        }
    }
}
Export-ModuleMember -Function Measure-*
