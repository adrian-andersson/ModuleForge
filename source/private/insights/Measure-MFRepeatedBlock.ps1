function Measure-MFRepeatedBlock
{

    <#
        .SYNOPSIS
            Find the blocks of code in one function that are somewhere else too, in it or in another function.

        .DESCRIPTION
            A block is one statement, or several in a row, that's the same whatever its variables and values. Each is as long
            as it can be, and one that's nearly always inside a longer one isn't given.

            Left out are small blocks, and those that name little, such as the rows of a table: they repeat a shape, and there's
            nothing in them to move.

        .EXAMPLE
            Measure-MFRepeatedBlock -Name Get-Thing -List $lists

            #### DESCRIPTION
            Gives each block of Get-Thing that's repeated, the one that would save the most code first.

        .OUTPUTS
            [PSCustomObject] - for each block, Size, in parts of the syntax tree, and Places, everywhere it is, each with
            Function and Nodes, its statements. Those in the function named come first

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The function to look in
        [Parameter(Mandatory)]
        [string]$Name,
        #The statements of every function in the module, from Get-MFStatementList
        [Parameter(Mandatory)]
        [PSCustomObject[]]$List,
        #The fewest parts a block has to have
        [Parameter()]
        [int]$MinimumSize = 25,
        #The fewest commands, parameters, operators, members and types a block has to name
        [Parameter()]
        [int]$MinimumNames = 4
    )
    begin{
        #Everywhere each statement is, as the list it's in and its place there
        $where = @{}
        for($l = 0; $l -lt $List.Count; $l++)
        {
            for($s = 0; $s -lt $List[$l].Statements.Count; $s++)
            {
                $number = $List[$l].Statements[$s].Number
                if(!$where[$number]){ $where[$number] = [Collections.Generic.List[int[]]]::new() }
                $where[$number].Add([int[]]($l, $s))
            }
        }
        #How many statements are the same from these two places on. In one list, no more than fit between the two
        $countSame = {
            param($First, [int]$From, $Second, [int]$To)
            $most = [Math]::Min($First.Count - $From, $Second.Count - $To)
            if([object]::ReferenceEquals($First, $Second)){ $most = [Math]::Min($most, $To - $From) }
            $same = 0
            while($same -lt $most -and $First[$From + $same].Number -eq $Second[$To + $same].Number){ $same++ }
            $same
        }
        $sum = { param($Statements, [string]$Property) ($Statements | Measure-Object -Property $Property -Sum).Sum }
    }
    process{
        Write-Verbose "Looking for blocks of $Name in $($List.Count) lists of statements"
        $runs = @{}
        for($l = 0; $l -lt $List.Count; $l++)
        {
            if($List[$l].Function.Name -ne $Name){ continue }
            $mine = $List[$l].Statements
            Write-Verbose "Comparing a list of $($mine.Count) statements in $Name with the rest"
            for($s = 0; $s -lt $mine.Count; $s++)
            {
                foreach($place in $where[$mine[$s].Number])
                {
                    $theirs = $List[$place[0]].Statements
                    if($place[0] -eq $l -and $place[1] -le $s){ continue }
                    #The one before is the same too, so this is part of a block already found
                    if($s -and $place[1] -and $mine[$s - 1].Number -eq $theirs[$place[1] - 1].Number -and $place[0] -ne $l){ continue }
                    $run = @($mine[$s..($s + (& $countSame $mine $s $theirs $place[1]) - 1)])
                    $runs[$run.Number -join ','] = $run
                }
            }
        }
        $blocks = @(foreach($run in $runs.Values)
        {
            #Each different statement's names count once, so a run of $lines.Add('...') names one thing
            $names = & $sum @($run | Sort-Object -Property Number -Unique) 'Names'
            $size = & $sum $run 'Size'
            if($size -ge $MinimumSize -and $names -ge $MinimumNames){ [PSCustomObject]@{ Run = $run; Size = $size } }
        })
        $kept = [Collections.Generic.List[object]]::new()
        foreach($block in $blocks | Sort-Object -Property @{ Expression = 'Size'; Descending = $true }, { $_.Run[0].Node.Extent.StartOffset })
        {
            $length = $block.Run.Count
            Write-Verbose "Finding every place with the $length statements from line $($block.Run[0].Node.Extent.StartLineNumber)"
            $last = @(-1, -1)
            $places = @(foreach($place in $where[$block.Run[0].Number])
            {
                #Not one that overlaps the last, as in three of the same statement in a row
                if($place[0] -eq $last[0] -and $place[1] -lt $last[1]){ continue }
                $there = $List[$place[0]].Statements
                if($place[1] + $length -gt $there.Count){ continue }
                $nodes = @($there[$place[1]..($place[1] + $length - 1)])
                if(($nodes.Number -join ',') -ne ($block.Run.Number -join ',')){ continue }
                $last = @($place[0], ($place[1] + $length))
                [PSCustomObject]@{ Function = $List[$place[0]].Function; Nodes = @($nodes.Node); Start = $nodes[0].Node.Extent.StartOffset; End = $nodes[-1].Node.Extent.EndOffset }
            })
            #Most places it's in are inside a longer block that's repeated, so it adds little to that one
            $outside = @($places | Where-Object { $place = $_; !($kept.Places | Where-Object { [object]::ReferenceEquals($_.Function, $place.Function) -and $_.Start -le $place.Start -and $_.End -ge $place.End }) })
            if($places.Count -lt 2 -or $outside.Count -lt $places.Count / 4){ continue }
            $kept.Add([PSCustomObject]@{ Size = $block.Size; Places = @($places | Sort-Object -Property @{ Expression = { $_.Function.Name -ne $Name } }, @{ Expression = { $_.Function.Name } }, Start) })
        }
        $kept | Sort-Object -Property @{ Expression = { $_.Size * ($_.Places.Count - 1) }; Descending = $true }, { $_.Places[0].Start }
    }
}