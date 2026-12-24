function Save-MFProjectConfig
{

    <#
        .SYNOPSIS
            Write a ModuleForge project's settings file.

        .DESCRIPTION
            Writes the settings to moduleForgeConfig.xml, replacing the file, in the format Read-MFProjectConfig
            reads. Every command in the module writes the settings through this, so the format is written in one
            place.

            Settings read from the file and written back are saved as the same plain object New-MFProject saves, not as
            the Deserialized one that reading gives.

            Throws when the file can't be written. Callers ask ShouldProcess first.

        .EXAMPLE
            Save-MFProjectConfig -Path .\moduleForgeConfig.xml -Config $config

            #### DESCRIPTION
            Write the settings in $config to the project in the current folder.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #The full path of the project's moduleForgeConfig.xml
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,
        #The settings to write
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object]$Config
    )
    process{
        Write-Verbose "Writing project settings to $Path"
        if($Config.PSObject.TypeNames[0] -eq 'Deserialized.System.Management.Automation.PSCustomObject')
        {
            $plain = [ordered]@{}
            foreach($property in $Config.PSObject.Properties){ $plain[$property.Name] = $property.Value }
            $Config = [PSCustomObject]$plain
        }
        $Config | Export-Clixml -LiteralPath $Path -ErrorAction Stop
    }
}
