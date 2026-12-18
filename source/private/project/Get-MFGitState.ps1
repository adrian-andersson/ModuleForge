function Get-MFGitState
{
    <#
        .SYNOPSIS
            Reads a repository's branch and working tree state, in one git call, for the start of a session

        .DESCRIPTION
            Reads git status once, with --porcelain=v2 --branch, and works out the default branch from origin's HEAD, or
            main or master when origin doesn't say. Returns:
              Branch           the branch checked out, or nothing when HEAD is detached
              DefaultBranch    the repository's default branch, such as main
              OnDefaultBranch  whether the branch checked out is the default branch
              Upstream         the branch it tracks, such as origin/main, if any
              Ahead, Behind    commits ahead of and behind the upstream, as of the last fetch, as git only knows the
                               remote as it was then. Nothing when there's no upstream
              Staged           files with changes staged for the next commit
              Unstaged         files changed but not staged, including files with merge conflicts
              Untracked        new files git doesn't ignore

            A file both staged and changed again since is counted in both. Throws when the folder isn't in a git repository.

        .EXAMPLE
            Get-MFGitState -ModulePath C:\Projects\MyModule

            #### DESCRIPTION
            A branch one commit ahead of origin, with one file changed and one new.

            #### OUTPUT
            Branch          : feat/thing
            DefaultBranch   : main
            OnDefaultBranch : False
            Upstream        : origin/feat/thing
            Ahead           : 1
            Behind          : 0
            Staged          : 0
            Unstaged        : 1
            Untracked       : 1

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #A folder in the repository
        [Parameter(Mandatory)]
        [string]$ModulePath
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        $lines = @(git -C $ModulePath status --porcelain=v2 --branch 2>$null)
        if($LASTEXITCODE){ throw "$ModulePath isn't in a git repository" }

        $state = [ordered]@{ Branch = $null; DefaultBranch = $null; OnDefaultBranch = $false; Upstream = $null; Ahead = $null; Behind = $null; Staged = 0; Unstaged = 0; Untracked = 0 }
        foreach($line in $lines)
        {
            switch -Regex ($line)
            {
                '^# branch\.head (.+)$' { if($Matches[1] -ne '(detached)'){ $state.Branch = $Matches[1] } }
                '^# branch\.upstream (.+)$' { $state.Upstream = $Matches[1] }
                '^# branch\.ab \+(\d+) -(\d+)$' { $state.Ahead = [int]$Matches[1]; $state.Behind = [int]$Matches[2] }
                #A changed entry, or a rename or copy: XY is the staged then the unstaged state, with . for unchanged
                '^[12] (\S)(\S) ' {
                    if($Matches[1] -ne '.'){ $state.Staged++ }
                    if($Matches[2] -ne '.'){ $state.Unstaged++ }
                }
                #A merge conflict, which needs resolving before it can be staged
                '^u ' { $state.Unstaged++ }
                '^\? ' { $state.Untracked++ }
            }
        }

        $default = "$(git -C $ModulePath symbolic-ref --short refs/remotes/origin/HEAD 2>$null)".Trim() -replace '^origin/', ''
        if(!$default)
        {
            #The commit git prints is dropped, so only whether the branch exists decides
            $default = @('main', 'master').Where({ $null = git -C $ModulePath rev-parse --verify --quiet "refs/heads/$_" 2>$null; !$LASTEXITCODE }, 'First')[0]
        }
        $state.DefaultBranch = $default
        $state.OnDefaultBranch = [bool]($state.Branch -and $state.Branch -eq $default)
        Write-Verbose "On $($state.Branch), default $default, $($state.Staged) staged, $($state.Unstaged) unstaged, $($state.Untracked) untracked"
        [PSCustomObject]$state
    }
}
