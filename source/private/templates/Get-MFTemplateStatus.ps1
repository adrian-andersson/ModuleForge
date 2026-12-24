function Get-MFTemplateStatus
{

    <#
        .SYNOPSIS
            Compares one of a project's files with ModuleForge's template for it, and says where it stands.

        .DESCRIPTION
            Returns:
                - Status, one of:
                    Current      the same as the template, or as its alternative
                    Outdated     the same as the template in an earlier ModuleForge, so the project hasn't changed it
                    Customised   the same as no ModuleForge template
                    Missing      not there
                    NotEnabled   not there, and optional
                - Version, for an outdated file, the last release with that version of the template. The project may have
                  been scaffolded by any release up to it
                - Source, the template an update would write. That's the alternative, such as the detailed pull request
                  template, when it's the one the project has

        .EXAMPLE
            Get-MFTemplateStatus -Template $template -Path ./.github/workflows/pesterTest.yml -History $history

            #### DESCRIPTION
            Compares a project's Pester workflow with the template, and with those of earlier releases.

            #### OUTPUT
            Status   Version Source
            ------   ------- ------
            Outdated 1.5.2   C:\...\resource\github\workflows\pesterTest.yml

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #One entry of Get-MFTemplateCatalog
        [Parameter(Mandatory)]
        [psobject]$Template,
        #Full path of the project's file, whether it's there or not
        [Parameter(Mandatory)]
        [string]$Path,
        #The template history: for each path, the hash of each earlier version, and the first and last releases with it
        [Parameter(Mandatory)]
        [hashtable]$History
    )
    process{
        write-verbose "Comparing $Path with $($Template.Source)"
        $status = 'Customised'
        $version = $null
        $source = $Template.Source

        if(!(Test-Path -LiteralPath $Path -PathType Leaf))
        {
            $status = if($Template.Optional){ 'NotEnabled' }else{ 'Missing' }
        }else{
            $hash = Get-MFTemplateHash -Path $Path
            $known = $History[$Template.ProjectPath]
            $knownAlternative = $History["$($Template.ProjectPath)|alternative"]
            if($hash -eq (Get-MFTemplateHash -Path $Template.Source))
            {
                $status = 'Current'
            }elseif($Template.Alternative -and $hash -eq (Get-MFTemplateHash -Path $Template.Alternative.Source)){
                $status = 'Current'
                $source = $Template.Alternative.Source
            }elseif($known -and $known.ContainsKey($hash)){
                $status = 'Outdated'
                $version = @($known[$hash])[-1]
            }elseif($Template.Alternative -and $knownAlternative -and $knownAlternative.ContainsKey($hash)){
                $status = 'Outdated'
                $version = @($knownAlternative[$hash])[-1]
                $source = $Template.Alternative.Source
            }
        }

        [PSCustomObject]@{ Status = $status; Version = $version; Source = $source }
    }
}
