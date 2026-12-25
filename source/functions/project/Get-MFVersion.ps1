function Get-MFVersion
{
    <#
        .SYNOPSIS
            Says which ModuleForge is loaded, what it can do, and the shape of each command's -AsJson output

        .DESCRIPTION
            For a script or an AI assistant to check what it's working with, rather than guess from a version number:
              Version        the loaded ModuleForge's version, with its prerelease label, such as 1.6.0-prev008, which
                             Get-Module leaves out
              Features       what this ModuleForge can do, such as TestScope.Affected for Invoke-MFPreFlight
                             -TestScope Affected. Check for a feature, not a version: a feature stays listed while it's
                             there, under the same name
              OutputSchemas  the version of each -AsJson output's shape, such as Get-MFProject's. It goes up when a field
                             is added, renamed or removed, or changes type

            -Schema gives one command's -AsJson shape in full, as JSON Schema, only when asked, so the usual call stays short.

            A ModuleForge older than this command has none of it: Get-Command Get-MFVersion failing says as much.

        .EXAMPLE
            Get-MFVersion

            #### DESCRIPTION
            The loaded ModuleForge.

            #### OUTPUT
            Name          : ModuleForge
            Version       : 1.6.0-prev009
            Features      : {Build.PreRelease, Build.PreRelease.Import, CommitMessage.Check, CommitMessage.Range...}
            OutputSchemas : @{Find-MFRepeatedCode=1; Find-MFSimilarFunction=2; Get-MFProject=1; Get-MFProjectTemplate=1; Get-MFVersion=1; Invoke-MFPreFlight=1; Test-MFCommitMessage=1}

        .EXAMPLE
            (Get-MFVersion).Features -contains 'PreFlight.Snapshot'

            #### DESCRIPTION
            Whether this ModuleForge's Invoke-MFPreFlight has -Snapshot.

            #### OUTPUT
            True

        .EXAMPLE
            Get-MFVersion -Schema Get-MFProject -AsJson

            #### DESCRIPTION
            The shape of Get-MFProject -AsJson, as JSON Schema.

            #### OUTPUT
            {
              "$schema": "https://json-schema.org/draft/2020-12/schema",
              "title": "Get-MFProject -AsJson",
              ...
            }

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #A command whose -AsJson shape to give in full, as JSON Schema
        [Parameter()]
        [ArgumentCompleter({
            #Completers run outside the module, so ask the module's own command for its schemas. The word typed so far is
            #the third argument PowerShell passes, read from $args, as the others aren't needed
            $word = $args[2]
            (Get-MFVersion).OutputSchemas.PSObject.Properties.Name | Where-Object { $_ -like "$word*" }
        })]
        [string]$Schema,
        #Return JSON, for a script or an AI assistant to read
        [Parameter()]
        [switch]$AsJson
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        if($mockPsScriptRoot)
        {
            #Assume we are in pester test, and use the $mockPsScriptRoot param
            write-verbose 'Assuming PSScriptRoot from $mockPsScriptRoot. This should only be done for testing'
            $resourceFolder = Join-Path -Path $mockPsScriptRoot -ChildPath 'resource'
        }else{
            $resourceFolder = Join-Path -Path $PSScriptRoot -ChildPath 'resource'
        }

        #A schema's keys in a steady order, as a data file's hashtables have none: JSON Schema's own keywords first, then
        #the rest by name, so the same schema always reads the same
        $first = @('$schema', 'title', 'description', 'type', 'const', 'enum', 'properties', 'items', 'additionalProperties')
        $sorted = {
            param($Value)
            if($Value -is [Collections.IDictionary])
            {
                $ordered = [ordered]@{}
                $keys = @($Value.Keys | Sort-Object -Property @{ Expression = { $i = $first.IndexOf("$_"); if($i -lt 0){ $first.Count }else{ $i } } }, @{ Expression = { "$_" } })
                foreach($key in $keys){ $ordered["$key"] = & $sorted $Value[$key] }
                return $ordered
            }
            if($Value -is [array]){ return ,@($Value | ForEach-Object { & $sorted $_ }) }
            $Value
        }
    }
    process{
        $schemaFolder = Join-Path -Path $resourceFolder -ChildPath 'schemas'
        $schemas = [ordered]@{}
        foreach($file in Get-ChildItem -LiteralPath $schemaFolder -Filter '*.psd1' -File | Sort-Object -Property BaseName)
        {
            $schemas[$file.BaseName] = Import-PowerShellDataFile -LiteralPath $file.FullName
        }

        if($Schema)
        {
            $name = @($schemas.Keys).Where({ $_ -eq $Schema }, 'First')[0]
            if(!$name){ throw "No -AsJson schema for $Schema. There are schemas for: $(@($schemas.Keys) -join ', ')" }
            $shape = & $sorted $schemas[$name].Schema
            if($AsJson){ return ($shape | ConvertTo-Json -Depth 20) }
            return [PSCustomObject]$shape
        }

        $module = $MyInvocation.MyCommand.Module
        $version = if($module)
        {
            $prerelease = $module.PrivateData.PSData.Prerelease
            "$($module.Version)$(if($prerelease){ "-$prerelease" })"
        }
        $features = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $resourceFolder -ChildPath 'features.psd1')
        $outputSchemas = [ordered]@{}
        foreach($key in $schemas.Keys){ $outputSchemas[$key] = [int]$schemas[$key].Version }
        $result = [PSCustomObject][ordered]@{
            Name = 'ModuleForge'
            Version = $version
            Features = @($features.Keys | Sort-Object)
            OutputSchemas = [PSCustomObject]$outputSchemas
        }
        write-verbose "ModuleForge $version, $($result.Features.Count) features, $($outputSchemas.Count) schemas"
        if($AsJson){ ConvertTo-MFJson -InputObject $result }else{ $result }
    }
}
