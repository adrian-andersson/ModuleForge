function Update-MFRenameAlias
{
    <#
        .SYNOPSIS
            Adds an alias to a renamed function, or takes one away, and keeps the list of changes right

        .DESCRIPTION
            Takes what Edit-MFFunctionName gave for the function's file. An alias on a line of its own moves the lines below it, so
            their numbers move too. A function with no param block has nowhere for an alias, so that's added to the checks.

        .EXAMPLE
            Update-MFRenameAlias -Edit $edit -Function Get-Summary -Add Get-Report

            #### DESCRIPTION
            The same edit, with [Alias('Get-Report')] on Get-Summary, and a change for its line.

        .OUTPUTS
            [PSCustomObject] - Text, Changes and Checks, as Edit-MFFunctionName gives them

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Returns the edit, and changes nothing. Rename-MFFunction writes it')]
    [OutputType([PSCustomObject])]
    PARAM(
        #What Edit-MFFunctionName gave
        [Parameter(Mandatory)]
        [psobject]$Edit,
        #The function's new name
        [Parameter(Mandatory)]
        [string]$Function,
        #The alias to add
        [Parameter(Mandatory, ParameterSetName = 'Add')]
        [string]$Add,
        #The alias to take away
        [Parameter(Mandatory, ParameterSetName = 'Remove')]
        [string]$Remove
    )
    process{
        $change = if($Add){ @{ Add = $Add } }else{ @{ Remove = $Remove } }
        $text = Set-MFFunctionAlias -Text $Edit.Text -Function $Function @change
        if(!$text)
        {
            Write-Verbose "$Function has no param block"
            $check = [PSCustomObject]@{ Line = 1; Text = $Function; Reason = "No param block to put [Alias('$Add')] above, so the old name stops working. Add both" }
            return [PSCustomObject]@{ Text = $Edit.Text; Changes = $Edit.Changes; Checks = @($Edit.Checks; $check) }
        }
        $before = $Edit.Text -split '\r?\n'
        $after = $text -split '\r?\n'
        $moved = $after.Count - $before.Count
        $first = 0
        while($first -lt $before.Count -and $first -lt $after.Count -and $before[$first] -ceq $after[$first]){ $first++ }
        $shift = { [PSCustomObject]@{ Line = $(if($_.Line -gt $first){ $_.Line + $moved }else{ $_.Line }); Text = $_.Text; Reason = $_.Reason } }

        #The line that had the alias is either changed again or gone
        $changes = @($Edit.Changes | Where-Object { $moved -gt 0 -or $_.Line -ne $first + 1 } | ForEach-Object $shift)
        if($moved -ge 0 -and $first -lt $after.Count)
        {
            $changes = @($changes; [PSCustomObject]@{ Line = $first + 1; Text = $after[$first].Trim(); Reason = $null }) | Sort-Object -Property Line
        }
        [PSCustomObject]@{ Text = $text; Changes = @($changes); Checks = @($Edit.Checks | ForEach-Object $shift) }
    }
}
