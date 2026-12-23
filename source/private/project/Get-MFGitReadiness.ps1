function Get-MFGitReadiness
{
    <#
        .SYNOPSIS
            Says whether a project's folder has git history to read, and what to do when it hasn't

        .DESCRIPTION
            A new project often has no git repository yet, or one with no commits, and the checks that read git history
            can't work until it has. Returns:
              State   Ready, or why not: NoGit, when git isn't installed or isn't on the path, NotARepository, when the
                      folder isn't in a git repository, or NoCommits, when the repository has no commits yet
              Reason  what's missing, as a sentence without its full stop. Nothing when Ready
              Fix     what to do about it, in the same form. Nothing when Ready

            Invoke-MFPreFlight uses it to say so once, rather than in every check that needs git.

        .EXAMPLE
            Get-MFGitReadiness -ModulePath C:\Projects\MyModule

            #### DESCRIPTION
            A project made with New-MFProject, before git init.

            #### OUTPUT
            State  : NotARepository
            Reason : This project isn't in a git repository yet
            Fix    : Run git init, then make a first commit

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's folder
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
        $firstCommit = "git add -A, then git commit -m 'chore: start the project'"
        if(!(Get-Command -Name git -ErrorAction Ignore))
        {
            Write-Verbose 'git was not found'
            return [PSCustomObject]@{ State = 'NoGit'; Reason = "git isn't installed, or isn't on the path"; Fix = 'Install git, then run git init and make a first commit' }
        }
        #git's own errors are read from its output, and kept off the screen, as they're what this function is here to explain
        $isFatal = { param($Output) @($Output | Where-Object { $_ -is [Management.Automation.ErrorRecord] -and "$_" -match '^fatal:' }).Count -gt 0 }
        if(& $isFatal @(git -C $ModulePath rev-parse --is-inside-work-tree 2>&1))
        {
            Write-Verbose "$ModulePath isn't in a git repository"
            return [PSCustomObject]@{ State = 'NotARepository'; Reason = "This project isn't in a git repository yet"; Fix = "Run git init, then make a first commit: $firstCommit" }
        }
        if(& $isFatal @(git -C $ModulePath rev-parse --verify HEAD 2>&1))
        {
            Write-Verbose "The repository at $ModulePath has no commits"
            return [PSCustomObject]@{ State = 'NoCommits'; Reason = 'This repository has no commits yet'; Fix = "Make a first commit: $firstCommit" }
        }
        [PSCustomObject]@{ State = 'Ready'; Reason = $null; Fix = $null }
    }
}
