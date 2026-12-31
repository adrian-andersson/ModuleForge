function Confirm-MFApprovedVerb
{
    <#
        .SYNOPSIS
            Stops when a function's name isn't Verb-Noun, or its verb isn't one PowerShell approves

        .DESCRIPTION
            The error names the nearest approved verbs. With -Force, an unapproved verb is only a warning.

        .EXAMPLE
            Confirm-MFApprovedVerb -Name Create-Thing

            #### DESCRIPTION
            Stops, as the approved verb is New.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #The function's name
        [Parameter(Mandatory)]
        [string]$Name,
        #Warn about an unapproved verb, rather than stop
        [Parameter()]
        [switch]$Force
    )
    process{
        Write-Verbose "Checking $Name"
        if($Name -notmatch '^(?<verb>[A-Za-z]+)-(?<noun>[A-Za-z0-9]+)$')
        {
            throw "A function's name is Verb-Noun, such as Get-Thing. '$Name' isn't"
        }
        $verb = $Matches.verb
        $approved = (Get-Verb).Verb
        if($verb -in $approved){ return }
        #Quiet, as with -Verbose it would write a line for each of the hundred or so approved verbs
        $nearest = $approved | Sort-Object { Get-MFEditDistance -First $verb -Second $_ -Verbose:$false }, { $_ } | Select-Object -First 3
        $message = "'$verb' isn't an approved PowerShell verb, so PSScriptAnalyzer will warn about $Name and Import-Module shows a warning. Nearest approved verbs: $($nearest -join ', '). Get-Verb lists them all"
        if(!$Force){ throw "$message. Use -Force to use it anyway" }
        Write-Warning $message
    }
}
