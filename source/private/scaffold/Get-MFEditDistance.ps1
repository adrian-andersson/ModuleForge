function Get-MFEditDistance
{
    <#
        .SYNOPSIS
            Counts the single-letter changes that turn one word into another

        .DESCRIPTION
            The fewest letters to add, remove or swap for another to turn the first word into the second, whatever their
            case. New-MFFunction sorts the approved verbs by it, to suggest the nearest ones to a verb that isn't approved.

        .EXAMPLE
            Get-MFEditDistance -First 'Fetch' -Second 'Get'

            #### DESCRIPTION
            Fetch becomes Get by swapping its first letter and removing its last two.

            #### OUTPUT
            3

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([int])]
    PARAM(
        #The word to start from
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$First,
        #The word to reach
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Second
    )
    process{
        $First = $First.ToLowerInvariant(); $Second = $Second.ToLowerInvariant()
        #One row of the table at a time: the cost of reaching each length of the second word from the letters so far
        $previous = [int[]](0..$Second.Length)
        for($i = 1; $i -le $First.Length; $i++)
        {
            $current = [int[]]::new($Second.Length + 1)
            $current[0] = $i
            for($j = 1; $j -le $Second.Length; $j++)
            {
                $cost = if($First[$i - 1] -eq $Second[$j - 1]){ 0 }else{ 1 }
                $current[$j] = [math]::Min([math]::Min($current[$j - 1] + 1, $previous[$j] + 1), $previous[$j - 1] + $cost)
            }
            $previous = $current
        }
        write-verbose "'$First' to '$Second' takes $($previous[$Second.Length]) change(s)"
        $previous[$Second.Length]
    }
}
