function Get-MFPreFlightLintResult
{

    <#
        .SYNOPSIS
            Preflight's Lint check: runs PSScriptAnalyzer on the project's functions in a new process, with the lint pipeline's settings.

        .DESCRIPTION
            One of Invoke-MFPreFlight's checks, run in its own function so each can be read and tested alone. Returns the
            check's result, made with the context's NewResult. The context is the run's shared state, which
            Invoke-MFPreFlight builds once. This check reads:
                - Root, the project root, or the snapshot being checked
                - ConfigFile, the config file name
                - NewResult, the script block that makes a result
                - OnOutput, the script block that shows a check's last line
                - ProjectRoot, the project's own root, even when Root is a snapshot. Root when it's missing
            The Detail gives the commonest rules, then the first 50 findings. When there are more, every finding is saved
            with Save-MFPreFlightDetail, and the Detail names the file.

        .EXAMPLE
            Get-MFPreFlightLintResult -Context $context

            #### DESCRIPTION
            Run the Lint check with the run's shared state, and return its result.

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
        $step = 'Lint'
        $root = $Context.Root
        $ConfigFile = $Context.ConfigFile
        $newResult = $Context.NewResult
        $onOutput = $Context.OnOutput
        #The project's own root, not a snapshot's, names the file every finding is saved to
        $detailRoot = if($Context.ProjectRoot){ $Context.ProjectRoot }else{ $root }
        Write-Verbose "Linting the functions in $root"
        $run = Invoke-MFChildPowerShell -WorkingDirectory $root -OnOutput $onOutput -Script @'
if(!(Get-Module -ListAvailable -Name PSScriptAnalyzer)){ $result = @{ NotAvailable = $true }; return }
$paths = @('functions','public','private' | ForEach-Object { Join-Path -Path 'source' -ChildPath $_ } | Where-Object { Test-Path $_ })
$files = @(if($paths){ Get-ChildItem -Recurse -Include '*.ps1' -Exclude '*.Tests.ps1' -Path $paths })
#The lint pipeline's settings, given explicitly, so a settings file in the project can't change them
$settings = @{ Severity = @('Error','Warning','Information'); ExcludeRules = @('PSAvoidTrailingWhitespace') }
$findings = @(foreach($file in $files){ Write-Host "$([array]::IndexOf($files, $file) + 1) of $($files.Count) files: $($file.Name)"; Invoke-ScriptAnalyzer -Path $file.FullName -Settings $settings })
$result = @{
    Files = $files.Count
    Errors = @($findings | Where-Object Severity -eq 'Error').Count
    Warnings = @($findings | Where-Object Severity -eq 'Warning').Count
    Informations = @($findings | Where-Object Severity -eq 'Information').Count
    Top = @($findings | Group-Object -Property RuleName | Sort-Object -Property Count -Descending | Select-Object -First 5 | ForEach-Object { "$($_.Name): $($_.Count)" })
    #Every finding, with its path from the project root, so it can be found without running the analyzer again
    All = @($findings | Sort-Object -Property ScriptPath, Line | ForEach-Object {
        $at = if($_.ScriptPath){ [IO.Path]::GetRelativePath($PWD.ProviderPath, $_.ScriptPath).Replace('\', '/') }else{ "$($_.ScriptName)" }
        @{ Path = $at; Line = $_.Line; RuleName = "$($_.RuleName)"; Severity = "$($_.Severity)"; Message = "$($_.Message)" }
    })
}
'@
        if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; return }
        if($run.NotAvailable){ & $newResult $step 'Skipped' 'PSScriptAnalyzer isn''t installed. Install-PSResource PSScriptAnalyzer adds it' -Suggestion 'Install-PSResource PSScriptAnalyzer'; return }
        $total = $run.Errors + $run.Warnings + $run.Informations
        #Advisory, unless the project's lintMustPass setting makes findings fail the lint check
        $lintMustPass = (Get-MFCheckSetting -ModulePath $root -ConfigFile $ConfigFile).LintMustPass
        $status = if(!$total){ 'Passed' }elseif($lintMustPass){ 'Failed' }else{ 'Findings' }
        #The first 50 findings. When there are more, every finding is saved to a file the Detail names
        $shown = 50
        $all = @($run.All)
        $savedTo = Save-MFPreFlightDetail -ProjectRoot $detailRoot -Step $step -Finding $(if($all.Count -gt $shown){ $all })
        $where = @($all | Select-Object -First $shown | ForEach-Object {
            '{0}{1} {2} ({3}): {4}' -f $_.Path, $(if($_.Line){ ":$($_.Line)" }), $_.RuleName, $_.Severity, ("$($_.Message)" -split '\r?\n')[0]
        })
        $detail = @(@($run.Top) + $where + @(if($all.Count -gt $shown){ "and $($all.Count - $shown) more, with every finding in $savedTo" }))
        & $newResult $step $status "$($run.Errors) errors, $($run.Warnings) warnings, $($run.Informations) information, in $($run.Files) files$(if($total -and $lintMustPass){ '. Fails the check, as lintMustPass is on' })" $detail
    }
}
