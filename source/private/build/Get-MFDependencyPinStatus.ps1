function Get-MFDependencyPinStatus
{
    <#
        .SYNOPSIS
            Says whether CI would build with the same version of a module as this one, from its pin in BuildDependencies.psd1

        .DESCRIPTION
            Reads a module's entry in BuildDependencies.psd1 as Install-PSResource -RequiredResourceFile does, as found with
            PSResourceGet 1.2.1:
              - A bare exact version, such as '1.5.0-prev011', installs that version, prerelease or not
              - A range, or a bracketed version such as '[1.2.3]', installs only stable versions, unless the entry has
                prerelease = 'true'. When the range holds no stable version, the install fails, saying only that the
                module could not be installed, so a range naming a prerelease, such as '[1.5.0-prev005, 2.0.0)', needs
                prerelease = 'true'
              - prerelease = 'true' and prerelease = $true both allow prereleases. 'false' is the same as leaving it out
              - A stable version in use with prerelease = 'true' is a Warning: CI builds with the newest prerelease it
                allows, which may be the next series's, rather than the stable version in use

            Gives a Status, Passed or Warning, and a Summary, for Invoke-MFPreFlight to report.

        .EXAMPLE
            Get-MFDependencyPinStatus -Version 1.5.0-prev011 -Pin @{ version = '[1.3.1, 2.0.0)' }

            #### DESCRIPTION
            The range allows only stable versions, so CI builds with the newest stable one, not this prerelease.

            #### OUTPUT
            Status  Summary
            ------  -------
            Warning 1.5.0-prev011 is a prerelease, but BuildDependencies.psd1 pins [1.3.1, 2.0.0) without prerelease = 'true', so CI builds with the newest stable version in that range

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The version in use, such as 1.5.0-prev011
        [Parameter(Mandatory)]
        [semver]$Version,
        #The module's entry in BuildDependencies.psd1, if it has one
        [Parameter()]
        [AllowNull()]
        [hashtable]$Pin,
        #The module's name, for the messages
        [Parameter()]
        [string]$ModuleName = 'ModuleForge'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        $result = { param([string]$Status, [string]$Summary) [PSCustomObject]@{ Status = $Status; Summary = $Summary } }
        $allowsPrerelease = "$($Pin.prerelease)" -eq 'true'
        $range = "$($Pin.version)".Trim()

        if(!$range)
        {
            #A stable version in use, but CI takes the newest prerelease, which may be the next series's
            if($allowsPrerelease -and !$Version.PreReleaseLabel)
            {
                return & $result 'Warning' "$Version is stable, but BuildDependencies.psd1 has prerelease = 'true' for $ModuleName with no version, so CI builds with the latest prerelease. Pin a stable range, such as '[$Version, $($Version.Major + 1).0.0)', without prerelease = 'true', to keep CI on stable versions"
            }
            $latest = if($allowsPrerelease){ 'the latest, prereleases included' }else{ 'the latest stable version' }
            return & $result 'Passed' "$Version. BuildDependencies.psd1 doesn't pin a version of $ModuleName, so CI installs $latest"
        }

        $inRange = Test-MFVersionInRange -Version $Version -Range $range
        if($null -eq $inRange)
        {
            return & $result 'Warning' "$Version. BuildDependencies.psd1 pins $ModuleName to '$range', which isn't a version or NuGet range ModuleForge can read, so it can't say what CI builds with"
        }

        #A bare version is the one version PSResourceGet installs whether it's a prerelease or not
        $exact = $null
        if([semver]::TryParse($range, [ref]$exact))
        {
            if($inRange){ return & $result 'Passed' "$Version, the exact version BuildDependencies.psd1 pins for CI" }
            return & $result 'Warning' "$Version, but BuildDependencies.psd1 pins exactly $exact for CI, so CI builds with that"
        }

        #In a range, PSResourceGet skips prereleases without prerelease = 'true', even ones the range names
        $namesPrerelease = ($range.Trim('[',']','(',')') -split ',').Where({
            $bound = $null
            [semver]::TryParse($_.Trim(), [ref]$bound) -and $bound.PreReleaseLabel
        }).Count -gt 0
        if($namesPrerelease -and !$allowsPrerelease)
        {
            return & $result 'Warning' "$range names a prerelease, but $ModuleName has no prerelease = 'true' in BuildDependencies.psd1, so CI installs only a stable version in it, and fails if there isn't one"
        }
        if(!$inRange)
        {
            return & $result 'Warning' "$Version, outside BuildDependencies.psd1's $range pin, so CI builds with another version"
        }
        if($allowsPrerelease -and !$Version.PreReleaseLabel)
        {
            #The range may hold the next series's prereleases, which CI would take over this stable version
            return & $result 'Warning' "$Version is stable, but BuildDependencies.psd1 pins $range with prerelease = 'true', so CI builds with the newest in that range, which may be a prerelease, such as the next series's. Pin a stable range, such as '[$Version, $($Version.Major + 1).0.0)', without prerelease = 'true', to keep CI on stable versions"
        }
        if($Version.PreReleaseLabel -and !$allowsPrerelease)
        {
            return & $result 'Warning' "$Version is a prerelease, but BuildDependencies.psd1 pins $range without prerelease = 'true', so CI builds with the newest stable version in that range"
        }
        if($allowsPrerelease)
        {
            return & $result 'Passed' "$Version, in BuildDependencies.psd1's $range pin for CI, prereleases included, so CI builds with the newest in that range"
        }
        & $result 'Passed' "$Version, in BuildDependencies.psd1's $range pin for CI"
    }
}
