function Add-MFDefaultProperty
{

    <#
        .SYNOPSIS
            Choose which fields of a result show by default, and return it, so a result with many fits in a table.

        .DESCRIPTION
            The other fields are still there, and Format-List -Property * shows them. PowerShell shows a table for up to four
            fields, and a list for more.

        .EXAMPLE
            Add-MFDefaultProperty -InputObject $result -Property 'Name', 'Status'

            #### DESCRIPTION
            Returns $result, which now shows as a table of its Name and Status.

        .OUTPUTS
            [PSCustomObject] - the object given

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The result to show
        [Parameter(Mandatory, ValueFromPipeline)]
        [PSCustomObject]$InputObject,
        #The fields to show, in order
        [Parameter(Mandatory)]
        [ValidateCount(1, 4)]
        [string[]]$Property
    )
    process{
        Write-Debug "Showing $($Property -join ', ') by default"
        $shown = [Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', $Property)
        $InputObject.PSObject.Members.Add([Management.Automation.PSMemberSet]::new('PSStandardMembers', [Management.Automation.PSMemberInfo[]]@($shown)))
        $InputObject
    }
}