function Move-MFProjectScript
{
    <#
        .SYNOPSIS
            Moves a project's script to the folder this ModuleForge has it in

        .DESCRIPTION
            One step of Update-MFProjectTemplate, for a script Get-MFProjectTemplate gives as Moved. An unchanged one is
            brought up to date as it moves. One with the project's changes moves as it is, so they're kept.

        .EXAMPLE
            Get-MFProjectTemplate | Where-Object Status -eq 'Moved' | ForEach-Object { Move-MFProjectScript -Template $_ }

            #### DESCRIPTION
            Moves each script that has a new folder.

            #### OUTPUT
            Moved to scripts/pull-request/Get-MFCommitSummary.ps1

        .OUTPUTS
            [string] - what was done, for Update-MFProjectTemplate's Action

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The script, from Get-MFProjectTemplate
        [Parameter(Mandatory)]
        [PSCustomObject]$Template
    )
    process{
        write-verbose "Moving $($Template.Path) to $($Template.MovedTo)"
        #The project's root is what's left of the full path without the script's own
        $root = $Template.FullPath.Substring(0, $Template.FullPath.Length - $Template.Path.Length)
        $destination = Join-Path -Path $root -ChildPath $Template.MovedTo
        #-Force, so a folder that's already there isn't an error
        $null = New-Item -ItemType Directory -Path (Split-Path -Path $destination -Parent) -Force
        Move-Item -LiteralPath $Template.FullPath -Destination $destination -ErrorAction Stop
        if($Template.Removable){ Copy-Item -LiteralPath $Template.Source -Destination $destination -Force }
        "Moved to $($Template.MovedTo)"
    }
}
