function Read-MFProjectConfig
{

    <#
        .SYNOPSIS
            Read a ModuleForge project's settings file.

        .DESCRIPTION
            Returns the settings in moduleForgeConfig.xml, as Save-MFProjectConfig wrote them. Every command in the
            module reads the settings through this, so the format is read in one place, and changing it changes only
            this function and Save-MFProjectConfig.

            Throws when the file can't be read. Callers check the file is there first, with their own message.

        .EXAMPLE
            Read-MFProjectConfig -Path .\moduleForgeConfig.xml

            #### DESCRIPTION
            Return the settings of the project in the current folder.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFDynamicCodeClixml', '', Justification = "Reads the project's own moduleForgeConfig.xml, written by New-MFProject and Update-MFProject. The move to a PowerShell data file is planned for 2.0")]
    [OutputType([object])]
    PARAM(
        #The full path of the project's moduleForgeConfig.xml
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )
    process{
        Write-Verbose "Reading project settings from $Path"
        Import-Clixml -LiteralPath $Path -ErrorAction Stop
    }
}
