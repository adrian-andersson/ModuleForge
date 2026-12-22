#Runs many small cases in one child PowerShell process, for tests of code that has to run outside the test's own
#process, such as a workflow step's lines. Starting pwsh takes far longer than a case does, on Windows above all, so
#a process for each case is most of such a test's time. Dot-source it, then call Invoke-MFTestCaseBatch.
#
#-Case is the cases, each a hashtable of:
#  Key       the name its result is read back by
#  Location  the folder it runs from
#  Script    its lines, as text. Its last output is its value
#
#Each case runs from its own folder, in a scope of its own, as a step would, so nothing one case sets reaches the
#next. -Before is lines that run once, ahead of every case, such as one real Pester run they all read.
#
#Gives, by key: value, and messages, the warnings and other output written before it. Or error, the message the case
#stopped with. -AsHashtable gives hashtables all the way down, as ConvertFrom-Json -AsHashtable does. Throws if the
#process itself fails, such as for a case whose text doesn't parse, as then no case has a result.

function Invoke-MFTestCaseBatch
{
    param(
        #Where the script for the process is written, removed by the test with its other files
        [Parameter(Mandatory)][string]$Folder,
        #Names the script, so two batches in one folder don't share one
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][hashtable[]]$Case,
        [string]$Before = '',
        [switch]$AsHashtable
    )
    $quote = { param([string]$Text) "'$($Text.Replace("'", "''"))'" }
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add($Before)
    $lines.Add('$results = [ordered]@{}')
    foreach($item in $Case)
    {
        $lines.Add("Set-Location -LiteralPath $(& $quote $item.Location)")
        $lines.Add("`$results[$(& $quote $item.Key)] = try{ `$written = @(& {`n$($item.Script)`n} 3>&1); @{ value = `$written[-1]; messages = @(`$written | Select-Object -SkipLast 1 | ForEach-Object { `"`$_`" }) } }catch{ @{ error = `"`$(`$_.Exception.Message)`" } }")
    }
    $lines.Add('$results | ConvertTo-Json -Depth 20 -Compress')
    $null = New-Item -ItemType Directory -Path $Folder -Force
    $runner = Join-Path -Path $Folder -ChildPath "$Name.ps1"
    Set-Content -LiteralPath $runner -Value ($lines -join "`n")
    $output = @(pwsh -NoProfile -File $runner 2>&1)
    if($LASTEXITCODE){ throw "The $Name cases stopped: $($output -join ' ')" }
    $output[-1] | ConvertFrom-Json -AsHashtable:$AsHashtable
}
