function Clear-MFProjectSetting
{
    <#
        .SYNOPSIS
            Empties settings in a project's config, as New-MFProject leaves each when it isn't given

        .DESCRIPTION
            Changes the config it's given, and saves nothing. A setting that's always a list is left an empty list, as the
            workflows read it as one. The rest are left with no value.

        .EXAMPLE
            Clear-MFProjectSetting -Config $config -Setting IconUri, ModuleTags

            #### DESCRIPTION
            Empties iconUri and tags in a config read with Read-MFProjectConfig, for Save-MFProjectConfig to save.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #The project's settings, from Read-MFProjectConfig
        [Parameter(Mandatory)]
        [PSCustomObject]$Config,
        #The settings to empty, by the names of Update-MFProject's parameters
        [Parameter()]
        [AllowEmptyCollection()]
        [string[]]$Setting
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        #Where the config's name for a setting isn't the parameter's own
        $configName = @{ ModuleTags = 'tags' }
        $alwaysLists = 'PesterAdditionalRunners','ProjectRulesMustPass'
    }
    process{
        foreach($item in $Setting)
        {
            $name = if($configName[$item]){ $configName[$item] }else{ $item.Substring(0, 1).ToLowerInvariant() + $item.Substring(1) }
            #A setting already there keeps its name's own case, as names are matched without regard to it
            $existing = $Config.PSObject.Properties[$name]
            if($existing){ $name = $existing.Name }
            write-verbose "Clearing $name, which was: $(@($Config.$name) -join ', ')"
            $empty = $null
            if($item -in $alwaysLists){ $empty = [string[]]@() }
            $Config | Add-Member -NotePropertyName $name -NotePropertyValue $empty -Force
        }
    }
}