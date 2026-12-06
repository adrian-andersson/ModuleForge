function Get-MFGitLatestVersion
{

    <#
        .SYNOPSIS
            Retrieves the latest Git tag version in semantic version format.
            
        .DESCRIPTION
            This function queries Git for available tags and processes them as semantic versions.
            Only tags that are semantic versions exactly are read: major.minor.patch, with an optional -prerelease, +build and
            leading v. Others, such as v1.5, 01.2.3 or a .NET four-part v1.2.3.4, are left out.
            If no tags are found, or if no tags match semver format, it initializes a new version starting from `1.0.0`.
            If Git is unavailable or returns an error, a warning is displayed, and processing continues gracefully.
            
        .EXAMPLE
            Get-MFGitLatestVersion

            #### DESCRIPTION
            Queries the current Git repository for version tags, identifies the latest version,
            and returns it in `major.minor.patch` format.

            #### OUTPUT
            1.2.3
            (Example: If Git tags include `v1.0.0`, `v1.2.3`, `v1.1.0`, the function returns `1.2.3` as the latest.)

        .EXAMPLE
            Get-MFGitLatestVersion -Verbose

            #### DESCRIPTION
            Runs the function with verbose output, providing detailed debugging information
            about the Git command execution and version determination.

            #### OUTPUT
            ```
            ===========Executing Get-MFGitLatestVersion===========
            Got VersionTags: v1.0.0 v1.2.3 v1.1.0
            Latest Tag Version: 1.2.3
            ```
        .OUTPUTS
            [semver] - Returns a Semantic Version object
            
        .NOTES
            Author: Adrian Andersson
            
    #>

    [CmdletBinding()]
    [OutputType([semver])]
    PARAM(

    )
    begin{
        #Return the script name when running verbose, makes it tidier
        Write-Verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
        
    }
    
    process{
        #Only tags that are semantic versions exactly count. Others, such as v1.5 or a .NET four-part v1.2.3.4, are left out
        try{
            $latest = Get-MFGitVersionTag -ErrorAction Stop | Select-Object -First 1 | ForEach-Object { $_.Version }
        }catch{
            Write-Warning "Error with git command: $_"
        }
        if($latest){ Write-Verbose "Latest Tag Version: $($latest.ToString())" }

        if(-not $latest) {
            Write-Verbose 'Generating new version from scratch at 1'
            $latest = [semver]::new(1,0,0)
        }
        return $latest
    }
    
}