function Get-MFReleasedFunctionName
{

    <#
        .SYNOPSIS
            List the function files a project's last release had, by name.

        .DESCRIPTION
            Reads the .ps1 file names under source/ at the newest version tag, without checking it out, and returns
            the tag with the names, without their extension, in a case-insensitive set. Names, not paths, so a
            function moved to another folder since still counts as released.

            With no version tag yet, returns no tag and an empty set: nothing has been released. Throws when git
            can't list the tag's files.

        .EXAMPLE
            Get-MFReleasedFunctionName -ProjectRoot C:\Projects\MyModule

            #### DESCRIPTION
            Return the last version tag of MyModule, and the names of the function files it had.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's root folder, a git repository
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ProjectRoot
    )
    process{
        $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        Push-Location -LiteralPath $ProjectRoot -ErrorAction Stop
        try{
            $tag = (Get-MFGitVersionTag -ErrorAction Stop | Select-Object -First 1).Tag
            if($tag)
            {
                Write-Verbose "Reading the function files at $tag"
                $files = @(git ls-tree -r --name-only $tag -- source 2>$null)
                if($LASTEXITCODE -ne 0){ throw "Unable to list source/ at $tag" }
                foreach($file in $files | Where-Object { $_ -like '*.ps1' }){ $null = $names.Add([IO.Path]::GetFileNameWithoutExtension($file)) }
            }else{
                Write-Verbose 'No version tag yet, so no function has been released'
            }
        }finally{
            Pop-Location
        }
        [PSCustomObject]@{ Tag = $tag; Names = $names }
    }
}
