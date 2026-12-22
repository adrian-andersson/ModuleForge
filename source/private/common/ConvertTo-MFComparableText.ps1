function ConvertTo-MFComparableText
{
    <#
        .SYNOPSIS
            Writes data, such as a manifest read as data, as one line of text that is the same whenever the data is

        .DESCRIPTION
            Two hashtables holding the same keys and values can list them in a different order, so they can't be
            compared as they are, or as JSON. This writes a dictionary's keys in ordinal order, a list's items in the
            order they have, and each value with its type, so two results are equal only when the data is: the
            string '1' and the number 1 differ, and so do the string 'True' and $true.

            Add-MFDependencyRecord uses it to check a manifest still holds what it held, apart from the record.

        .EXAMPLE
            (ConvertTo-MFComparableText -InputObject $before) -ceq (ConvertTo-MFComparableText -InputObject $after)

            #### DESCRIPTION
            Whether two manifests, read as data, hold the same keys and values

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The data: a dictionary, a list or a value, nested to any depth
        [Parameter()]
        [AllowNull()]
        [object]$InputObject
    )
    process{
        if($null -eq $InputObject)
        {
            return 'null'
        }
        if($InputObject -is [System.Collections.IDictionary])
        {
            write-verbose "Writing a dictionary of $($InputObject.Count) keys as comparable text"
            #Typed, as [Array]::Sort sorts a copy of an untyped array
            [string[]]$keys = @($InputObject.Keys | ForEach-Object { "$_" })
            [Array]::Sort($keys, [StringComparer]::Ordinal)
            $pairs = foreach($key in $keys){ "'$($key.Replace("'", "''"))'=$(ConvertTo-MFComparableText -InputObject $InputObject[$key])" }
            return "{$($pairs -join ';')}"
        }
        if($InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [string])
        {
            $items = foreach($item in $InputObject){ ConvertTo-MFComparableText -InputObject $item }
            return "[$($items -join ',')]"
        }
        "$($InputObject.GetType().Name):'$("$InputObject".Replace("'", "''"))'"
    }
}
