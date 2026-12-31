function Resolve-MFNameDefinition
{
    <#
        .SYNOPSIS
            Finds the one place a project defines a function, class, enum or validation attribute, or stops and says why not

        .DESCRIPTION
            The name as it's given comes first, then with the project's function prefix, and then with Attribute on the end, which
            are the names New-MFFunction would have given it.

        .EXAMPLE
            Resolve-MFNameDefinition -Root $root -Name Get-Thing -Prefix ABC

            #### DESCRIPTION
            Where Get-Thing is defined, or Get-ABCThing when there's no Get-Thing.

        .OUTPUTS
            [PSCustomObject] - as Get-MFNameDefinition gives it

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's root folder
        [Parameter(Mandatory)]
        [string]$Root,
        #The name to find
        [Parameter(Mandatory)]
        [string]$Name,
        #The project's function prefix, when it has one
        [Parameter()]
        [AllowEmptyString()]
        [string]$Prefix
    )
    process{
        $alias = $null
        foreach($candidate in @($Name; ConvertTo-MFPrefixedName -Name $Name -Prefix $Prefix; "$($Name)Attribute") | Select-Object -Unique)
        {
            Write-Verbose "Looking for $candidate"
            $found = @(Get-MFNameDefinition -Root $Root -Name $candidate)
            $defined = @($found.Where({ $_.Kind -ne 'Alias' }))
            if($defined.Count -gt 1)
            {
                throw "$candidate is defined more than once: $($defined.ForEach({ "$($_.File):$($_.Line)" }) -join ', '). Remove the one the module doesn't need first"
            }
            if($defined){ return $defined[0] }
            if(!$alias -and $found){ $alias = $found[0] }
        }
        if($alias){ throw "$($alias.Name) is an alias of $($alias.Function), at $($alias.File):$($alias.Line). Use the function's own name" }
        throw "Nothing under source defines $Name"
    }
}
