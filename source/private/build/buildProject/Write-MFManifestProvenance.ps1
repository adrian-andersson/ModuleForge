function Write-MFManifestProvenance
{
    <#
        .SYNOPSIS
            Writes the ModuleForge build provenance section into a manifest, over the placeholder the build left there

        .DESCRIPTION
            New-ModuleManifest writes a nested hashtable in custom PrivateData as 'System.Collections.Hashtable',
            losing its values. So the build gives PrivateData.ModuleForge a placeholder string, and this writes the real
            section over it once the manifest exists, keeping the manifest's indent and line endings.

            It then reads the manifest back, and stops rather than leave a manifest that doesn't load.

        .EXAMPLE
            Write-MFManifestProvenance -ManifestFile $manifestFile -Placeholder 'ModuleForgeProvenancePlaceholder' -Provenance $provenance

            #### DESCRIPTION
            Replaces the line ModuleForge = 'ModuleForgeProvenancePlaceholder' with the provenance section

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #The manifest New-ModuleManifest wrote
        [Parameter(Mandatory)]
        [string]$ManifestFile,
        #The placeholder string the build gave PrivateData.ModuleForge
        [Parameter(Mandatory)]
        [string]$Placeholder,
        #The provenance to write, in the order it should appear
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Provenance
    )
    process{
        write-verbose 'Writing the ModuleForge build provenance section into the manifest'
        $manifestText = Get-Content -LiteralPath $ManifestFile -Raw
        $placeholderPattern = "(?m)^(?<indent>[ \t]*)ModuleForge = '$([regex]::Escape($Placeholder))'[ \t]*\r?$"
        $placeholderMatch = [regex]::Match($manifestText, $placeholderPattern)
        if(!$placeholderMatch.Success)
        {
            throw 'Unable to find where to write the ModuleForge build provenance in the manifest'
        }
        $newline = if($manifestText.Contains("`r`n")){ "`r`n" }else{ "`n" }
        $section = (Format-MFManifestBlock -Name 'ModuleForge' -Data $Provenance -Indent $placeholderMatch.Groups['indent'].Value) -replace "`n",$newline
        $manifestText = $manifestText.Remove($placeholderMatch.Index, $placeholderMatch.Length).Insert($placeholderMatch.Index, $section)
        Set-Content -LiteralPath $ManifestFile -Value $manifestText -NoNewline -Encoding utf8
        #Stop rather than publish a manifest that doesn't load
        $null = Import-PowerShellDataFile -LiteralPath $ManifestFile -ErrorAction Stop
    }
}
