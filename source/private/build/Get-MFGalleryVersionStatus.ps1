function Get-MFGalleryVersionStatus
{
    <#
        .SYNOPSIS
            Says whether the ModuleForge in use is behind, level with or ahead of the newest on the PowerShell Gallery

        .DESCRIPTION
            Compares a ModuleForge version with the PowerShell Gallery's newest stable version and newest version of any
            kind, as Find-MFGalleryModuleVersion gives them, and says what to do:
              - Behind: a Warning, with the PSResourceGet command to update. A stable version newer than a prerelease
                in use comes first, as it's the one to move to: Update-PSResource ModuleForge. A newer prerelease, when
                a prerelease is in use: Update-PSResource ModuleForge -Prerelease
              - Level: Passed, saying so. When a stable version is in use and a newer prerelease is out, it says so,
                without warning, as a prerelease is opt-in
              - Ahead: Passed, saying so. A build from source, or a prerelease the gallery doesn't have, such as one only
                published to GitHub Packages, is newer than the gallery's, and that's expected while developing

            Gives a Status, Passed or Warning, and a Summary, for Invoke-MFPreFlight to report.

        .EXAMPLE
            Get-MFGalleryVersionStatus -Version 1.5.0-prev016 -Stable 1.4.1 -Latest 1.5.0-prev017

            #### DESCRIPTION
            A newer prerelease is on the gallery than the one in use.

            #### OUTPUT
            Status  Summary
            ------  -------
            Warning PSGallery has 1.5.0-prev017, newer than this 1.5.0-prev016. Update-PSResource ModuleForge -Prerelease updates it

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The ModuleForge version in use, such as 1.5.0-prev016
        [Parameter(Mandatory)]
        [semver]$Version,
        #The newest stable version on the gallery, if it has one
        [Parameter()]
        [AllowNull()]
        [semver]$Stable,
        #The newest version on the gallery, prerelease or not
        [Parameter(Mandatory)]
        [semver]$Latest
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        $isPrerelease = [bool]$Version.PreReleaseLabel
        $status = 'Passed'
        $summary = if($Stable -and $Stable -gt $Version)
        {
            $status = 'Warning'
            "PSGallery has $Stable, newer than this $Version. Update-PSResource ModuleForge updates it"
        }elseif($isPrerelease -and $Latest -gt $Version){
            $status = 'Warning'
            "PSGallery has $Latest, newer than this $Version. Update-PSResource ModuleForge -Prerelease updates it"
        }elseif($Version -gt $Latest){
            "PSGallery's newest is $Latest, older than this, as it is for a build from source or an unpublished prerelease"
        }elseif($Latest -gt $Version){
            "PSGallery has no newer stable version. A prerelease, $Latest, is also out: Install-PSResource ModuleForge -Prerelease"
        }else{
            'PSGallery has nothing newer'
        }
        [PSCustomObject]@{ Status = $status; Summary = $summary }
    }
}
