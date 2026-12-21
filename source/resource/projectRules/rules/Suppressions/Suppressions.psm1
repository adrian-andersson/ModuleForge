using namespace System.Management.Automation.Language

#Values that hold no reason: empty, a word that only says a reason belongs here, or a marker to come back to
$script:MFNoReason = '(?i)^\W*(|x+|\.+|-+|\?+|todo|tbd|tba|fixme|n/?a|none|null|reason|because|justification|suppressed|suppress|ignore|ignored|needed|required|fine|ok|okay|temp|temporary|placeholder|see below|see above)\W*$'

function Measure-MFSuppressionJustification
{
    <#
        .SYNOPSIS
            A suppressed rule says why, in the suppression's Justification.

        .DESCRIPTION
            A suppression is a decision that a rule doesn't apply here. The Justification argument keeps the reason with
            it: it's part of the attribute, so it moves with the code, and PSScriptAnalyzer shows it beside the rule it
            suppresses. A comment next to it isn't read. Reports a SuppressMessage or SuppressMessageAttribute with no
            Justification, an empty one, or one that holds no reason, such as 'TODO' or 'n/a'.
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

        $attributes = $ScriptBlockAst.FindAll({
            $args[0] -is [AttributeAst] -and $args[0].TypeName.FullName -match '^(System\.)?(Diagnostics\.CodeAnalysis\.)?SuppressMessage(Attribute)?$'
        }, $true)
        foreach($attribute in $attributes)
        {
            $ruleName = if($attribute.PositionalArguments.Count -gt 0){ "$($attribute.PositionalArguments[0].SafeGetValue())" }
            $ruleText = if($ruleName){ "'$ruleName'" }else{ 'a rule' }
            #The function it's in, or the script, for the message
            $parent = $attribute.Parent
            while($parent -and $parent -isnot [FunctionDefinitionAst]){ $parent = $parent.Parent }
            $where = if($parent){ " in '$($parent.Name)'" }else{ '' }

            $justification = @($attribute.NamedArguments | Where-Object { $_.ArgumentName -eq 'Justification' })[0]
            $problem = if(!$justification)
            {
                'has no Justification'
            }
            elseif($justification.Argument -is [StringConstantExpressionAst] -and $justification.Argument.Value -match $script:MFNoReason)
            {
                if([string]::IsNullOrWhiteSpace($justification.Argument.Value)){ 'has an empty Justification' }else{ "has a Justification that gives no reason, '$($justification.Argument.Value)'" }
            }
            if(!$problem){ continue }

            [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = "The suppression of $ruleText$where $problem. First check whether the code can follow the rule instead: if it can, change the code and take the suppression out. If the exception is right, say why the rule doesn't apply here, with Justification = '...', so the reason stays with the exception and shows wherever it's reported"
                Extent   = $attribute.Extent
                RuleName = 'Measure-MFSuppressionJustification'
                Severity = 'Warning'
            }
        }
    }
}
Export-ModuleMember -Function Measure-*
