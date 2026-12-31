function Confirm-MFNameIsFree
{
    <#
        .SYNOPSIS
            Stops when a project already defines a name, and warns when PowerShell has a command called that

        .DESCRIPTION
            The build puts every file in one module, so a function another file defines, or gives as an alias, can't be
            defined again, whatever its file is called. Neither can a class or an enum. A function can have the name of one of
            PowerShell's own commands, but runs instead of it, so that's a warning.

        .EXAMPLE
            Confirm-MFNameIsFree -Root $root -Name Get-Thing

            #### DESCRIPTION
            Nothing, when no file defines Get-Thing. Otherwise an error that says which does.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #The project's root folder
        [Parameter(Mandatory)]
        [string]$Root,
        #The name to use
        [Parameter(Mandatory)]
        [string]$Name,
        #It's for a class, an enum or a validation attribute, not a function
        [Parameter()]
        [switch]$Type
    )
    process{
        Write-Verbose "Checking nothing defines $Name yet"
        $kinds = if($Type){ 'Class', 'Enum' }else{ 'Function', 'Alias' }
        $defined = Get-MFNameDefinition -Root $Root -Name $Name | Where-Object { $_.Kind -in $kinds } | Select-Object -First 1
        if($defined)
        {
            $what = switch($defined.Kind){ 'Alias' { "an alias of $($defined.Function)" } 'Enum' { 'an enum' } default { "a $($_.ToLower())" } }
            throw "$Name is already defined, as $what, at $($defined.File):$($defined.Line). The module can only use one of the two, so choose another name"
        }
        if(!$Type -and (Test-MFBuiltInCommand -Name $Name))
        {
            Write-Warning "PowerShell has a command called $Name, and this one would run instead of it, in the module and for whoever imports it. Choose another name, unless that's what you want"
        }
    }
}
