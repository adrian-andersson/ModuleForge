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
    #Where each finding is, from the project root, so it can be found without running the analyzer again
    Where = @($findings | Sort-Object -Property ScriptPath, Line | Select-Object -First 50 | ForEach-Object {
        $at = if($_.ScriptPath){ [IO.Path]::GetRelativePath($PWD.ProviderPath, $_.ScriptPath).Replace('\', '/') }else{ "$($_.ScriptName)" }
        if($_.Line){ $at += ":$($_.Line)" }
        '{0} {1} ({2}): {3}' -f $at, $_.RuleName, $_.Severity, ("$($_.Message)" -split '\r?\n')[0]
    })
    More = [math]::Max(0, $findings.Count - 50)
}
'@
        if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; return }
        if($run.NotAvailable){ & $newResult $step 'Skipped' 'PSScriptAnalyzer isn''t installed. Install-PSResource PSScriptAnalyzer adds it'; return }
        $total = $run.Errors + $run.Warnings + $run.Informations
        #Advisory, unless the project's lintMustPass setting makes findings fail the lint check
        $lintMustPass = (Get-MFCheckSetting -ModulePath $root -ConfigFile $ConfigFile).LintMustPass
        $status = if(!$total){ 'Passed' }elseif($lintMustPass){ 'Failed' }else{ 'Findings' }
        $detail = @(@($run.Top) + @($run.Where) + @(if($run.More){ "and $($run.More) more" }))
        & $newResult $step $status "$($run.Errors) errors, $($run.Warnings) warnings, $($run.Informations) information, in $($run.Files) files$(if($total -and $lintMustPass){ '. Fails the check, as lintMustPass is on' })" $detail
    }
}
