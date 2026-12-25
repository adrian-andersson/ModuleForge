function Measure-MFFunctionMatch
{

    <#
        .SYNOPSIS
            Rank the module's functions by how well their names and help match a description, from what Get-MFFunctionTerm reads.

        .DESCRIPTION
            Scores each function with BM25, a standard formula for searching text. A word counts for more the fewer functions
            have it, repeating one counts for less each time, and long help doesn't win by being long. A score only ranks the
            functions within one search, so it isn't returned.

        .EXAMPLE
            Measure-MFFunctionMatch -Text 'turn a title into a safe file name' -Function $functions

            #### DESCRIPTION
            Ranks each function in $functions that has any of the words, the best match first.

        .OUTPUTS
            [PSCustomObject] - Matches, each with Function and Matched, the words of the text it has, Unmatched, the words of
            the text no function has, and Words, how many were searched for

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #What the function should do, in plain words
        [Parameter(Mandatory)]
        [string]$Text,
        #Every function in the module, from Get-MFFunctionTerm
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [PSCustomObject[]]$Function
    )
    begin{
        #The usual values: how soon a repeated word stops counting, and how much longer help is marked down
        $repeatLimit = 1.2
        $lengthWeight = 0.75
        $having = @{}
        foreach($item in $Function){ foreach($word in $item.Words.Keys){ $having[$word] = 1 + [int]$having[$word] } }
        $averageLength = [Math]::Max(1, ($Function.ForEach({ $_.Words.Values }) | Measure-Object -Sum).Sum / [Math]::Max(1, $Function.Count))
    }
    process{
        #Each word to look for, with the one the person wrote, to show them
        $wanted = [ordered]@{}
        foreach($written in [regex]::Matches($Text, '[\p{L}\p{N}]+').Value)
        {
            foreach($word in Get-MFSearchWord -Text $written -ForSearch){ if(!$wanted.Contains($word)){ $wanted[$word] = $written } }
        }
        Write-Verbose "Searching $($Function.Count) functions for: $($wanted.Keys -join ', ')"
        $scores = foreach($item in $Function)
        {
            $has = @($wanted.Keys.Where({ $item.Words.ContainsKey($_) }))
            if(!$has){ continue }
            $longer = 1 - $lengthWeight + $lengthWeight * ($item.Words.Values | Measure-Object -Sum).Sum / $averageLength
            $score = 0.0
            foreach($word in $has)
            {
                $rarity = [Math]::Log(1 + ($Function.Count - $having[$word] + 0.5) / ($having[$word] + 0.5))
                $score += $rarity * $item.Words[$word] * ($repeatLimit + 1) / ($item.Words[$word] + $repeatLimit * $longer)
            }
            [PSCustomObject]@{ Function = $item; Score = $score; Matched = @($has.ForEach({ $wanted[$_] }) | Select-Object -Unique) }
        }
        [PSCustomObject]@{
            Matches = @($scores | Sort-Object -Property @{ Expression = 'Score'; Descending = $true }, @{ Expression = { $_.Function.Name } } | Select-Object -Property Function, Matched)
            Unmatched = @($wanted.Keys.Where({ !$having.ContainsKey($_) }).ForEach({ $wanted[$_] }) | Select-Object -Unique)
            Words = $wanted.Count
        }
    }
}