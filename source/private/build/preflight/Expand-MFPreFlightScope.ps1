function Expand-MFPreFlightScope
{
    <#
        .SYNOPSIS
            Widens a preflight run from the affected tests to every one, when a file any test could depend on has changed

        .DESCRIPTION
            What uses a changed file under source can be followed. What uses the scripts, the settings or the tests' own shared
            files can't, so with -TestScope Affected a change to one of those runs everything, rather than pass on tests it
            didn't run. Get-MFSharedChange finds them.

            Changes the run's context: TestScope becomes All, and WidenedBy lists the files, for the Tests check to name.
            With another scope, no such file, or nothing to compare the changes with, it's left as it is.

        .EXAMPLE
            Expand-MFPreFlightScope -Context $context

            #### DESCRIPTION
            Called by Invoke-MFPreFlight once, before the checks that read the scope.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #The run's shared state, from Invoke-MFPreFlight. It reads Root, ConfigFile, TestScope and GetTestSince
        [Parameter(Mandatory)]
        [hashtable]$Context
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        if($Context.TestScope -ne 'Affected'){ return }
        $getSince = $Context.GetTestSince
        Push-Location -LiteralPath $Context.Root
        try{
            $since = & $getSince
        }catch{
            #No history to compare with, such as before the first commit. The Tests check says so itself
            write-verbose "Nothing to compare the changes with: $($_.Exception.Message)"
            $since = $null
        }finally{
            Pop-Location
        }
        if(!$since.Base){ return }
        $shared = @(Get-MFSharedChange -ModulePath $Context.Root -Since $since.Base -To $since.To -ConfigFile $Context.ConfigFile)
        if(!$shared){ return }
        write-verbose "Running everything, as these can affect any test: $($shared -join ', ')"
        $Context.TestScope = 'All'
        $Context.WidenedBy = $shared
    }
}