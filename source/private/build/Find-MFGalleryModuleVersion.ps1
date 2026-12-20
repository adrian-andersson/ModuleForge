function Find-MFGalleryModuleVersion
{
    <#
        .SYNOPSIS
            Finds a module's newest stable version and newest version of any kind on the PowerShell Gallery, giving up after a time limit

        .DESCRIPTION
            Asks the PowerShell Gallery, with PSResourceGet's Find-PSResource, for the newest stable version of a module and
            the newest version including prereleases. Both are semantic versions, such as 1.5.0 and 1.6.0-prev002. Latest is
            the same as Stable when there's no newer prerelease.

            The lookup runs in a thread job, so a slow or unreachable gallery can't hold up the caller for longer than
            -TimeoutSeconds. Throws when the lookup fails or takes too long, saying why, for the caller to report.

        .EXAMPLE
            Find-MFGalleryModuleVersion -Name ModuleForge

            #### DESCRIPTION
            Finds ModuleForge's newest stable version and newest prerelease on the PowerShell Gallery.

            #### OUTPUT
            Stable Latest
            ------ ------
            1.4.1  1.5.0-prev017

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The module to look up
        [Parameter(Mandatory)]
        [string]$Name,
        #How long to wait for the gallery before giving up
        [Parameter()]
        [ValidateRange(1, 120)]
        [int]$TimeoutSeconds = 10
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        if(!(Get-Command -Name Find-PSResource -ErrorAction Ignore))
        {
            throw 'PSResourceGet is not installed, so the PowerShell Gallery could not be checked'
        }
        write-verbose "Asking the PowerShell Gallery for $Name, for up to $TimeoutSeconds seconds"
        $job = Start-ThreadJob -ScriptBlock {
            $ModuleName = $using:Name
            #PSResourceGet gives the version without its prerelease, which is a property of its own
            $toSemver = { param($Found) if($Found){ $v = $Found.Version; [semver]::new($v.Major, $v.Minor, [math]::Max($v.Build, 0), $(if($Found.Prerelease){ "$($Found.Prerelease)" }else{ $null })) } }
            $stable = Find-PSResource -Name $ModuleName -Repository PSGallery -ErrorAction Stop | Select-Object -First 1
            $latest = Find-PSResource -Name $ModuleName -Repository PSGallery -Prerelease -ErrorAction Stop | Select-Object -First 1
            [PSCustomObject]@{ Stable = & $toSemver $stable; Latest = & $toSemver $latest }
        }
        try{
            if(!(Wait-Job -Job $job -Timeout $TimeoutSeconds))
            {
                throw "The PowerShell Gallery didn't answer within $TimeoutSeconds seconds"
            }
            #A thread job's error comes back from Receive-Job, not its state
            $found = try{ Receive-Job -Job $job -ErrorAction Stop }catch{ throw "Couldn't ask the PowerShell Gallery: $($_.Exception.Message)" }
            if(!$found -or !$found.Latest){ throw "The PowerShell Gallery has no $Name" }
            if(!$found.Stable){ $found.Stable = $null }
            $found
        }finally{
            #Clean-up in finally: the job may already be gone, and an error here would hide the real one
            Remove-Job -Job $job -Force -ErrorAction Ignore
        }
    }
}
