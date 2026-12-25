function Measure-MFFunctionSimilarity
{

    <#
        .SYNOPSIS
            Score how alike one function is to each of the module's others, from the terms Get-MFFunctionTerm reads.

        .DESCRIPTION
            Each term counts for more the fewer functions have it, so a command every function calls says little, and one
            only two of them call says a lot. The score is the cosine of the angle between the two functions' weighted terms,
            as a percentage: 100 for the same terms in the same amounts, 0 for none in common. A function that calls the
            other, or is called by it, is left out, as it already shares that code.

        .EXAMPLE
            Measure-MFFunctionSimilarity -Name Get-Thing -Function $functions

            #### DESCRIPTION
            Scores each function in $functions against Get-Thing, the most alike first.

        .OUTPUTS
            [PSCustomObject] - Function, the one compared, Similarity, a whole percentage, and Shares, the terms that count
            for most of it

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The function to compare with the others. It's one of them too
        [Parameter(Mandatory)]
        [string]$Name,
        #Every function in the module, from Get-MFFunctionTerm
        [Parameter(Mandatory)]
        [PSCustomObject[]]$Function
    )
    begin{
        #In a small module every term is in most functions, so it's weighed as though there were at least this many
        $smallestModule = 20
        $total = [Math]::Max($Function.Count, $smallestModule)
        $having = @{}
        foreach($item in $Function){ foreach($term in $item.Terms.Keys){ $having[$term] = 1 + [int]$having[$term] } }
        #A function's terms with their weights, and the length of the whole, to divide by
        $weigh = {
            param($Item)
            $weights = @{}
            $sum = 0.0
            foreach($term in $Item.Terms.Keys)
            {
                $weight = (1 + [Math]::Log($Item.Terms[$term])) * [Math]::Log(($total + 1) / (1 + $having[$term]))
                $weights[$term] = $weight
                $sum += $weight * $weight
            }
            [PSCustomObject]@{ Weights = $weights; Length = [Math]::Sqrt($sum) }
        }
    }
    process{
        $target = $Function.Where({ $_.Name -eq $Name }, 'First')[0]
        if(!$target){ throw "Measure-MFFunctionSimilarity: no function named $Name to compare" }
        Write-Verbose "Comparing $Name with $($Function.Count - 1) others"
        $mine = & $weigh $target
        $scores = foreach($other in $Function)
        {
            if($other.Name -eq $target.Name -or $target.Calls.Contains($other.Name) -or $other.Calls.Contains($target.Name)){ continue }
            $theirs = & $weigh $other
            $product = 0.0
            $shared = foreach($term in $mine.Weights.Keys)
            {
                if(!$theirs.Weights.ContainsKey($term)){ continue }
                $part = $mine.Weights[$term] * $theirs.Weights[$term]
                $product += $part
                [PSCustomObject]@{ Term = $term -replace '^\w+:', ''; Part = $part }
            }
            $score = if($mine.Length -and $theirs.Length){ $product / ($mine.Length * $theirs.Length) }else{ 0 }
            [PSCustomObject]@{
                Function = $other
                Similarity = [int][Math]::Round(100 * $score)
                Shares = @($shared | Sort-Object -Property @{ Expression = 'Part'; Descending = $true }, Term | Select-Object -ExpandProperty Term -Unique | Select-Object -First 5)
            }
        }
        $scores | Sort-Object -Property @{ Expression = 'Similarity'; Descending = $true }, @{ Expression = { $_.Function.Name } }
    }
}