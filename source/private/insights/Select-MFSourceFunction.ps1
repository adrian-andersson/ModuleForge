function Select-MFSourceFunction
{

    <#
        .SYNOPSIS
            Find a function by its name among those Get-MFSourceFunction read, or write an error that says why it isn't there.

        .DESCRIPTION
            Matches the name whatever its case. The error is one the caller's -ErrorAction decides on, so the rest of a list
            of names can still be looked up.

        .EXAMPLE
            Select-MFSourceFunction -Name Get-Thing -Function $functions

            #### DESCRIPTION
            Gives Get-Thing, or writes an error.

        .OUTPUTS
            [PSCustomObject] - the function, from -Function. Nothing when it isn't there

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The function's name
        [Parameter(Mandatory)]
        [string]$Name,
        #The functions to look in, each with a Name
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [PSCustomObject[]]$Function
    )
    process{
        Write-Verbose "Looking for $Name in $($Function.Count) functions"
        $found = $Function | Where-Object Name -EQ $Name | Select-Object -First 1
        if($found){ return $found }
        Write-Error -Message "There's no function named $Name in the project's source, public or private. Check its name, and that the build reads its file: a .skip.ps1 file, and one .mfignore lists, are left out" -Category ObjectNotFound -TargetObject $Name
    }
}