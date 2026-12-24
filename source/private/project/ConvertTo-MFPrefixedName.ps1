function ConvertTo-MFPrefixedName
{
    <#
        .SYNOPSIS
            Writes a project's function prefix into a function's name, unless it's there already

        .DESCRIPTION
            Get-Thing with the prefix ABC is Get-ABCThing. A name whose noun already starts with the prefix comes back as it
            is, so a name can be given with or without it, and never gets it twice.

            The noun starts with the prefix when it has the prefix's own letters and case, and a word ends there: so with
            Mod, Get-ModThing has it, and Get-Module doesn't. A prefix that ends in a capital, such as ABC, ends a word
            itself. In another case, as in Get-abcThing, it only counts when a capital or a digit follows, so with AD,
            Get-Address becomes Get-ADAddress.

            A name that isn't Verb-Noun comes back as it is.

        .EXAMPLE
            ConvertTo-MFPrefixedName -Name Get-Thing -Prefix ABC

            #### DESCRIPTION
            The name for a new function in a project whose functions start with ABC.

            #### OUTPUT
            Get-ABCThing

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The function's name, such as Get-Thing
        [Parameter(Mandatory)]
        [string]$Name,
        #The prefix, such as ABC. Empty for a project without one, which leaves the name as it is
        [Parameter()]
        [AllowEmptyString()]
        [string]$Prefix
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        if(!$Prefix -or $Name -notmatch '^(?<verb>[A-Za-z]+)-(?<noun>[A-Za-z0-9]+)$'){ return $Name }
        $verb = $Matches.verb
        $noun = $Matches.noun
        if($noun.StartsWith($Prefix, [StringComparison]::OrdinalIgnoreCase))
        {
            $sameCase = $noun.StartsWith($Prefix, [StringComparison]::Ordinal)
            $rest = $noun.Substring($Prefix.Length)
            if(!$rest -or $rest -cmatch '^[A-Z0-9]' -or ($sameCase -and $Prefix -cmatch '[A-Z0-9]$')){ return $Name }
        }
        "$verb-$Prefix$noun"
    }
}