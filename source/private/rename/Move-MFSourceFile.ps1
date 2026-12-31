function Move-MFSourceFile
{
    <#
        .SYNOPSIS
            Moves or renames a file, with git where git has it, so its history follows

        .DESCRIPTION
            Makes the folder it's going to, and removes the one it left if that's now empty. Never one of the folders directly
            under source, which the build reads. A file git doesn't have yet is moved without it.

        .EXAMPLE
            Move-MFSourceFile -Root $root -File source/private/Get-Thing.ps1 -Destination source/private/reports/Get-Thing.ps1

            #### DESCRIPTION
            Moves the file into reports, and makes that folder if it isn't there.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #The project's root folder
        [Parameter(Mandatory)]
        [string]$Root,
        #The file, from the project's root
        [Parameter(Mandatory)]
        [string]$File,
        #Where it's going, from the project's root, with its file name
        [Parameter(Mandatory)]
        [string]$Destination
    )
    process{
        Write-Verbose "Moving $File to $Destination"
        $from = Join-Path -Path $Root -ChildPath $File
        $to = Join-Path -Path $Root -ChildPath $Destination
        $null = New-Item -ItemType Directory -Path (Split-Path -Path $to -Parent) -Force

        $null = git -C $Root ls-files --error-unmatch -- $File 2>&1
        if($LASTEXITCODE -eq 0)
        {
            $output = git -C $Root mv -- $File $Destination 2>&1
            if($LASTEXITCODE){ throw "git couldn't move $File to $($Destination): $output" }
        }else{
            #Not Move-Item, which refuses to change only a name's case on Windows. Git's exit code isn't the caller's
            [IO.File]::Move($from, $to)
            $global:LASTEXITCODE = 0
        }

        #A subfolder with nothing left in it. source/private/reports is four deep, and source/private is never removed
        $folder = Split-Path -Path $File -Parent
        while(@($folder -split '[\\/]').Count -gt 2 -and !(Get-ChildItem -LiteralPath (Join-Path -Path $Root -ChildPath $folder) -Force))
        {
            Write-Verbose "Removing $folder, which is empty"
            Remove-Item -LiteralPath (Join-Path -Path $Root -ChildPath $folder)
            $folder = Split-Path -Path $folder -Parent
        }
    }
}
