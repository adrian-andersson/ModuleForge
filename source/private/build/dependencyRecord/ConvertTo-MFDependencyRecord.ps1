function ConvertTo-MFDependencyRecord
{
    <#
        .SYNOPSIS
            Reads a build setup file, and gives the dependency record a manifest holds: Dependencies, BuildToolDependencies and Environment

        .DESCRIPTION
            scripts/Install-MFBuildDependencies.ps1 -SavePath writes the build setup file, mfBuildSetup.json. This
            builds the record from it field by field, so nothing else in the file reaches a manifest, whatever the
            file holds: each entry gets only Name, Version, Author, LicenseUri, Repository, RepositoryUri, Psd1SHA256,
            Psm1SHA256, ContentSHA256, DependsOn, Direct and Installed, and the environment only PSVersion, PSEdition, OS,
            Platform, Architecture and RunnerImage.

            Every value is a string, a true or false, or a list of strings, as Format-MFManifestBlock writes them.
            A value with no text is left out, as is an Environment with nothing in it, and a line break in a value
            becomes a space. Both lists are always there, empty when the file has nothing for them.

        .EXAMPLE
            $record = ConvertTo-MFDependencyRecord -SetupFile ./mfBuildSetup.json

            #### DESCRIPTION
            The record, as an ordered dictionary, for Format-MFManifestBlock to write

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    PARAM(
        #The build setup file, mfBuildSetup.json
        [Parameter(Mandatory)]
        [string]$SetupFile
    )
    process{
        $setupItem = Get-Item -LiteralPath $SetupFile -ErrorAction Stop
        write-verbose "Reading the build setup file $($setupItem.FullName)"
        $setup = Get-Content -LiteralPath $setupItem.FullName -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if($setup -isnot [System.Collections.IDictionary] -or "$($setup.SchemaVersion)" -ne '1')
        {
            throw "$($setupItem.FullName) isn't a build setup file this ModuleForge reads: its SchemaVersion should be 1"
        }

        #One line of text, whatever the file had
        $clean = { param($Value) ("$Value" -replace '\s*[\r\n]+\s*', ' ').Trim() }
        $record = [ordered]@{}
        foreach($list in 'Dependencies', 'BuildToolDependencies')
        {
            $entries = @($setup[$list] | Where-Object { $_ -is [System.Collections.IDictionary] })
            write-verbose "$list has $($entries.Count) entries"
            $record[$list] = @(
                foreach($entry in $entries)
                {
                    $written = [ordered]@{}
                    foreach($field in 'Name', 'Version', 'Author', 'LicenseUri', 'Repository', 'RepositoryUri', 'Psd1SHA256', 'Psm1SHA256', 'ContentSHA256')
                    {
                        $value = & $clean $entry[$field]
                        if($value){ $written[$field] = $value }
                    }
                    $written.DependsOn = [string[]]@($entry.DependsOn | ForEach-Object { & $clean $_ } | Where-Object { $_ })
                    $written.Direct = [bool]$entry.Direct
                    $written.Installed = [bool]$entry.Installed
                    $written
                }
            )
        }
        $environment = [ordered]@{}
        if($setup.Environment -is [System.Collections.IDictionary])
        {
            foreach($field in 'PSVersion', 'PSEdition', 'OS', 'Platform', 'Architecture', 'RunnerImage')
            {
                $value = & $clean $setup.Environment[$field]
                if($value){ $environment[$field] = $value }
            }
        }
        if($environment.Count){ $record.Environment = $environment }
        $record
    }
}
