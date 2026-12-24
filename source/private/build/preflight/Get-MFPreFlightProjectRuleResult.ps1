function Get-MFPreFlightProjectRuleResult
{

    <#
        .SYNOPSIS
            Preflight's Project Rules check: runs the project's own rule sets in a new process, on every file or those changed.

        .DESCRIPTION
            One of Invoke-MFPreFlight's checks, run in its own function so each can be read and tested alone. Returns the
            check's result, made with the context's NewResult. The context is the run's shared state, which
            Invoke-MFPreFlight builds once. This check reads:
                - Root, the project root, or the snapshot being checked
                - ConfigFile, the config file name
                - NewResult, the script block that makes a result
                - TestScope, All, Changed or Affected
                - GetTestSince, the script block that finds what to compare the files with
                - Quote, the script block that quotes text for a script
                - OnOutput, the script block that shows a check's last line
                - ProjectRoot, the project's own root, even when Root is a snapshot. Root when it's missing
            The Detail gives each rule set's first 20 findings. When a set has more, every finding is saved with
            Save-MFPreFlightDetail, and the Detail names the file.

        .EXAMPLE
            Get-MFPreFlightProjectRuleResult -Context $context

            #### DESCRIPTION
            Run the ProjectRules check with the run's shared state, and return its result.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The run's shared state, from Invoke-MFPreFlight
        [Parameter(Mandatory)]
        [hashtable]$Context
    )
    process{
        $step = 'ProjectRules'
        $root = $Context.Root
        $ConfigFile = $Context.ConfigFile
        $newResult = $Context.NewResult
        $TestScope = $Context.TestScope
        $getSince = $Context.GetTestSince
        $quote = $Context.Quote
        $onOutput = $Context.OnOutput
        #The project's own root, not a snapshot's, names the file every finding is saved to
        $detailRoot = if($Context.ProjectRoot){ $Context.ProjectRoot }else{ $root }
        Write-Verbose "Running the Project Rules in $root, scope $TestScope"
        $script = Join-Path -Path $root -ChildPath 'scripts' -AdditionalChildPath 'Invoke-MFProjectRules.ps1'
        if(!(Test-Path -LiteralPath $script))
        {
            & $newResult $step 'Skipped' 'scripts/Invoke-MFProjectRules.ps1 is missing. Update-MFProjectTemplate adds it' -Suggestion 'Update-MFProjectTemplate'
            return
        }
        #-TestScope Changed or Affected: only the files changed, as each rule looks at one file at a time
        $pathList = '$null'
        $since = @{ Base = $null }
        if($TestScope -in 'Changed','Affected')
        {
            try{
                Push-Location -LiteralPath $root
                $since = & $getSince
            }catch{
                $since = @{ Base = $null }
            }finally{
                Pop-Location
            }
            if($since.Base)
            {
                $changed = @((Get-MFChangedTest -ModulePath $root -Since $since.Base -To $since.To).ChangedFiles)
                $pathList = "@($(($changed | ForEach-Object { & $quote $_ }) -join ','))"
            }
        }
        $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onOutput -Script @"
if(!(Get-Module -ListAvailable -Name PSScriptAnalyzer)){ `$result = @{ NotAvailable = `$true }; return }
`$arguments = @{ ProjectPath = $(& $quote $root) }
`$pathList = $pathList
#A copy of the script from before -Path checks every file
`$scoped = `$null -ne `$pathList -and (Get-Command -Name $(& $quote $script)).Parameters.ContainsKey('Path')
if(`$scoped){ `$arguments.Path = [string[]]`$pathList }
`$r = & $(& $quote $script) @arguments
#Every finding, with its path from the project root
`$entry = {
    param(`$Finding)
    `$at = if(`$Finding.ScriptPath){ [IO.Path]::GetRelativePath(`$PWD.ProviderPath, `$Finding.ScriptPath).Replace('\', '/') }else{ "`$(`$Finding.ScriptName)" }
    @{ Path = `$at; Line = `$Finding.Line; RuleName = "`$(`$Finding.RuleName)"; Severity = "`$(`$Finding.Severity)"; Message = "`$(`$Finding.Message)" }
}
`$result = @{ HasRuleSets = [bool]`$r.HasRuleSets; Scoped = `$scoped; Files = `$r.Files; RuleSets = @(`$r.RuleSets | ForEach-Object { @{ Name = `$_.Name; Status = "`$(`$_.Status)"; Findings = @(`$_.Findings).Count; All = @(`$_.Findings | ForEach-Object { & `$entry `$_ }) } }) }
"@
        if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; return }
        if($run.NotAvailable){ & $newResult $step 'Skipped' 'PSScriptAnalyzer isn''t installed. Install-PSResource PSScriptAnalyzer adds it' -Suggestion 'Install-PSResource PSScriptAnalyzer'; return }
        if(!$run.HasRuleSets){ & $newResult $step 'Skipped' 'The project has no Project Rules. Add-MFProjectRules adds them' -Suggestion 'Add-MFProjectRules'; return }
        $scopeNote = if($TestScope -notin 'Changed','Affected'){ '' }
            elseif(!$since.Base){ '. Every file, as there was nothing to compare the changes with' }
            elseif(!$run.Scoped){ '. Every file, as scripts/Invoke-MFProjectRules.ps1 is from before -Path. Update-MFProjectTemplate brings it up to date' }
            else{ ". Only the $($run.Files) $(if($run.Files -eq 1){ 'file' }else{ 'files' }) changed $($since.From)" }
        if($run.Scoped -and !$run.Files)
        {
            & $newResult $step 'Skipped' "No files the rules check changed $($since.From)"
            return
        }
        #Each rule set's first 20 findings. When a set has more, every finding is saved to a file the Detail names, so
        #they can be read without running the rules again
        $shown = 20
        $all = @(foreach($set in @($run.RuleSets)){ foreach($finding in @($set.All)){ [PSCustomObject][ordered]@{ RuleSet = $set.Name; Path = $finding.Path; Line = $finding.Line; RuleName = $finding.RuleName; Severity = $finding.Severity; Message = $finding.Message } } })
        $cut = @($run.RuleSets).Where({ @($_.All).Count -gt $shown })
        $savedTo = Save-MFPreFlightDetail -ProjectRoot $detailRoot -Step $step -Finding $(if($cut){ $all })
        $sets = @(foreach($set in @($run.RuleSets))
        {
            $findings = @($set.All)
            $where = @($findings | Select-Object -First $shown | ForEach-Object {
                '{0}{1} {2}: {3}' -f $_.Path, $(if($_.Line){ ":$($_.Line)" }), $_.RuleName, ("$($_.Message)" -split '\r?\n')[0]
            }) + @(if($findings.Count -gt $shown){ "and $($findings.Count - $shown) more, with every finding in $savedTo" })
            [PSCustomObject]@{ Name = $set.Name; Status = $set.Status; Findings = $set.Findings; Where = $where }
        })
        #Findings are advisory, but for the sets the project's projectRulesMustPass setting names, which fail the check
        #unless they come back clean, as the Project Rules workflow's check does. A named set that didn't run fails too
        $mustPass = @((Get-MFCheckSetting -ModulePath $root -ConfigFile $ConfigFile).ProjectRulesMustPass)
        $blocking = @($sets.Where({ $_.Status -ne 'Clean' -and $_.Name -in $mustPass }).Name)
        $missing = @($mustPass.Where({ $_ -notin $sets.Name }))
        $status = if($sets.Status -contains 'Failed' -or $blocking -or $missing){ 'Failed' }elseif($sets.Where({ $_.Status -ne 'Clean' })){ 'Findings' }else{ 'Passed' }
        $summary = ($sets | ForEach-Object { if($_.Status -eq 'Findings'){ "$($_.Name) $($_.Findings)" }else{ "$($_.Name) $($_.Status)" } }) -join ', '
        if($blocking){ $summary += ". Fails the check, as projectRulesMustPass names $($blocking -join ', ')" }
        if($missing){ $summary += ". Fails the check, as projectRulesMustPass names $($missing -join ', '), which didn't run" }
        #Said whenever SecretsScan ran, clean or not, so a clean result isn't read as the repository having no secrets
        $secretsNote = if($sets.Name -contains 'SecretsScan'){ ". SecretsScan only covers the module's PowerShell code: use a second secret scanner for the whole repository" }
        & $newResult $step $status "$summary$scopeNote$secretsNote" $sets
    }
}
