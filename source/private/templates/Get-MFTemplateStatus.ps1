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
                - Note, when there's something else to say about it

            releaseModule.yml has a template for each ReleaseBehaviour, and only the one the project's setting asks for is
            Current. An unchanged one for another behaviour is Outdated, so an update replaces it.

        .EXAMPLE
            Get-MFTemplateStatus -Template $template -Path ./.github/workflows/pesterTest.yml -History $history

            #### DESCRIPTION
            Compares a project's Pester workflow with the template, and with those of earlier releases.

            #### OUTPUT
            Status   Version Source                                             Note
            ------   ------- ------                                             ----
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
        [hashtable]$History,
        #The project's ReleaseBehaviour setting, which says which releaseModule.yml it should have
        [Parameter()]
        [string]$ReleaseBehaviour = 'NoSign'
    )
    process{
        write-verbose "Comparing $Path with $($Template.Source)"
        $status = 'Customised'
        $version = $null
        $source = $Template.Source
        $note = $null
        #Each template the file could be, the one it should be first, with the name its history is kept under
        $choices = @(
            if($Template.Variants)
            {
                $wanted = if($Template.Variants.Contains($ReleaseBehaviour)){ $ReleaseBehaviour }else{ 'NoSign' }
                $source = $Template.Variants[$wanted]
                foreach($name in @($wanted) + @($Template.Variants.Keys).Where({ $_ -ne $wanted }))
                {
                    @{ Source = $Template.Variants[$name]; Key = "$($Template.ProjectPath)$(if($name -ne 'NoSign'){ "|$name" })"; Behaviour = $name }
                }
            }else{
                @{ Source = $Template.Source; Key = $Template.ProjectPath }
                if($Template.Alternative){ @{ Source = $Template.Alternative.Source; Key = "$($Template.ProjectPath)|alternative" } }
            }
        )

        if(!(Test-Path -LiteralPath $Path -PathType Leaf))
        {
            $status = if($Template.Optional){ 'NotEnabled' }else{ 'Missing' }
        }else{
            $hash = Get-MFTemplateHash -Path $Path
            $match = $choices.Where({ $hash -eq (Get-MFTemplateHash -Path $_.Source) }, 'First')[0]
            if($match){ $status = 'Current' }
            else
            {
                $match = $choices.Where({ $History[$_.Key] -and $History[$_.Key].ContainsKey($hash) }, 'First')[0]
                if($match)
                {
                    $status = 'Outdated'
                    $version = @($History[$match.Key][$hash])[-1]
                }
            }

            if($match -and !$match.Behaviour){ $source = $match.Source }
            if($Template.Variants)
            {
                #One the project has changed still says which behaviour it's for, on a line Build and Release reads
                $has = if($match){ $match.Behaviour }elseif([IO.File]::ReadAllText($Path) -match '(?m)^# ReleaseBehaviour: (\w+)'){ $Matches[1] }else{ 'NoSign' }
                if($has -ne $wanted)
                {
                    $note = "This is the one for $has, and the project's ReleaseBehaviour is $wanted, so Build and Release stops. $(if($match){ 'Update-MFProjectTemplate replaces it' }else{ "It has your changes, so it's kept. Update-MFProjectTemplate -WriteNew writes the one for $wanted beside it, to bring them across" })"
                    if($match){ $status = 'Outdated' }
                }
            }
        }

        [PSCustomObject]@{ Status = $status; Version = $version; Source = $source; Note = $note }
    }
}
