function Get-MFDefaultBranch
{
    <#
        .SYNOPSIS
            The name of a repository's default branch, worked out without the network.

        .DESCRIPTION
            The branch origin says is its default, as of the last clone or git remote set-head. Without one, main or master,
            whichever is there. In a repository with no commits yet, the branch the first one will be on.
            Returns nothing when there's no repository, or none of those is there.

        .EXAMPLE
            Get-MFDefaultBranch -ModulePath C:\git\MyModule

            #### DESCRIPTION
            Where releases should come from, for New-MFProject to set, or whether work is on the default branch, for Get-MFGitState

            #### OUTPUT
            main

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #A folder in the repository
        [Parameter(Mandatory)]
        [string]$ModulePath
    )
    process{
        Write-Verbose "Looking for the default branch of the repository at $ModulePath"
        try{ $null = git -C $ModulePath rev-parse --git-dir 2>$null }catch{ Write-Verbose "git isn't installed: $($_.Exception.Message)"; return }
        if($LASTEXITCODE){ return }

        $default = "$(git -C $ModulePath symbolic-ref --short refs/remotes/origin/HEAD 2>$null)".Trim() -replace '^origin/', ''
        if($default){ return $default }
        #The commit git prints is dropped, so only whether the branch exists decides
        $default = @('main', 'master').Where({ $null = git -C $ModulePath rev-parse --verify --quiet "refs/heads/$_" 2>$null; !$LASTEXITCODE }, 'First')[0]
        if($default){ return $default }
        $null = git -C $ModulePath rev-parse --verify --quiet HEAD 2>$null
        if($LASTEXITCODE){ "$(git -C $ModulePath symbolic-ref --short HEAD 2>$null)".Trim() }
    }
}
