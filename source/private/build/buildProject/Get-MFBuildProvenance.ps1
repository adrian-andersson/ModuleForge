function Get-MFBuildProvenance
{
    <#
        .SYNOPSIS
            Gathers the build provenance a module records: the ModuleForge that built it, when, and the CI run

        .DESCRIPTION
            Returns the ModuleForge version, with any prerelease label, the SHA256 of the loaded ModuleForge's psd1 and
            psm1, the build date, the CI source and run as the project's sourceProvenance setting allows, and the psm1
            header comment that records them.

            The prerelease label lives in PrivateData.PSData.Prerelease, as a manifest's ModuleVersion can't hold one,
            so Get-Module's Version alone drops it. The hashes match the SHA256 checksums published on the ModuleForge
            GitHub release, so a consumer can check which ModuleForge build made the module.

        .EXAMPLE
            $provenance = Get-MFBuildProvenance -Config $config -ConfigFile 'moduleForgeConfig.xml'

            #### DESCRIPTION
            Gathers the provenance for a build, reading sourceProvenance from the project's config

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's config, as Read-MFProjectConfig returns it
        [Parameter(Mandatory)]
        [object]$Config,
        #The config file's name, for the error when sourceProvenance isn't one ModuleForge knows
        [Parameter()]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    process{
        write-verbose 'Gathering the ModuleForge build provenance'
        $moduleForgeDetails = (get-module 'ModuleForge' |Sort-Object -Property Version -Descending|select-object -First 1)
        if($moduleForgeDetails)
        {
            $mfVersion = $moduleForgeDetails.version.tostring()
            $mfPrerelease = $moduleForgeDetails.PrivateData.PSData.Prerelease
            if($mfPrerelease)
            {
                $mfVersion = "$mfVersion-$mfPrerelease"
            }
            #Hash the ModuleForge psd1/psm1 from the loaded module base. Guard each so a hashing failure
            #(e.g. an unusual module layout) degrades to 'unknown' rather than failing the build.
            $mfPsd1Path = join-path -path $moduleForgeDetails.ModuleBase -ChildPath 'ModuleForge.psd1'
            $mfPsm1Path = join-path -path $moduleForgeDetails.ModuleBase -ChildPath 'ModuleForge.psm1'
            $mfPsd1Hash = if(test-path $mfPsd1Path){(Get-FileHash -Path $mfPsd1Path -Algorithm SHA256).Hash.ToLower()}else{'unknown'}
            $mfPsm1Hash = if(test-path $mfPsm1Path){(Get-FileHash -Path $mfPsm1Path -Algorithm SHA256).Hash.ToLower()}else{'unknown'}
        }else{
            write-verbose 'ModuleForge is not loaded as a module, so its version and hashes are unknown'
            $mfVersion = 'unknown'
            $mfPsd1Hash = 'unknown'
            $mfPsm1Hash = 'unknown'
        }

        #Single timestamp shared by the psm1 header and the manifest provenance block. With its UTC offset, as CI
        #runners use UTC and local builds use local time, so the same text could otherwise mean different times
        $mfBuildDate = get-date -format 'yyyy-MM-ddTHH:mm:sszzz'
        #The CI run and commit this was built from, so the module can be traced back to them once installed.
        #Nothing outside GitHub Actions or Azure Pipelines, so local builds don't record any of this.
        #The project's sourceProvenance setting decides how much: Auto (the default, and for configs made before
        #the setting existed), Full, Minimal or None. A private repository isn't named in the module unless it asks
        $sourceProvenance = if($Config.sourceProvenance){ "$($Config.sourceProvenance)" }else{ 'Auto' }
        if($sourceProvenance -notin 'Auto','Full','Minimal','None')
        {
            throw "sourceProvenance in $ConfigFile is '$sourceProvenance'. It should be Auto, Full, Minimal or None. Set it with Update-MFProject -SourceProvenance"
        }
        $ciProvenance = if($sourceProvenance -ne 'None'){ Get-MFCIProvenance -Detail $sourceProvenance }else{ write-verbose 'sourceProvenance is None, so no CI source is recorded' }
        #Every value goes through ConvertTo-MFCommentText, as the header is a comment in the built module, and a value
        #that ended the comment, which a branch name can, would leave the rest of it as code. Source keeps each value as
        #it was, for the manifest, which holds it as an escaped string
        $ciHeader = if($ciProvenance){ ($ciProvenance.GetEnumerator().ForEach{ "`n`tSource $($_.Key): $(ConvertTo-MFCommentText -Text $_.Value)" }) -join '' }
        $headerValues = foreach($value in $mfVersion, $mfPsd1Hash, $mfPsm1Hash, $mfBuildDate){ ConvertTo-MFCommentText -Text $value }
        [PSCustomObject]@{
            Version    = $mfVersion
            Psd1SHA256 = $mfPsd1Hash
            Psm1SHA256 = $mfPsm1Hash
            BuildDate  = $mfBuildDate
            Source     = $ciProvenance
            Header     = "<#`nModule built with ModuleForge`n`t ModuleForge Version: $($headerValues[0])`n`tModuleForge psd1 SHA256: $($headerValues[1])`n`tModuleForge psm1 SHA256: $($headerValues[2])`n`tBuildDate: $($headerValues[3])$ciHeader`n#>"
        }
    }
}
