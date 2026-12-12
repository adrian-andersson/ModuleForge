function Test-MFModuleName
{

    <#
        .SYNOPSIS
            Check a module name is safe to use as a folder and file name on every platform.

        .DESCRIPTION
            The module name becomes the build folder's module folder and the names of the manifest and module
            files, and the build deletes and recreates that folder. A name such as .. or one with wildcards or
            path separators would point the build outside its folder.

            A safe name starts with a letter or digit, and holds only letters, digits, dots, hyphens and
            underscores, with no two dots together and no dot at the end. It's not a name Windows reserves for
            a device, such as CON or NUL, with or without anything after a dot. Names such as Az.Accounts,
            posh-git and 7Zip4Powershell pass.

        .EXAMPLE
            Test-MFModuleName -Name 'Contoso.Tools'

            #### DESCRIPTION
            Returns true, as the name is safe.

        .EXAMPLE
            Test-MFModuleName -Name '..'

            #### DESCRIPTION
            Returns false, as the name would point outside the build folder.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([bool])]
    PARAM(
        #The module name to check
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Name
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
        $reserved = 'CON','PRN','AUX','NUL','COM1','COM2','COM3','COM4','COM5','COM6','COM7','COM8','COM9','LPT1','LPT2','LPT3','LPT4','LPT5','LPT6','LPT7','LPT8','LPT9'
    }
    process{
        if([string]::IsNullOrEmpty($Name)){ return $false }
        #-cmatch with an explicit class, so nothing outside ASCII letters and digits gets through
        if($Name -cnotmatch '^[A-Za-z0-9][A-Za-z0-9._-]*\z'){ return $false }
        if($Name.Contains('..') -or $Name.EndsWith('.')){ return $false }
        #Windows reserves device names whatever follows the first dot, such as CON.Tools
        if(($Name.Split('.')[0]) -in $reserved){ return $false }
        return $true
    }
}
