function Get-MFRemoteVersionTag
{
    <#
        .SYNOPSIS
            Gets the version tags the repository's remote has, newest version first, without fetching them.

        .DESCRIPTION
            Asks the remote with git ls-remote, which changes nothing here. The remote is the current branch's, or origin.
            Never asks for a password, and gives up after -TimeoutSeconds, so it can run where nobody is watching. Returns
            nothing when there's no remote, it can't be reached or it has no version tags: a caller can't tell those apart,
            and -Verbose says which.

        .EXAMPLE
            Get-MFRemoteVersionTag -ModulePath C:\git\MyModule

            #### DESCRIPTION
            Each version tag on the remote, for Invoke-MFPreFlight to compare with the ones here

            #### OUTPUT
            Tag            Version
            ---            -------
            v1.5.0-prev008 1.5.0-prev008
            v1.4.1         1.4.1

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #A folder in the repository
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #How long to wait for the remote
        [Parameter()]
        [ValidateRange(1,120)]
        [int]$TimeoutSeconds = 10
    )
    process{
        $branch = "$(git -C $ModulePath branch --show-current 2>$null)".Trim()
        $remote = if($branch){ "$(git -C $ModulePath config "branch.$branch.remote" 2>$null)".Trim() }
        #A branch can follow another one here, whose remote is a dot
        if(!$remote -or $remote -eq '.'){ $remote = 'origin' }
        $remotes = @(git -C $ModulePath remote 2>$null)
        if($remote -notin $remotes){ Write-Verbose "No remote named $remote, so there are no tags to compare with"; return }

        $process = $null
        try{
            $startInfo = [Diagnostics.ProcessStartInfo]::new('git')
            foreach($argument in '-C', $ModulePath, 'ls-remote', '--tags', '--refs', $remote){ $startInfo.ArgumentList.Add($argument) }
            $startInfo.UseShellExecute = $false
            $startInfo.RedirectStandardInput = $true
            $startInfo.RedirectStandardOutput = $true
            $startInfo.RedirectStandardError = $true
            #Nothing may ask for a password or open a sign-in window: a remote that needs one counts as out of reach
            $startInfo.Environment['GIT_TERMINAL_PROMPT'] = '0'
            $startInfo.Environment['GCM_INTERACTIVE'] = 'never'
            if(!$startInfo.Environment['GIT_SSH_COMMAND']){ $startInfo.Environment['GIT_SSH_COMMAND'] = 'ssh -o BatchMode=yes' }
            $process = [Diagnostics.Process]::Start($startInfo)
            $process.StandardInput.Close()
            $output = $process.StandardOutput.ReadToEndAsync()
            $errorOutput = $process.StandardError.ReadToEndAsync()
            if(!$process.WaitForExit($TimeoutSeconds * 1000)){ Write-Verbose "$remote didn't answer in $TimeoutSeconds seconds"; return }
            if($process.ExitCode){ Write-Verbose "Unable to ask $remote for its tags: $($errorOutput.Result.Trim())"; return }
            $tags = foreach($line in $output.Result -split '\r?\n')
            {
                $tag = ($line -split "`trefs/tags/", 2)[1]
                if(!$tag){ continue }
                $version = ConvertTo-MFSemver -InputObject $tag
                if($version){ [PSCustomObject]@{ Tag = $tag; Version = $version } }
            }
            $tags | Sort-Object -Property Version -Descending
        }catch{
            Write-Verbose "Unable to run git ls-remote: $($_.Exception.Message)"
        }finally{
            if($process -and !$process.HasExited){ $process.Kill($true) }
            if($process){ $process.Dispose() }
        }
    }
}
