function ConvertTo-MFJson
{
    <#
        .SYNOPSIS
            Turns a function's results into JSON for -AsJson, with versions, durations and dates as plain text

        .DESCRIPTION
            ConvertTo-Json writes a semantic version or a duration as an object of its parts, and stops at a depth of 2.
            This writes each as the text you'd read, at any depth up to -Depth:
              [semver] and [version]   their text, such as 1.5.0-prev016
              [TimeSpan]               its text, such as 00:00:41
              [DateTime]               ISO 8601, such as 2026-12-09T11:06:00.0000000Z
              enums                    their name
            Objects become JSON objects of their properties, lists become arrays, and a single result stays one object.
            Several results from the pipeline become one array.

        .EXAMPLE
            [PSCustomObject]@{ Version = [semver]'1.5.0-prev016'; Duration = [TimeSpan]::FromSeconds(41) } | ConvertTo-MFJson

            #### OUTPUT
            {
              "Version": "1.5.0-prev016",
              "Duration": "00:00:41"
            }

        .OUTPUTS
            [String] - the JSON

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The results to convert
        [Parameter(ValueFromPipeline)]
        [AllowNull()]
        [object]$InputObject,
        #How deep to follow properties and lists. Anything deeper is written as text
        [Parameter()]
        [ValidateRange(1,50)]
        [int]$Depth = 12
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
        $items = [Collections.Generic.List[psobject]]::new()

        $plain = {
            param($Value, [int]$Level)
            if($null -eq $Value){ return $null }
            #Not a switch, which would go through a list's items rather than test the list
            if($Value -is [string] -or $Value -is [bool] -or $Value -is [decimal] -or ($Value -is [ValueType] -and $Value.GetType().IsPrimitive)){ return $Value }
            if($Value -is [char] -or $Value -is [enum]){ return $Value.ToString() }
            if($Value -is [semver] -or $Value -is [version] -or $Value -is [TimeSpan] -or $Value -is [guid] -or $Value -is [uri]){ return $Value.ToString() }
            if($Value -is [DateTime]){ return $Value.ToUniversalTime().ToString('o') }
            if($Value -is [DateTimeOffset]){ return $Value.ToString('o') }
            if($Value -is [IO.FileSystemInfo]){ return $Value.FullName }
            if($Level -ge $Depth){ return "$Value" }
            if($Value -is [Collections.IDictionary])
            {
                $out = [ordered]@{}
                foreach($key in $Value.Keys){ $out["$key"] = & $plain $Value[$key] ($Level + 1) }
                return $out
            }
            if($Value -is [Collections.IEnumerable])
            {
                $list = [Collections.Generic.List[object]]::new()
                foreach($entry in $Value){ $list.Add((& $plain $entry ($Level + 1))) }
                return ,$list.ToArray()
            }
            $out = [ordered]@{}
            foreach($property in $Value.PSObject.Properties)
            {
                if($property.MemberType -notin 'NoteProperty','Property','AliasProperty','ScriptProperty'){ continue }
                #A script property can throw, which shouldn't lose the rest
                #Assigned inside try, as a try block's output would unroll a list
                $propertyValue = $null
                try{ $propertyValue = $property.Value }catch{ $propertyValue = "Couldn't be read: $($_.Exception.Message)" }
                $out[$property.Name] = & $plain $propertyValue ($Level + 1)
            }
            $out
        }
    }
    process{
        $items.Add($InputObject)
    }
    end{
        $value = if($items.Count -eq 1){ & $plain $items[0] 0 }else{ ,@($items | ForEach-Object { & $plain $_ 1 }) }
        ConvertTo-Json -InputObject $value -Depth ($Depth + 2)
    }
}
