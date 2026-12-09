function ConvertTo-MFStartVersion
{
    <#
        .SYNOPSIS
            Reads a project's start version, a major version such as 2, or a full version such as 2.3.0.

        .DESCRIPTION
            The start version decides a project's first release, while it has no version tag. A major version, such as 2,
            starts at 2.0.0-prev001. A full version, such as 2.3.0, starts at 2.3.0-prev001, for a project moving to
            ModuleForge from versions it has already published.

            Returns the version the first release builds on, as text, and the value to keep in moduleForgeConfig.xml.
            A major version, including one written in full such as 2.0.0, is kept as a number, as the Build and Release
            templates from before a full version was allowed read it as one. Anything else is refused.

        .EXAMPLE
            ConvertTo-MFStartVersion -StartVersion '2.3.0'

            #### DESCRIPTION
            A full version, kept as text.

            #### OUTPUT
            Version Stored
            ------- ------
            2.3.0   2.3.0

        .EXAMPLE
            ConvertTo-MFStartVersion -StartVersion 2

            #### DESCRIPTION
            A major version, kept as a number.

            #### OUTPUT
            Version Stored
            ------- ------
            2.0.0        2

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #A major version, such as 2, or a full version, such as 2.3.0. Nothing, for a config without a start version, means 1
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [object]$StartVersion
    )

    begin{
        Write-Verbose "===========Executing $($MyInvocation.InvocationName)==========="
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }

    process{
        $text = "$StartVersion".Trim()
        if(!$text){ $text = '1' }
        #Numbers without leading zeros, as semantic versions have
        $number = '(0|[1-9][0-9]*)'
        if($text -notmatch "^$number(\.$number\.$number)?$")
        {
            throw "The start version '$text' isn't a major version, such as 2, or a full version, such as 2.3.0"
        }

        $version = if($text -match '^[0-9]+$'){ "$text.0.0" }else{ $text }
        $parts = $version.Split('.')
        $stored = if($parts[1] -eq '0' -and $parts[2] -eq '0'){ [int]$parts[0] }else{ $version }
        write-verbose "Start version $text is the first release $version, kept as $stored"

        [PSCustomObject]@{
            Version = $version
            Stored = $stored
        }
    }
}
