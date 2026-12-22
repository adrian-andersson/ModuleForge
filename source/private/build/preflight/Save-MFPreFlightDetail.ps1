function Save-MFPreFlightDetail
{

    <#
        .SYNOPSIS
            Saves every finding of a preflight check whose Detail lists only the first ones, and returns the file's path.

        .DESCRIPTION
            Preflight's Detail lists only the first findings of Lint, Project Rules and Audit, so its JSON stays short for
            an AI assistant that runs it often. Getting the rest would otherwise mean running the check again, which takes
            minutes on a large project. This saves every finding as JSON, in a file outside the project named for the
            project and the check, and returns its path for the Detail to name.

            The file's folder is named for the project folder and a short hash of its full path, so two projects with the
            same name don't share one. A snapshot's checks give the project's own root, so they write the same file.

            With no findings, it removes the check's file from an earlier run, so the file is always the last run's, and
            returns nothing.

        .EXAMPLE
            Save-MFPreFlightDetail -ProjectRoot C:\Projects\MyModule -Step ProjectRules -Finding $all

            #### DESCRIPTION
            Saves every Project Rules finding, and returns where, such as <temp>/ModuleForge/preflight/MyModule-1a2b3c4d/ProjectRules.json.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The project's root. A snapshot's checks give the project's, not the snapshot's
        [Parameter(Mandatory)]
        [string]$ProjectRoot,
        #The check, such as ProjectRules, which names the file
        [Parameter(Mandatory)]
        [string]$Step,
        #Every finding, as objects. None removes the file
        [Parameter()]
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$Finding,
        #The folder the projects' folders go in. ModuleForge/preflight in the temporary folder by default
        [Parameter()]
        [string]$Folder = (Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath 'ModuleForge' -AdditionalChildPath 'preflight')
    )
    process{
        $full = [IO.Path]::GetFullPath($ProjectRoot).TrimEnd([char[]]'\/')
        $sha = [Security.Cryptography.SHA256]::Create()
        try{
            $bytes = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($full.ToLowerInvariant()))
        }finally{
            $sha.Dispose()
        }
        $hash = -join ($bytes[0..3] | ForEach-Object { $_.ToString('x2') })
        $path = Join-Path -Path $Folder -ChildPath "$(Split-Path -Path $full -Leaf)-$hash" -AdditionalChildPath "$Step.json"
        $items = @($Finding | Where-Object { $null -ne $_ })
        if(!$items.Count)
        {
            Write-Verbose "No findings to save for $Step, so removing $path if it's there"
            #Ignored, as most runs have no file from an earlier one to remove
            Remove-Item -LiteralPath $path -ErrorAction Ignore
            return
        }
        Write-Verbose "Saving $($items.Count) $Step findings to $path"
        $null = New-Item -ItemType Directory -Path (Split-Path -Path $path -Parent) -Force -ErrorAction Stop
        [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $items -Depth 4), [Text.UTF8Encoding]::new($false))
        $path
    }
}
