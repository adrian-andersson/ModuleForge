function Get-MFPreFlightBuildResult
{

    <#
        .SYNOPSIS
            Preflight's Build check: a local build, in a new process and a temporary folder.

        .DESCRIPTION
            One of Invoke-MFPreFlight's checks, run in its own function so each can be read and tested alone. Returns the
            check's result, made with the context's NewResult, and sets the context's Built, for the BuildTest check. The
            context is the run's shared state, which Invoke-MFPreFlight builds once. This check reads:
                - Root, the project root, or the snapshot being checked
                - ConfigFile, the config file name
                - NewResult, the script block that makes a result
                - ModuleForgeImport, the ModuleForge to build with
                - WorkFolder, the run's temporary folder, whose build folder the module goes in
                - Quote, the script block that quotes text for a script
                - OnOutput, the script block that shows a check's last line

        .EXAMPLE
            Get-MFPreFlightBuildResult -Context $context

            #### DESCRIPTION
            Run the Build check with the run's shared state, and return its result.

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
        $step = 'Build'
        $quote = $Context.Quote
        $newResult = $Context.NewResult
        $buildFolder = Join-Path -Path $Context.WorkFolder -ChildPath 'build'
        Write-Verbose "Building $($Context.Root) in $buildFolder"
        $run = Invoke-MFChildPowerShell -WorkingDirectory $Context.Root -OnOutput $Context.OnOutput -Script @"
Import-Module $(& $quote $Context.ModuleForgeImport) -Force
`$null = New-Item -ItemType Directory -Path $(& $quote $buildFolder) -Force
`$result = @{ Version = "`$(Invoke-MFBuildPreRelease -ModulePath $(& $quote $Context.Root) -ConfigFile $(& $quote $Context.ConfigFile) -OutputFolder $(& $quote $buildFolder))" }
"@
        #A project with no code yet, such as one New-MFProject has just made, isn't a failed build
        if("$($run.Error)" -match '^Nothing to build yet'){ & $newResult $step 'Skipped' "$($run.Error)"; return }
        if($run.Error){ & $newResult $step 'Failed' "$($run.Error)"; return }
        #For the BuildTest check, which tests what this built
        $Context.Built = $run.Version
        & $newResult $step 'Passed' $run.Version
    }
}
