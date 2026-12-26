<#
    .SYNOPSIS
        Run a ModuleForge project's own PSScriptAnalyzer rules and report the results.

    .DESCRIPTION
        Runs whatever is in the project's root PSScriptAnalyzer folder against its source. The
        files in that folder decide what runs. If there are none, the script does nothing.

        Each of these is a rule set, with its own line in the report:
          - PSScriptAnalyzer\*.psd1      a settings file naming the rules to run
          - PSScriptAnalyzer\rules\*     a folder or .psm1 file containing custom rules

        This is additive to the default PSScriptAnalyzer lint, and never repeats it:
          - A settings file only runs the rules it names, in IncludeRules or Rules. Naming a default
            rule is the one way to run it here.
          - IncludeDefaultRules, CustomRulePath and RecurseCustomRulePath are ignored in settings
            files. Custom rules belong in the rules folder.
          - A PSScriptAnalyzerSettings.psd1 sitting beside a source file is not picked up.

        PSUseCompatibleSyntax, PSUseCompatibleCommands and PSUseCompatibleTypes check against the
        MinimumPsVersion in moduleForgeConfig.xml, unless the settings give their TargetVersions or
        TargetProfiles. PSScriptAnalyzer knows of no changes after PowerShell 7.0, so for a later
        minimum there is nothing to check, and the report says so rather than showing it as checked.

        Scans source\functions, public, private, classes, enums and validationClasses, unlike the
        default lint, because a class anywhere in a module can matter as much as a function. -Path
        checks only the files it names from those folders, such as the ones a change touched.

        Rule sets in PSScriptAnalyzer\testRules check the project's Pester tests instead: the
        *.Tests.ps1 files in those folders and in tests. Settings files and custom rules go there
        the same way as above:
          - PSScriptAnalyzer\testRules\*.psd1   a settings file
          - PSScriptAnalyzer\testRules\*        a folder or .psm1 file containing custom rules

        Findings, and rule sets that could not run, are reported and never throw. The report says
        which sets -MustPass names, the projectRulesMustPass setting, whose findings fail the check
        in CI; the rest are advisory.
        A rule set that reports nothing is only shown as clean if it can be shown to have run:
        a misspelled rule name or a missing Enable = $true also produce zero findings.

        Custom rules are PowerShell code, and they run here with the access of whoever runs this
        script. The CI templates run it in a job with no write token for that reason.

        PSScriptAnalyzer loads a custom rule's module again for every rule and file, which is most of
        the time a large project's rules take. So each rule set is loaded once here and its rules are
        called directly, for every script block in a file, as PSScriptAnalyzer calls them. Their
        findings are then given to PSScriptAnalyzer, which applies the suppressions. A rule's $script:
        variables therefore last from one file to the next. These still run through PSScriptAnalyzer:
        settings files, a rule that takes anything but a ScriptBlockAst, such as tokens, a folder that
        isn't one module named for it, and a rule set whose rules throw or write an error.

        The files are shared between several processes when there is enough to check for that to save
        time: at least 300 scans, a scan being one rule set over one file. Fewer than that, such as a
        few changed files with -Path, runs in this process, as starting others would take longer than
        the scans. The results are the same either way. -ThrottleLimit sets how many run at once, and
        1 turns it off.

    .EXAMPLE
        .\scripts\Invoke-MFProjectRules.ps1

        Run the project's rule sets, printing each finding with its line number.

    .EXAMPLE
        .\scripts\Invoke-MFProjectRules.ps1 -ThrottleLimit 1

        Run every rule set in this process, one after another.

    .EXAMPLE
        (.\scripts\Invoke-MFProjectRules.ps1).Report

        Run the project's rule sets, and show the same markdown report CI posts to a pull request.

    .EXAMPLE
        .\scripts\Invoke-MFProjectRules.ps1 -InstallPSScriptAnalyzer -ReportPath .\projectRules.md

        Install the latest PSScriptAnalyzer if there is anything to run, and save the report.

    .EXAMPLE
        .\scripts\Invoke-MFProjectRules.ps1 -Path source/functions/Get-Thing.ps1, source/private/Get-Helper.ps1

        Run the project's rule sets over two files only.

    .OUTPUTS
        [PSCustomObject] - HasRuleSets, ThreadStatus (active or closed), Report (markdown), RuleSets, each with its Target
        (Source or Tests), and Files, the number of files checked

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
PARAM(
    #Root path of the project. Walks up from this script's directory to moduleForgeConfig.xml by default
    [Parameter()]
    [string]$ProjectPath,
    #Where to save the markdown report. Nothing is saved if this is omitted, or if there are no rule sets
    [Parameter()]
    [string]$ReportPath,
    #Install the latest PSScriptAnalyzer, only if there are rule sets to run. Used by the CI templates
    [Parameter()]
    [switch]$InstallPSScriptAnalyzer,
    #Maximum rows in each report table
    [Parameter()]
    [ValidateRange(1,100)]
    [int]$Top = 5,
    #Only these files, from the project root or in full. Files outside the folders it scans, or that are gone, are left out
    [Parameter()]
    [AllowEmptyCollection()]
    [string[]]$Path,
    #The rule sets whose findings fail the check, as projectRulesMustPass names them, matched without regard to case. Only
    #changes the report's wording and each set's MustPass: this script never throws for findings
    [Parameter()]
    [AllowEmptyCollection()]
    [string[]]$MustPass,
    #How many processes check files at once. 0, the default, is up to one for each processor, and only when there is enough
    #to check for that to save time. 1 checks everything in this process. 2 or more always uses up to that many
    [Parameter()]
    [ValidateRange(0,64)]
    [int]$ThrottleLimit = 0
)

if(!$PSBoundParameters.ContainsKey('InformationAction'))
{
    $InformationPreference = 'Continue'
}

function Get-MFChildFolder
{
    #Case-insensitive folder probe, so this stays cross-platform safe
    PARAM([string]$Path,[string]$Name)
    Get-ChildItem -LiteralPath $Path -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq $Name } | Select-Object -First 1
}

function Get-MFFindingKey
{
    #Identifies one finding, so the same parser note can be recognised in every rule set's results
    PARAM([object]$Finding)
    "$($Finding.ScriptPath)|$($Finding.Line)|$($Finding.RuleName)|$($Finding.Message)"
}

function Get-MFMinimumPsVersion
{
    #The project's MinimumPsVersion from moduleForgeConfig.xml, as a version, or nothing if it has none
    PARAM([string]$ProjectPath)
    $configFile = Get-ChildItem -LiteralPath $ProjectPath -File | Where-Object { $_.Name -ieq 'moduleForgeConfig.xml' } | Select-Object -First 1
    if(!$configFile){ return }
    try
    {
        $raw = "$((Import-Clixml -LiteralPath $configFile.FullName -ErrorAction Stop).MinimumPsVersion)"
    }
    catch
    {
        Write-Warning "Unable to read $($configFile.Name): $($_.Exception.Message)"
        return
    }
    $version = $null
    #A [version] needs a minor version, so 7 is read as 7.0
    foreach($text in $raw, "$raw.0")
    {
        if([version]::TryParse($text, [ref]$version)){ return $version }
    }
}

function Get-MFCompatibilityProfile
{
    #The Windows profile PSScriptAnalyzer ships for the oldest version at or above the minimum within its major
    #version, such as 5.1 for 5.0, as a profile for a later major version would report what the minimum does have
    PARAM([version]$Minimum)
    $folder = Join-Path -Path (Get-Module PSScriptAnalyzer | Select-Object -First 1).ModuleBase -ChildPath 'compatibility_profiles'
    $wanted = [version]"$($Minimum.Major).$($Minimum.Minor)"
    Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'win-*' } | ForEach-Object {
        #Such as win-8_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework: the fourth part is PowerShell's
        $version = $null
        if([version]::TryParse(($_.BaseName -split '_')[3], [ref]$version))
        {
            [PSCustomObject]@{ Name = $_.BaseName; Version = [version]"$($version.Major).$($version.Minor)" }
        }
    } | Where-Object { $_.Version.Major -eq $Minimum.Major -and $_.Version -ge $wanted } |
        Sort-Object -Property @{ Expression = 'Version'; Ascending = $true }, @{ Expression = 'Name'; Descending = $true } |
        Select-Object -First 1 -ExpandProperty Name
}

#Which custom rule sets can be called directly: the ones whose module loads, and whose rules each take a ScriptBlockAst.
#PSScriptAnalyzer takes a function as a rule when it has a parameter whose name ends in ast or token. Gives the reason
#for each that can't, by its number. A script block, as it runs in a runspace of its own, away from the session's modules
$findUncallable = {
    PARAM([string]$SetText)
    foreach($set in (ConvertFrom-Json -InputObject $SetText))
    {
        $reason = try
        {
            $module = Import-Module -Name $set.Module -PassThru -ErrorAction Stop 3>$null
            $rules = @(foreach($function in $module.ExportedFunctions.Values)
            {
                $function.Parameters.Values | Where-Object { $_.Name -match '(ast|token)$' } | Select-Object -First 1
            })
            if(!$rules){ 'it has no rules' }
            elseif($rules.Where{ $_.ParameterType -ne [System.Management.Automation.Language.ScriptBlockAst] }){ 'a rule takes something other than a ScriptBlockAst' }
        }
        catch{ "its module doesn't load" }
        if($reason){ @{ Id = $set.Id; Reason = $reason } }
    }
}

#Rule sets over files, each loaded once and its rules called directly. The findings go through PSScriptAnalyzer once, by
#a rule that only gives back what it's handed, so it applies the suppressions, and each record is the one it would have
#made. Gives each finding with its rule set's number, and the numbers of the sets to run through PSScriptAnalyzer
#instead, as something didn't go cleanly. A script block, as it runs in another runspace, or in another process
$callRules = {
    PARAM([string]$AnalyzerPath,[string]$WorkText,[string]$ReplayPath)
    Import-Module -Name $AnalyzerPath -ErrorAction Stop
    $isScriptBlock = { $args[0] -is [System.Management.Automation.Language.ScriptBlockAst] }
    $again = [System.Collections.Generic.HashSet[int]]::new()
    #The replay rule finds what it hands back by its own file's name
    $storeName = Split-Path -Path $ReplayPath -LeafBase
    foreach($work in (ConvertFrom-Json -InputObject $WorkText))
    {
        $sets = @(foreach($set in $work.Sets)
        {
            $module = Import-Module -Name $set.Module -PassThru -ErrorAction Stop 3>$null
            $rules = @(foreach($function in $module.ExportedFunctions.Values)
            {
                $parameter = $function.Parameters.Values | Where-Object { $_.Name -match '(ast|token)$' } | Select-Object -First 1
                if($parameter){ @{ Function = $function; Parameter = $parameter.Name } }
            })
            @{ Id = [int]$set.Id; Rules = $rules; Found = @{} }
        })
        #The files PSScriptAnalyzer has to see: any with a finding, or that don't parse, as it has its own say on those
        $toReplay = [System.Collections.Generic.List[string]]::new()
        foreach($file in $work.Files)
        {
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$null, [ref]$parseErrors)
            $scriptBlocks = @($ast.FindAll($isScriptBlock, $true))
            $needed = @($parseErrors).Count -gt 0
            foreach($set in $sets)
            {
                if($again.Contains($set.Id)){ continue }
                try
                {
                    $found = @(& {
                        foreach($rule in $set.Rules)
                        {
                            $splat = @{}
                            foreach($scriptBlock in $scriptBlocks)
                            {
                                $splat[$rule.Parameter] = $scriptBlock
                                & $rule.Function @splat
                            }
                        }
                    } 2>&1 3>$null 4>$null 5>$null 6>$null).Where{ $null -ne $_ }
                }
                catch
                {
                    $null = $again.Add($set.Id)
                    continue
                }
                if(!$found){ continue }
                #An error, or a finding with no rule name to trace it to its set by
                if($found.Where({ $_ -is [System.Management.Automation.ErrorRecord] -or !$_.RuleName }, 'First')){ $null = $again.Add($set.Id); continue }
                $set.Found[$file] = $found
                $needed = $true
            }
            if($needed){ $toReplay.Add($file) }
        }

        #Findings are traced to their set by rule name, so sets that share one are given back separately
        $passes = [System.Collections.Generic.List[hashtable]]::new()
        $passes.Add(@{ Owner = @{}; Sets = [System.Collections.Generic.List[object]]::new() })
        foreach($set in $sets)
        {
            if($again.Contains($set.Id)){ continue }
            $names = @($set.Found.Values | ForEach-Object { $_ } | ForEach-Object { "$($_.RuleName)" } | Sort-Object -Unique)
            $pass = $passes.Where({ $owner = $_.Owner; !$names.Where({ $owner.ContainsKey($_) }, 'First') }, 'First')[0]
            if(!$pass)
            {
                $pass = @{ Owner = @{}; Sets = [System.Collections.Generic.List[object]]::new() }
                $passes.Add($pass)
            }
            foreach($name in $names){ $pass.Owner[$name] = $set.Id }
            $pass.Sets.Add($set)
        }
        foreach($pass in $passes)
        {
            if(!$toReplay.Count -or !$pass.Sets.Count){ continue }
            $store = @{ Found = [System.Collections.Concurrent.ConcurrentDictionary[string,object[]]]::new(); Seen = [System.Collections.Concurrent.ConcurrentDictionary[string,bool]]::new() }
            foreach($file in $toReplay)
            {
                $store.Found[$file] = @(foreach($set in $pass.Sets){ if($set.Found.ContainsKey($file)){ $set.Found[$file] } })
            }
            [AppDomain]::CurrentDomain.SetData($storeName, $store)
            try
            {
                $records = @($toReplay | Invoke-ScriptAnalyzer -CustomRulePath $ReplayPath -Settings @{} -ErrorAction Stop)
                #A file PSScriptAnalyzer never asked about would lose its findings without a word
                if($toReplay.Where({ !$store.Seen.ContainsKey($_) }, 'First')){ throw 'PSScriptAnalyzer left out a file' }
                #A parser note has no owner, and every rule set leaves those out
                foreach($record in $records){ if($pass.Owner.ContainsKey("$($record.RuleName)")){ @{ Id = $pass.Owner["$($record.RuleName)"]; Record = $record } } }
            }
            catch{ foreach($set in $pass.Sets){ $null = $again.Add($set.Id) } }
            finally{ [AppDomain]::CurrentDomain.SetData($storeName, $null) }
        }
    }
    @{ Again = [int[]]@($again) }
}

#The rule PSScriptAnalyzer runs for $callRules: it gives back the findings already made for the file it's asked about
$replayRule = @"
function Measure-MFReplay
{
    <#
        .SYNOPSIS
            Gives back the findings Invoke-MFProjectRules.ps1 has already made for a file.
        .DESCRIPTION
            Gives back the findings Invoke-MFProjectRules.ps1 has already made for a file.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM([Parameter(Mandatory)][System.Management.Automation.Language.ScriptBlockAst]`$ScriptBlockAst)
    process{
        if(`$null -ne `$ScriptBlockAst.Parent){ return }
        `$store = [AppDomain]::CurrentDomain.GetData((Split-Path -Path `$PSCommandPath -LeafBase))
        `$file = `$ScriptBlockAst.Extent.File
        `$found = `$null
        if(`$store.Found.TryGetValue(`$file, [ref]`$found)){ `$store.Seen[`$file] = `$true; `$found }
    }
}
Export-ModuleMember -Function Measure-MFReplay
"@

#A scan in a process of its own: one rule set through PSScriptAnalyzer, or with -WorkText, rule sets called directly by
#$callRules. A script block, as Start-Job runs its text there. It gives one line of JSON: each finding as plain values,
#which is all that comes back from another process, or the error a rule stopped the scan with
$scanInJob = {
    PARAM([string]$AnalyzerPath,[string]$SplatText,[string[]]$SourceFile,[string]$CallRules,[string]$WorkText,[string]$ReplayPath)
    try
    {
        #The same copy of PSScriptAnalyzer the run itself has loaded
        Import-Module -Name $AnalyzerPath -ErrorAction Stop
        #An array comes back from the text as a list, which PSScriptAnalyzer's settings refuse, so each is made an array
        #again, of strings where it holds only strings, as IncludeRules must be
        #Each table is built again too, with Add, as the ones read from the text hold wrapped values, which the settings
        #refuse as well
        $restore = {
            PARAM($Value)
            if($Value -is [System.Collections.IDictionary])
            {
                $table = @{}
                foreach($key in @($Value.Keys)){ $table.Add($key, (& $restore $Value[$key])) }
                return $table
            }
            if($Value -is [System.Collections.IList])
            {
                $items = [System.Collections.Generic.List[object]]::new()
                foreach($item in $Value){ $items.Add((& $restore $item)) }
                if($items.Count -and !$items.Where{ $_ -isnot [string] }){ return ,[string[]]$items.ToArray() }
                return ,$items.ToArray()
            }
            $Value
        }
        $position = { PARAM($At) if($At){ @{ Line = $At.LineNumber; Column = $At.ColumnNumber; Text = "$($At.Line)"; Offset = $At.Offset } } }
        $toPlain = {
            PARAM($Record)
            @{
                Message = "$($Record.Message)"
                RuleName = "$($Record.RuleName)"
                Severity = "$($Record.Severity)"
                ScriptPath = "$($Record.ScriptPath)"
                RuleSuppressionID = $Record.RuleSuppressionID
                Start = & $position $Record.Extent.StartScriptPosition
                End = & $position $Record.Extent.EndScriptPosition
                Text = $Record.Extent.Text
                Corrections = @($Record.SuggestedCorrections | Where-Object { $_ } | ForEach-Object {
                    @{ StartLine = $_.StartLineNumber; EndLine = $_.EndLineNumber; StartColumn = $_.StartColumnNumber; EndColumn = $_.EndColumnNumber; Text = "$($_.Text)"; File = "$($_.File)"; Description = "$($_.Description)" }
                })
            }
        }
        if($WorkText)
        {
            $again = @()
            $found = foreach($item in (& ([scriptblock]::Create($CallRules)) -AnalyzerPath $AnalyzerPath -WorkText $WorkText -ReplayPath $ReplayPath))
            {
                if($item.ContainsKey('Again')){ $again = $item.Again; continue }
                $plain = & $toPlain $item.Record
                $plain.Id = $item.Id
                $plain
            }
            return ConvertTo-Json -InputObject @{ Findings = @($found); Again = @($again) } -Depth 6 -Compress
        }
        $splat = & $restore ([System.Management.Automation.PSSerializer]::Deserialize($SplatText))
        $found = foreach($file in $SourceFile)
        {
            Invoke-ScriptAnalyzer -Path $file @splat -ErrorAction Stop | Sort-Object -Property Line, Column, RuleName, Message | ForEach-Object { & $toPlain $_ }
        }
        ConvertTo-Json -InputObject @{ Findings = @($found) } -Depth 6 -Compress
    }
    catch
    {
        ConvertTo-Json -InputObject @{ Error = ($_.Exception.Message -split "`r?`n")[0] } -Compress
    }
}

#Where a finding is, for one that came back from another process. PowerShell's own extent works its text out from the
#first and last lines, so one that spans lines would lose the lines between
class MFRuleExtent : System.Management.Automation.Language.IScriptExtent
{
    [string]$File
    [System.Management.Automation.Language.IScriptPosition]$StartScriptPosition
    [System.Management.Automation.Language.IScriptPosition]$EndScriptPosition
    [int]$StartLineNumber
    [int]$StartColumnNumber
    [int]$EndLineNumber
    [int]$EndColumnNumber
    [string]$Text
    [int]$StartOffset
    [int]$EndOffset
    [string] ToString(){ return $this.Text }
}

function ConvertTo-MFDiagnosticRecord
{
    #A finding that came back from another process as plain values, as the record PSScriptAnalyzer gave there, so a run
    #gives the same type, with the same values, however its rule sets ran
    PARAM([object]$Finding)
    $extent = $null
    if($Finding.Start -and $Finding.End)
    {
        $extent = [MFRuleExtent]@{
            File = $Finding.ScriptPath
            StartScriptPosition = [System.Management.Automation.Language.ScriptPosition]::new($Finding.ScriptPath, $Finding.Start.Line, $Finding.Start.Column, $Finding.Start.Text)
            EndScriptPosition = [System.Management.Automation.Language.ScriptPosition]::new($Finding.ScriptPath, $Finding.End.Line, $Finding.End.Column, $Finding.End.Text)
            StartLineNumber = $Finding.Start.Line
            StartColumnNumber = $Finding.Start.Column
            EndLineNumber = $Finding.End.Line
            EndColumnNumber = $Finding.End.Column
            Text = $Finding.Text
            StartOffset = $Finding.Start.Offset
            EndOffset = $Finding.End.Offset
        }
    }
    $corrections = [System.Collections.Generic.List[Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.CorrectionExtent]]::new()
    foreach($correction in @($Finding.Corrections))
    {
        if($correction){ $corrections.Add([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.CorrectionExtent]::new($correction.StartLine, $correction.EndLine, $correction.StartColumn, $correction.EndColumn, $correction.Text, $correction.File, $correction.Description)) }
    }
    #Set as a whole, as a list taken from an expression comes out as its items, which a record with one correction refuses
    $suggested = $null
    if($corrections.Count){ $suggested = $corrections }
    [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]::new(
        $Finding.Message, $extent, $Finding.RuleName, [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticSeverity]$Finding.Severity,
        $Finding.ScriptPath, $Finding.RuleSuppressionID, $suggested
    )
}

function Invoke-MFRuleSetScan
{
    #Runs one rule set over every source file, and turns the outcome into a status
    PARAM([hashtable]$RuleSet,[string[]]$SourceFile,[hashtable]$ParserNoise = @{})

    $found = [System.Collections.Generic.List[object]]::new()
    try
    {
        $splat = $RuleSet.Splat
        foreach($file in $SourceFile)
        {
            #-ErrorAction Stop as a rule that throws is otherwise only a printed error and zero findings
            #By column and rule as well as line, as PSScriptAnalyzer runs its rules at once, so two findings on one line
            #come back in either order
            Invoke-ScriptAnalyzer -Path $file @splat -ErrorAction Stop | Sort-Object -Property Line, Column, RuleName, Message | ForEach-Object { $found.Add($_) }
        }
    }
    catch
    {
        Set-MFRuleSetResult -RuleSet $RuleSet -ErrorText $_.Exception.Message
        return
    }
    Set-MFRuleSetResult -RuleSet $RuleSet -Finding $found.ToArray() -ParserNoise $ParserNoise
}

function Get-MFRuleModule
{
    #The one module a custom rule set is, or nothing for a folder with several, or with a manifest, which can load anything.
    #Its name must be its folder's, as PSScriptAnalyzer finds no rules in it otherwise, and says so
    PARAM([string]$Path)
    if(Test-Path -LiteralPath $Path -PathType Leaf){ return $Path }
    $files = @(Get-ChildItem -LiteralPath $Path -File -Recurse | Where-Object { $_.Extension -in '.psm1','.psd1' })
    if($files.Count -eq 1 -and $files[0].Extension -eq '.psm1' -and $files[0].BaseName -ceq $files[0].Directory.Name){ $files[0].FullName }
}

function Invoke-MFInRunspace
{
    #Runs a script block's text in another runspace of this process, so the rules' modules stay out of the session
    PARAM([System.Management.Automation.Runspaces.Runspace]$Runspace,[scriptblock]$ScriptBlock,[hashtable]$Parameter)
    $shell = [powershell]::Create()
    try
    {
        $shell.Runspace = $Runspace
        $null = $shell.AddScript("$ScriptBlock").AddParameters($Parameter)
        $shell.Invoke()
    }
    finally{ $shell.Dispose() }
}

function Set-MFRuleSetResult
{
    #Turns a scan's findings, or the error that stopped it, into the rule set's status, wherever the scan ran
    PARAM([hashtable]$RuleSet,[object[]]$Finding = @(),[string]$ErrorText,[hashtable]$ParserNoise = @{})

    if($ErrorText)
    {
        $RuleSet.Status = 'Failed'
        $RuleSet.Detail = ($ErrorText -split "`r?`n")[0]
        return
    }
    #Parser notes such as TypeNotFound come back with every rule set, but no rule set asked for them
    $findings = @($Finding | Where-Object { $_ -and !$ParserNoise.ContainsKey((Get-MFFindingKey $_)) })

    $RuleSet.Findings = $findings
    if($findings.Count -ge 1)
    {
        $RuleSet.Status = 'Findings'
    }
    elseif($RuleSet.Unconfirmed)
    {
        $RuleSet.Status = 'Unconfirmed'
        $RuleSet.Detail = "no Enable = `$true for $($RuleSet.Unconfirmed -join ', ')"
    }
    else
    {
        $RuleSet.Status = 'Clean'
    }
}

function ConvertTo-MFTableCell
{
    #Rule and exception text is not ours, so stop it breaking the table
    PARAM([string]$Text)
    (($Text -replace '\|','\|') -replace '\s+',' ').Trim()
}

function New-MFReport
{
    PARAM([object[]]$RuleSet,[int]$Top,[string]$AnalyzerVersion,[string]$AnalyzerSource,[string[]]$MustPass)

    #Matched by the Azure DevOps comment job to find this report's thread
    $marker = '<!-- moduleforge:project-rules -->'
    $title = '### 🧭 Project Rules'
    #The same runtime details as the Pester and PSScriptAnalyzer comments
    $footer = @(
        '<details><summary>ℹ️ Runtime info</summary>'
        ''
        "**PSScriptAnalyzer:** $AnalyzerVersion$(if($AnalyzerSource){" · $AnalyzerSource"})"
        "**PSVersion:** $($PSVersionTable.PSVersion.ToString()) $($PSVersionTable.PSEdition)"
        "**OS:** $($PSVersionTable.OS) $($PSVersionTable.Platform)"
        ''
        '</details>'
        ''
        '_This comment was generated automatically by the CI pipeline._'
    ) -join "`n"
    #Said wherever SecretsScan ran, clean or not, so a clean result isn't read as the repository having no secrets: the
    #rules read the module's PowerShell code, not its resources, data files, tests, workflows or history
    $secretsScope = if($RuleSet.Name -contains 'SecretsScan')
    {
        "_⚠️ Warning: SecretsScan only covers the module's PowerShell code. Use a second secret scanner for the whole repository._"
        ''
    }

    if(!($RuleSet.Where{$_.Status -ne 'Clean'}))
    {
        $cleanNames = ($RuleSet.Name | ForEach-Object { '`{0}`' -f $_ }) -join ', '
        return @(
            $marker
            $title
            ''
            "✅ All rule sets clean: $cleanNames"
            ''
            #Such as Compatibility with nothing to check, so clean isn't read as checked
            $RuleSet.Where{ $_.Detail }.ForEach{ "_$($_.Name): $(ConvertTo-MFTableCell $_.Detail)._"; '' }
            $secretsScope
            $footer
            ''
        ) -join "`n"
    }

    #The sets whose findings fail the check, as projectRulesMustPass names them
    $named = @(foreach($set in $RuleSet){ if($set.Name -in $MustPass){ $set.Name } })
    $statusText = @{
        Clean = {param($item) if($item.Detail){ "✅ Clean: $(ConvertTo-MFTableCell $item.Detail)" }else{ '✅ Clean' }}
        Findings = {'⚠️ Findings'}
        Unconfirmed = {param($item) "⚠️ May not have run: $(ConvertTo-MFTableCell $item.Detail)"}
        NotRun = {param($item) "❌ Not run: $(ConvertTo-MFTableCell $item.Detail)"}
        Failed = {param($item) "❌ Failed: $(ConvertTo-MFTableCell $item.Detail)"}
    }

    $sections = foreach($item in $RuleSet.Where{$_.Status -eq 'Findings'})
    {
        #With one rule its name adds nothing to the status table, so show what it found instead
        $byMessage = @($item.Findings.RuleName | Sort-Object -Unique).Count -eq 1
        $groupBy = if($byMessage){'Message'}else{'RuleName'}
        $topItems = $item.Findings | Group-Object -Property $groupBy | Sort-Object -Property @{Expression='Count';Descending=$true},'Name' | Select-Object -First $Top
        $topFiles = $item.Findings | Group-Object -Property 'ScriptName' | Sort-Object -Property @{Expression='Count';Descending=$true},'Name' | Select-Object -First $Top
        ''
        "#### $($item.Name)"
        ''
        "|$(if($byMessage){'Finding'}else{'Rule'})|Occurrence|"
        '|-|-|'
        $topItems.ForEach{ "|$(ConvertTo-MFTableCell $_.Name)|$($_.Count)|" }
        ''
        '|Filename|Findings|'
        '|-|-|'
        $topFiles.ForEach{ "|$($_.Name)|$($_.Count)|" }
    }

    #First, as a possible secret matters whatever the settings say, and the check itself is green when they don't name it
    $secrets = @($RuleSet.Where{ $_.Name -eq 'SecretsScan' }.ForEach{ $_.Findings }).Count
    $secretsLead = if($secrets)
    {
        $outcome = if('SecretsScan' -in $named){ 'They fail the check.' }else{ 'The check still passes. To have them fail it, run `Update-MFProject -ProjectRulesMustPass SecretsScan`.' }
        "⚠️ **SecretsScan found $secrets possible secret$(if($secrets -ne 1){ 's' }) in the code.** $outcome Revoke any that's real, as removing it leaves it in the history."
        ''
    }

    @(
        $marker
        $title
        ''
        if($secretsLead){ $secretsLead }
        $(if($named){ "_Your project's own standards. Findings in $(($named | ForEach-Object { '`{0}`' -f $_ }) -join ', ') fail the check, as projectRulesMustPass names them. The rest are advisory._" }else{ "_Your project's own standards. Advisory only._" })
        ''
        '|Rule set|Type|Status|Findings|'
        '|-|-|-|-|'
        $RuleSet.ForEach{ "|$($_.Name)|$($_.Type)|$(& $statusText[$_.Status] $_)|$(if($_.Status -in 'NotRun','Failed'){'-'}else{@($_.Findings).Count})|" }
        $sections
        ''
        "_Up to $Top items per table. See the workflow output for line numbers._"
        ''
        $secretsScope
        $footer
        ''
    ) -join "`n"
}

if(!$ProjectPath)
{
    # Walk up from this script's directory to find moduleForgeConfig.xml
    $searchPath = $PSScriptRoot
    while($searchPath)
    {
        if(Get-ChildItem -LiteralPath $searchPath -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq 'moduleForgeConfig.xml' })
        {
            $ProjectPath = $searchPath
            break
        }
        $parent = Split-Path $searchPath -Parent
        if($parent -eq $searchPath){ break }
        $searchPath = $parent
    }
    if(!$ProjectPath)
    {
        throw "Unable to locate 'moduleForgeConfig.xml' in '$PSScriptRoot' or any parent directory. Is this a ModuleForge project?"
    }
}
Write-Verbose "Project root: $ProjectPath"

$noRuleSets = [PSCustomObject]@{
    HasRuleSets = $false
    ThreadStatus = $null
    Report = $null
    RuleSets = @()
    Files = 0
}

$rulesFolder = Get-MFChildFolder -Path $ProjectPath -Name 'PSScriptAnalyzer'
if(!$rulesFolder)
{
    Write-Verbose 'No PSScriptAnalyzer folder, nothing to run'
    return $noRuleSets
}

#Found first and run later, so a project with nothing to run never installs anything. Each is a hashtable of the
#file or folder and its Target: Source, or Tests for the ones in testRules, which check *.Tests.ps1 files instead
$settingsFiles = [System.Collections.Generic.List[hashtable]]::new()
$customRules = [System.Collections.Generic.List[hashtable]]::new()
$testRulesFolder = Get-MFChildFolder -Path $rulesFolder.FullName -Name 'testRules'
$places = @(
    @{ Settings = $rulesFolder; Custom = (Get-MFChildFolder -Path $rulesFolder.FullName -Name 'rules'); Target = 'Source' }
    if($testRulesFolder){ @{ Settings = $testRulesFolder; Custom = $testRulesFolder; Target = 'Tests' } }
)
foreach($place in $places)
{
    Get-ChildItem -LiteralPath $place.Settings.FullName -File | Where-Object { $_.Extension -eq '.psd1' } | ForEach-Object {
        $settingsFiles.Add(@{ Item = $_; Target = $place.Target })
    }
    if(!$place.Custom){ continue }
    Get-ChildItem -LiteralPath $place.Custom.FullName | Where-Object {
        if($_.PSIsContainer)
        {
            Get-ChildItem -LiteralPath $_.FullName -File -Recurse | Where-Object { $_.Extension -in '.psm1','.psd1' }
        }
        else
        {
            $_.Extension -eq '.psm1'
        }
    } | ForEach-Object { $customRules.Add(@{ Item = $_; Target = $place.Target }) }
}

if(($settingsFiles.Count + $customRules.Count) -lt 1)
{
    Write-Verbose 'No active files in the PSScriptAnalyzer folder, nothing to run'
    return $noRuleSets
}

$analyzerSource = 'already installed'
$analyzerImportVersion = $null
if($InstallPSScriptAnalyzer)
{
    #The shared installer pins PSScriptAnalyzer to BuildDependencies.psd1, as the other workflows do
    $sharedInstaller = Join-Path -Path $PSScriptRoot -ChildPath 'Install-MFBuildDependencies.ps1'
    if(Test-Path -LiteralPath $sharedInstaller)
    {
        $installed = & $sharedInstaller -ProjectPath $ProjectPath -Name PSScriptAnalyzer
        $analyzerImportVersion = $installed.ModuleVersion
        $analyzerSource = $installed.Description
    }
    else
    {
        #Only if there is something newer. Reinstalling the version a runner already has warns that it is in use
        $installed = Get-Module -ListAvailable -Name PSScriptAnalyzer | Sort-Object -Property Version -Descending | Select-Object -First 1
        if(!$installed -or $installed.Version -lt [version](Find-Module -Name PSScriptAnalyzer).Version)
        {
            Install-Module -Name PSScriptAnalyzer -Force -SkipPublisherCheck -Scope CurrentUser
        }
        $analyzerSource = 'latest from PSGallery'
    }
}
if(!(Get-Module -ListAvailable -Name PSScriptAnalyzer))
{
    throw 'PSScriptAnalyzer must be installed to run project rules. Use -InstallPSScriptAnalyzer to install it.'
}
if($analyzerImportVersion)
{
    #Exactly the version the installer resolved, so a newer copy elsewhere can't take its place
    Import-Module PSScriptAnalyzer -RequiredVersion $analyzerImportVersion -ErrorAction Stop
}
else
{
    Import-Module PSScriptAnalyzer
}
$analyzerVersion = (Get-Module PSScriptAnalyzer | Sort-Object -Property Version -Descending | Select-Object -First 1).Version.ToString()
$knownRules = @((Get-ScriptAnalyzerRule).RuleName)

$sourceFolders = 'functions','public','private','classes','enums','validationClasses'
$sourcePath = Get-MFChildFolder -Path $ProjectPath -Name 'source'
$scriptFiles = @(foreach($folder in $sourceFolders)
{
    $found = if($sourcePath){ Get-MFChildFolder -Path $sourcePath.FullName -Name $folder }
    if($found)
    {
        Get-ChildItem -LiteralPath $found.FullName -File -Recurse | Where-Object { $_.Extension -eq '.ps1' }
    }
})
$sourceFiles = @($scriptFiles | Where-Object { $_.Name -notmatch '\.(Tests|Skip)\.ps1$' } | ForEach-Object { $_.FullName })
#Tests beside the source, in the types' folders too, and in the tests folder
$testsFolder = Get-MFChildFolder -Path $ProjectPath -Name 'tests'
$testFiles = @(
    @($scriptFiles) + @(if($testsFolder){ Get-ChildItem -LiteralPath $testsFolder.FullName -File -Recurse }) |
        Where-Object { $_ -and $_.Name -match '\.Tests\.ps1$' } | ForEach-Object { $_.FullName }
)
if($PSBoundParameters.ContainsKey('Path'))
{
    $wanted = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach($item in $Path.Where{ $_ })
    {
        #Full paths, as .NET resolves a relative one from the process's folder, not the project's
        $null = $wanted.Add([System.IO.Path]::GetFullPath($item, $ProjectPath))
    }
    $sourceFiles = @($sourceFiles.Where{ $wanted.Contains([System.IO.Path]::GetFullPath($_)) })
    $testFiles = @($testFiles.Where{ $wanted.Contains([System.IO.Path]::GetFullPath($_)) })
}
Write-Verbose "Source files: $($sourceFiles.Count). Test files: $($testFiles.Count)"
$filesFor = @{ Source = $sourceFiles; Tests = $testFiles }

$ruleSets = [System.Collections.Generic.List[hashtable]]::new()
#Read once, when a settings file first needs it
$minimumPsVersion = $null

foreach($entry in $settingsFiles)
{
    $file = $entry.Item
    $type = if($entry.Target -eq 'Tests'){ 'Test settings' }else{ 'Settings' }
    $ruleSet = @{ Name = $file.BaseName; Type = $type; Target = $entry.Target; Status = 'NotRun'; Detail = $null; Unconfirmed = @(); Findings = @(); Splat = $null }
    $ruleSets.Add($ruleSet)
    try
    {
        $settings = Import-PowerShellDataFile -LiteralPath $file.FullName -ErrorAction Stop
    }
    catch
    {
        $ruleSet.Detail = "unable to read $($file.Name)"
        continue
    }

    $ruleNames = @(@($settings.IncludeRules) + @(if($settings.Rules){ $settings.Rules.Keys }) | Where-Object { $_ } | Sort-Object -Unique)
    if($ruleNames.Count -lt 1)
    {
        $ruleSet.Detail = 'it does not name any rules'
        continue
    }

    #Exact names only. This catches a typo, a wildcard, or a PSScriptAnalyzer too old to have the rule
    $unknownRules = @($ruleNames.Where{ $_ -notin $knownRules })
    if($unknownRules)
    {
        $ruleSet.Detail = "$($unknownRules -join ', ') not found"
        continue
    }

    #Default-off rules need Enable, and PSScriptAnalyzer can't say which rules those are, so this only flags
    #the rule set if it finds nothing
    $ruleSet.Unconfirmed = @($ruleNames.Where{ !($settings.Rules -and $settings.Rules[$_] -and $settings.Rules[$_].Enable) })

    #The compatibility rules check against the project's MinimumPsVersion, unless the settings name their own targets
    $targetKey = @{ PSUseCompatibleSyntax = 'TargetVersions'; PSUseCompatibleCommands = 'TargetProfiles'; PSUseCompatibleTypes = 'TargetProfiles' }
    $compatible = @($ruleNames.Where{ $targetKey.ContainsKey($_) -and !($settings.Rules -and $settings.Rules[$_] -and $settings.Rules[$_][$targetKey[$_]]) })
    if($compatible)
    {
        if(!$minimumPsVersion){ $minimumPsVersion = Get-MFMinimumPsVersion -ProjectPath $ProjectPath }
        if(!$minimumPsVersion)
        {
            $ruleSet.Detail = 'no MinimumPsVersion in moduleForgeConfig.xml to check against'
            continue
        }
        if(!$settings.Rules){ $settings.Rules = @{} }
        #PSScriptAnalyzer knows of no syntax added after PowerShell 7.0, and has a profile only for some versions
        $nothingToCheck = @(foreach($rule in $compatible)
        {
            if(!$settings.Rules[$rule]){ $settings.Rules[$rule] = @{} }
            $target = if($rule -eq 'PSUseCompatibleSyntax')
            {
                if($minimumPsVersion -lt [version]'7.0'){ "$($minimumPsVersion.Major).$($minimumPsVersion.Minor)" }
            }
            else
            {
                Get-MFCompatibilityProfile -Minimum $minimumPsVersion
            }
            if($target){ $settings.Rules[$rule][$targetKey[$rule]] = @($target) }else{ $rule }
        })
        if($nothingToCheck)
        {
            $ruleNames = @($ruleNames.Where{ $_ -notin $nothingToCheck })
            $ruleSet.Unconfirmed = @($ruleSet.Unconfirmed.Where{ $_ -notin $nothingToCheck })
            foreach($rule in $nothingToCheck){ $settings.Rules.Remove($rule) }
            Write-Verbose "$($file.Name): nothing to check for $($nothingToCheck -join ', ') against PowerShell $minimumPsVersion"
        }
        if($ruleNames.Count -lt 1)
        {
            #Said in the report, so a clean result isn't mistaken for code checked and found compatible
            $ruleSet.Status = 'Clean'
            $ruleSet.Detail = "nothing to check, as MinimumPsVersion is $minimumPsVersion and PSScriptAnalyzer knows of no changes after PowerShell 7.0"
            continue
        }
    }

    #An explicit rule list is what keeps the default rules out
    #A loop, not 'a','b','c'.ForEach{}, which only acts on the last name and writes the others to the output
    foreach($key in 'IncludeDefaultRules','CustomRulePath','RecurseCustomRulePath')
    {
        $settings.Remove($key)
    }
    $settings.IncludeRules = [string[]]$ruleNames
    $ruleSet.Splat = @{ Settings = $settings }
}

foreach($entry in $customRules)
{
    $item = $entry.Item
    $ruleSets.Add(@{
        Name = $item.BaseName
        Type = if($entry.Target -eq 'Tests'){ 'Test rules' }else{ 'Custom rules' }
        Target = $entry.Target
        Status = 'NotRun'
        Detail = $null
        Unconfirmed = @()
        Findings = @()
        #The empty Settings stops a settings file beside a source file bringing the default rules back
        Splat = @{ CustomRulePath = $item.FullName; RecurseCustomRulePath = $true; Settings = @{} }
    })
}

#PSScriptAnalyzer reports some parser notes, such as TypeNotFound for a class defined in another file, whatever
#rules run. A rule name that matches nothing returns only those notes, so they can be removed from each rule set
$parserNoise = @{}
#Only the files a rule set checks: test files only when there is a rule set for them
$checkedFiles = @(@($ruleSets | ForEach-Object { $_.Target }) | Sort-Object -Unique | ForEach-Object { $filesFor[$_] })
if($ruleSets.Where{ $_.Splat })
{
    foreach($file in $checkedFiles)
    {
        Invoke-ScriptAnalyzer -Path $file -Settings @{ IncludeRules = @('MFNoRuleMatchesThisName') } -ErrorAction SilentlyContinue | ForEach-Object {
            $parserNoise[(Get-MFFindingKey $_)] = $true
        }
    }
}

$showRuleSet = {
    PARAM([hashtable]$RuleSet)
    Write-Information "$($RuleSet.Name): $($RuleSet.Status) $(if($RuleSet.Detail){"- $($RuleSet.Detail)"}else{"($(@($RuleSet.Findings).Count))"})"
    $RuleSet.Findings.ForEach{ Write-Information "  $($_.ScriptName):$($_.Line) [$($_.RuleName)] $($_.Message)" }
}

#By its manifest, which adds each finding's Line and Column. The module's own Path is its code alone, without them
$analyzerPath = Join-Path -Path (Get-Module PSScriptAnalyzer | Sort-Object -Property Version -Descending | Select-Object -First 1).ModuleBase -ChildPath 'PSScriptAnalyzer.psd1'
$replayPath = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "MFReplay-$([guid]::NewGuid().ToString('N')).psm1"
$ruleRunspace = $null
$running = @{}
try
{
    #The custom rule sets whose rules are called directly, by their number in $ruleSets, each with its module
    $direct = [ordered]@{}
    for($id = 0; $id -lt $ruleSets.Count; $id++)
    {
        if(!$ruleSets[$id].Splat -or !$ruleSets[$id].Splat.CustomRulePath){ continue }
        $module = Get-MFRuleModule -Path $ruleSets[$id].Splat.CustomRulePath
        if($module){ $direct["$id"] = $module }
        else{ Write-Verbose "$($ruleSets[$id].Name): runs through PSScriptAnalyzer, as it isn't one module named for its folder" }
    }
    if($direct.Count)
    {
        try
        {
            Set-Content -LiteralPath $replayPath -Value $replayRule -Encoding utf8 -ErrorAction Stop
            $ruleRunspace = [runspacefactory]::CreateRunspace()
            $ruleRunspace.Open()
            $setText = ConvertTo-Json -InputObject @($direct.Keys | ForEach-Object { @{ Id = [int]$_; Module = $direct[$_] } }) -Compress
            foreach($item in (Invoke-MFInRunspace -Runspace $ruleRunspace -ScriptBlock $findUncallable -Parameter @{ SetText = $setText }))
            {
                Write-Verbose "$($ruleSets[$item.Id].Name): runs through PSScriptAnalyzer, as $($item.Reason)"
                $direct.Remove("$($item.Id)")
            }
        }
        catch
        {
            Write-Verbose "Unable to call the rules directly, so they run through PSScriptAnalyzer: $($_.Exception.Message)"
            $direct.Clear()
        }
    }

    #Several processes only when it saves time: one takes a second or two to start and load PSScriptAnalyzer, which a few
    #scans don't repay. -ThrottleLimit 2 or more asks for it whatever the size
    $scans = 0
    $directScans = 0
    for($id = 0; $id -lt $ruleSets.Count; $id++)
    {
        if(!$ruleSets[$id].Splat){ continue }
        $count = @($filesFor[$ruleSets[$id].Target]).Count
        $scans += $count
        if($direct.Contains("$id")){ $directScans += $count }
    }
    $atOnce = if($ThrottleLimit -ge 1){ $ThrottleLimit }
        elseif($scans -ge 300){ [Math]::Max([Environment]::ProcessorCount, 2) }
        else{ 1 }

    #The files for the direct rule sets, shared out by size, so each process has about as much to do
    $directTargets = @($direct.Keys | ForEach-Object { $ruleSets[[int]$_].Target } | Sort-Object -Unique)
    $directFiles = @($directTargets | ForEach-Object { $filesFor[$_] }).Count
    #Unasked, no more processes than there are scans to repay starting them
    $shares = [Math]::Min($atOnce, $directFiles)
    if($ThrottleLimit -eq 0){ $shares = [Math]::Min($shares, [int][Math]::Ceiling($directScans / 150)) }
    $shares = [Math]::Max($shares, 1)
    $shareFiles = @(for($share = 0; $share -lt $shares; $share++){ @{ Source = [System.Collections.Generic.List[string]]::new(); Tests = [System.Collections.Generic.List[string]]::new() } })
    foreach($target in $directTargets)
    {
        $position = 0
        foreach($file in ($filesFor[$target] | Sort-Object -Property { [System.IO.FileInfo]::new($_).Length } -Descending))
        {
            #Forwards, then backwards, so the first share isn't given the largest every time
            $turn = $position % $shares
            if([Math]::Floor($position / $shares) % 2){ $turn = $shares - 1 - $turn }
            $shareFiles[$turn][$target].Add($file)
            $position++
        }
    }
    $waiting = [System.Collections.Generic.Queue[hashtable]]::new()
    if($directFiles)
    {
        foreach($files in $shareFiles)
        {
            $work = @(foreach($target in $directTargets)
            {
                if($files[$target].Count)
                {
                    @{ Files = @($files[$target]); Sets = @($direct.Keys.Where{ $ruleSets[[int]$_].Target -eq $target }.ForEach{ @{ Id = [int]$_; Module = $direct[$_] } }) }
                }
            })
            $waiting.Enqueue(@{ WorkText = (ConvertTo-Json -InputObject $work -Depth 5 -Compress) })
        }
    }
    foreach($ruleSet in $ruleSets)
    {
        if($ruleSet.Splat -and !$direct.Contains("$($ruleSets.IndexOf($ruleSet))")){ $waiting.Enqueue(@{ RuleSet = $ruleSet }) }
    }
    if($waiting.Count -lt 2){ $atOnce = 1 }
    $atOnce = [Math]::Min($atOnce, [Math]::Max($waiting.Count, 1))
    Write-Verbose "$(@($ruleSets.Where{ $_.Splat }).Count) rule sets to run, $($direct.Count) of them called directly, $scans scans, $atOnce at once"

    #What the direct rule sets have found so far, and the ones to run through PSScriptAnalyzer after all
    $directFound = @{}
    foreach($id in $direct.Keys){ $directFound[[int]$id] = [System.Collections.Generic.List[object]]::new() }
    $again = [System.Collections.Generic.HashSet[int]]::new()
    $sharesLeft = $waiting.Where{ $_.WorkText }.Count
    $finished = @{}
    $shown = 0
    #Runs one item in this process: a share of the files in the rules' own runspace, or a rule set through PSScriptAnalyzer
    $runHere = {
        PARAM([hashtable]$Item)
        if($Item.RuleSet)
        {
            Invoke-MFRuleSetScan -RuleSet $Item.RuleSet -SourceFile $filesFor[$Item.RuleSet.Target] -ParserNoise $parserNoise
            return
        }
        try
        {
            foreach($result in (Invoke-MFInRunspace -Runspace $ruleRunspace -ScriptBlock $callRules -Parameter @{ AnalyzerPath = $analyzerPath; WorkText = $Item.WorkText; ReplayPath = $replayPath }))
            {
                if($result.ContainsKey('Again')){ foreach($id in $result.Again){ $null = $again.Add($id) } }
                else{ $directFound[$result.Id].Add($result.Record) }
            }
        }
        catch
        {
            Write-Verbose "Unable to call the rules directly, so they run through PSScriptAnalyzer: $($_.Exception.Message)"
            foreach($id in $directFound.Keys){ $null = $again.Add($id) }
        }
    }
    while($waiting.Count -or $running.Count)
    {
        $done = [System.Collections.Generic.List[hashtable]]::new()
        while($waiting.Count -and $running.Count -lt $atOnce)
        {
            $item = $waiting.Dequeue()
            $job = $null
            if($atOnce -gt 1)
            {
                $job = try
                {
                    #From the temp folder, as Start-Job can't start in a folder whose name has brackets. Every path it's given is full
                    Start-Job -ScriptBlock $scanInJob -WorkingDirectory ([System.IO.Path]::GetTempPath()) -ErrorAction Stop -ArgumentList @(
                        $analyzerPath
                        $(if($item.RuleSet){ [System.Management.Automation.PSSerializer]::Serialize($item.RuleSet.Splat, 10) }else{ '' })
                        ,[string[]]@(if($item.RuleSet){ $filesFor[$item.RuleSet.Target] })
                        "$callRules"
                        "$($item.WorkText)"
                        $replayPath
                    )
                }
                catch
                {
                    Write-Verbose "$(if($item.RuleSet){ $item.RuleSet.Name }else{ 'A share of the files' }): unable to start a process for it, so it runs here: $($_.Exception.Message)"
                    $null
                }
            }
            if($job){ $running[$job.Id] = @{ Job = $job; Item = $item } }
            else
            {
                & $runHere $item
                $done.Add($item)
                #Shown before the next one starts, when they run one after another
                if($atOnce -lt 2){ break }
            }
        }
        if(!$done.Count -and $running.Count)
        {
            $finishedJob = Wait-Job -Job @($running.Values.Job) -Any
            $item = $running[$finishedJob.Id].Item
            $text = @(Receive-Job -Job $finishedJob -ErrorAction SilentlyContinue | Where-Object { $_ -is [string] }) | Select-Object -Last 1
            Remove-Job -Job $finishedJob -Force
            $running.Remove($finishedJob.Id)
            $scan = try{ ConvertFrom-Json -InputObject "$text" -ErrorAction Stop }catch{ $null }
            if($scan -and $item.RuleSet)
            {
                if($scan.Error){ Set-MFRuleSetResult -RuleSet $item.RuleSet -ErrorText $scan.Error }
                else{ Set-MFRuleSetResult -RuleSet $item.RuleSet -Finding @($scan.Findings | Where-Object { $_ } | ForEach-Object { ConvertTo-MFDiagnosticRecord -Finding $_ }) -ParserNoise $parserNoise }
            }
            elseif($scan -and !$scan.Error)
            {
                foreach($id in $scan.Again){ $null = $again.Add([int]$id) }
                foreach($finding in $scan.Findings){ if($finding){ $directFound[[int]$finding.Id].Add((ConvertTo-MFDiagnosticRecord -Finding $finding)) } }
            }
            else
            {
                #The process gave nothing to read, so the scan runs here, where an error can be seen
                Write-Verbose "$(if($item.RuleSet){ $item.RuleSet.Name }else{ 'A share of the files' }): its process gave no result, so it runs here"
                & $runHere $item
            }
            $done.Add($item)
        }
        foreach($item in $done)
        {
            if($item.RuleSet){ $finished[$ruleSets.IndexOf($item.RuleSet)] = $true; continue }
            $sharesLeft--
            if($sharesLeft){ continue }
            #Every share is in: each rule set's findings, by file and then by place, as if it had run alone
            $order = @{}
            foreach($file in $checkedFiles){ $order["$file"] = $order.Count }
            foreach($id in @($direct.Keys))
            {
                $ruleSet = $ruleSets[[int]$id]
                if($again.Contains([int]$id))
                {
                    Write-Verbose "$($ruleSet.Name): runs through PSScriptAnalyzer, as calling its rules directly gave an error"
                    Invoke-MFRuleSetScan -RuleSet $ruleSet -SourceFile $filesFor[$ruleSet.Target] -ParserNoise $parserNoise
                }
                else
                {
                    $sorted = @($directFound[[int]$id] | Sort-Object -Stable -Property @{ Expression = { $order["$($_.ScriptPath)"] } }, Line, Column, RuleName, Message)
                    Set-MFRuleSetResult -RuleSet $ruleSet -Finding $sorted -ParserNoise $parserNoise
                }
                $finished[[int]$id] = $true
            }
        }
        #Each rule set's lines as soon as every one before it is done, so they read in the same order every run
        while($shown -lt $ruleSets.Count -and (!$ruleSets[$shown].Splat -or $finished[$shown]))
        {
            & $showRuleSet $ruleSets[$shown]
            $shown++
        }
    }
    #What's left: a rule set with no files to check, which is clean. Any other never ran, which isn't
    for(; $shown -lt $ruleSets.Count; $shown++)
    {
        if($ruleSets[$shown].Splat -and !$finished[$shown])
        {
            Set-MFRuleSetResult -RuleSet $ruleSets[$shown] -ErrorText $(if(@($filesFor[$ruleSets[$shown].Target]).Count){ 'it never ran' })
        }
        & $showRuleSet $ruleSets[$shown]
    }
}
finally
{
    #Only if the run was stopped part way
    foreach($entry in @($running.Values)){ Remove-Job -Job $entry.Job -Force -ErrorAction SilentlyContinue }
    if($ruleRunspace){ $ruleRunspace.Dispose() }
    Remove-Item -LiteralPath $replayPath -Force -ErrorAction Ignore
}
#MustPass: whether -MustPass names the set, so its findings fail the check
$results = @($ruleSets | Sort-Object -Property { $_.Name } | ForEach-Object { $_.MustPass = $_.Name -in $MustPass; [PSCustomObject]$_ })
$report = New-MFReport -RuleSet $results -Top $Top -AnalyzerVersion $analyzerVersion -AnalyzerSource $analyzerSource -MustPass $MustPass
if($ReportPath)
{
    $report | Out-File -FilePath $ReportPath -Encoding UTF8
}

[PSCustomObject]@{
    HasRuleSets = $true
    ThreadStatus = if($results.Where{$_.Status -ne 'Clean'}){'active'}else{'closed'}
    Report = $report
    RuleSets = $results
    Files = $checkedFiles.Count
}
