function Test-MFBuiltInCommand
{
    <#
        .SYNOPSIS
            Says whether PowerShell comes with a command of this name

        .DESCRIPTION
            Its cmdlets, functions and aliases, and what the modules in its own folder export. What else is installed on
            this machine, or defined in this session, makes no difference, so the answer is the same everywhere with the
            same PowerShell on the same system.

        .EXAMPLE
            Test-MFBuiltInCommand -Name Get-Content

            #### DESCRIPTION
            Whether a function called Get-Content would hide one of PowerShell's own.

            #### OUTPUT
            True

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([bool])]
    PARAM(
        #The command's name
        [Parameter(Mandatory)]
        [string]$Name
    )
    process{
        Write-Verbose "Looking for $Name in what PowerShell comes with"
        $commands = [initialsessionstate]::CreateDefault().Commands
        if($commands.Where({ $_.Name -eq $Name -and $_.CommandType -in 'Cmdlet', 'Function', 'Alias' }, 'First')){ return $true }
        $modules = Get-Module -ListAvailable -Name (Join-Path -Path $PSHOME -ChildPath 'Modules/*') -ErrorAction SilentlyContinue
        [bool]@($modules).Where({ $_.ExportedCommands.ContainsKey($Name) }, 'First')
    }
}
