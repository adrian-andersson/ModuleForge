#Every script in a GitHub workflow or Azure DevOps pipeline, as text, without parsing the YAML: the value of each
#run, pwsh, bash, powershell, script or inlineScript key, either inline or the block indented under it
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Path
)
$lines = (Get-Content -LiteralPath $Path -Raw) -split '\r?\n'
for($i = 0; $i -lt $lines.Count; $i++)
{
    if($lines[$i] -cnotmatch '^(?<lead>\s*(-\s+)?)(?<key>run|pwsh|bash|powershell|script|inlineScript):\s*(?<value>.*)$'){ continue }
    $keyIndent = $Matches.lead.Length
    $value = $Matches.value.Trim()
    $step = [PSCustomObject]@{ Path = $Path; Line = $i + 1; Key = $Matches.key; Text = $value }
    if($value -match '^[|>][-+]?\s*(#.*)?$')
    {
        $body = for($j = $i + 1; $j -lt $lines.Count; $j++)
        {
            $line = $lines[$j]
            if($line.Trim() -and ($line.Length - $line.TrimStart().Length) -le $keyIndent){ break }
            $line
        }
        $step.Text = @($body) -join "`n"
    }
    $step
}
