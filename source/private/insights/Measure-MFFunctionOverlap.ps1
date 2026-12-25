function Measure-MFFunctionOverlap
{

    <#
        .SYNOPSIS
            Measure how much code each pair of functions shares, from the pieces Get-MFFunctionPiece reads.

        .DESCRIPTION
            Gives two percentages for each pair. Alike is how many of the pieces either has that both have, which is high for
            near copies. Covered is how much of the smaller one is in the larger, which is high for a function a bigger one
            could replace, however different their sizes. Covered is never the lower of the two.

            Left out are functions too small to say anything about, and pairs where one calls the other, as those already
            share that code.

        .EXAMPLE
            Measure-MFFunctionOverlap -Function $functions -MinimumPieces 40

            #### DESCRIPTION
            Measures every pair in the module once, the most covered first.

        .EXAMPLE
            Measure-MFFunctionOverlap -Function $functions -With $functions[0] -MinimumPieces 40

            #### DESCRIPTION
            Measures only the pairs the first function is in, those that share nothing too.

        .OUTPUTS
            [PSCustomObject] - Smaller and Larger, the two functions, Alike and Covered

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #Every function in the module, from Get-MFFunctionTerm with -PieceId
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [PSCustomObject[]]$Function,
        #Only pairs with this one, which is one of -Function
        [Parameter()]
        [PSCustomObject]$With,
        #The fewest distinct pieces a function needs to be compared
        [Parameter(Mandatory)]
        [int]$MinimumPieces
    )
    process{
        $large = @($Function | Where-Object { $_.Pieces.Count -ge $MinimumPieces })
        $firsts = if($With){ @($large.Where({ [object]::ReferenceEquals($_, $With) })) }else{ $large }
        Write-Verbose "Comparing the code of $($firsts.Count) functions with $($large.Count)"
        $done = 0
        $pairs = foreach($first in $firsts)
        {
            $done++
            Write-Verbose "Comparing the code of $($first.Name)"
            #Every pair once: with all the functions after it, or with all of them when there's only one to compare
            for($i = $(if($With){ 0 }else{ $done }); $i -lt $large.Count; $i++)
            {
                $second = $large[$i]
                if($first.Name -eq $second.Name -or $first.Calls.Contains($second.Name) -or $second.Calls.Contains($first.Name)){ continue }
                $smaller, $larger = if($first.Pieces.Count -le $second.Pieces.Count){ $first, $second }else{ $second, $first }
                $shared = [Collections.Generic.HashSet[int]]::new($smaller.Pieces)
                $shared.IntersectWith($larger.Pieces)
                if(!$shared.Count -and !$With){ continue }
                [PSCustomObject]@{
                    Smaller = $smaller
                    Larger = $larger
                    Alike = [int][Math]::Round(100 * $shared.Count / ($smaller.Pieces.Count + $larger.Pieces.Count - $shared.Count))
                    Covered = [int][Math]::Round(100 * $shared.Count / $smaller.Pieces.Count)
                }
            }
        }
        $pairs | Sort-Object -Property @{ Expression = 'Covered'; Descending = $true }, @{ Expression = 'Alike'; Descending = $true }, @{ Expression = { $_.Smaller.Name } }, @{ Expression = { $_.Larger.Name } }
    }
}