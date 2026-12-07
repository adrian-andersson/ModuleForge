function Test-MFVersionInRange
{
    <#
        .SYNOPSIS
            Says whether a version is in a range, as BuildDependencies.psd1 writes them

        .DESCRIPTION
            Reads the NuGet range syntax BuildDependencies.psd1 uses: '1.2.3' or '[1.2.3]' for exactly 1.2.3, '[1.2.3, ]'
            for 1.2.3 or newer, and '[1.2.3, 2.0.0)' for 1.2.3 or newer but not 2.0.0, with [ ] including the end and ( )
            leaving it out.
            Versions compare as semantic versions, so 1.5.0-prev010 is in '[1.3.1, 2.0.0)'. Whether the range allows
            prereleases is a separate setting, which this doesn't read.

            Gives $null for a range it can't read.

        .EXAMPLE
            Test-MFVersionInRange -Version 1.5.0 -Range '[1.3.1, 2.0.0)'

            #### DESCRIPTION
            1.5.0 is at least 1.3.1, and below 2.0.0.

            #### OUTPUT
            True

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([bool])]
    PARAM(
        #The version to check
        [Parameter(Mandatory)]
        [semver]$Version,
        #The range, such as '[1.3.1, 2.0.0)'
        [Parameter(Mandatory)]
        [string]$Range
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        $text = $Range.Trim()
        $exact = $null
        if([semver]::TryParse(($text -replace '^\[\s*(.+?)\s*\]$','$1'), [ref]$exact))
        {
            return $Version -eq $exact
        }
        if($text -notmatch '^(?<open>[\[\(])\s*(?<min>[^,\s]*)\s*,\s*(?<max>[^\]\)\s]*)\s*(?<close>[\]\)])$')
        {
            write-verbose "Unable to read the range $Range"
            return $null
        }
        $minimum = $null
        $maximum = $null
        if($Matches.min -and ![semver]::TryParse($Matches.min, [ref]$minimum)){ return $null }
        if($Matches.max -and ![semver]::TryParse($Matches.max, [ref]$maximum)){ return $null }
        if($minimum)
        {
            if($Matches.open -eq '[' -and $Version -lt $minimum){ return $false }
            if($Matches.open -eq '(' -and $Version -le $minimum){ return $false }
        }
        if($maximum)
        {
            if($Matches.close -eq ']' -and $Version -gt $maximum){ return $false }
            if($Matches.close -eq ')' -and $Version -ge $maximum){ return $false }
        }
        $true
    }
}
