function Get-MFTemplateUnreadSetting
{
    <#
        .SYNOPSIS
            Names the settings a project's own copy of a workflow doesn't read, though ModuleForge's template does

        .DESCRIPTION
            A workflow the project has changed is kept by Update-MFProjectTemplate, so it can stay as an earlier ModuleForge
            wrote it, from before a setting was added. The setting then does nothing in that workflow, with no error:
            coverageMustPass can be on while the Pester workflow never fails for coverage.

            This compares names, not behaviour. Of the settings given, it returns each one that is a workflow setting,
            is named in the template, and is named nowhere in the project's file. A file that names a setting in a
            comment only counts as reading it, so a quiet result isn't proof, but a name that's missing is.

        .EXAMPLE
            Get-MFTemplateUnreadSetting -Path .github/workflows/pesterTest.yml -Source $template.Source -Setting coverageMustPass, lintMustPass

            #### DESCRIPTION
            Which of the two the project's Pester workflow doesn't read. lintMustPass is never returned for it, as the
            Pester template doesn't read it either.

            #### OUTPUT
            coverageMustPass

        .OUTPUTS
            [String[]] - The settings' names, as they're written in moduleForgeConfig.xml. Nothing when there are none

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Setting', Justification='Used inside .Where({ }), which the rule doesn''t look in')]
    [OutputType([string])]
    PARAM(
        #The project's file
        [Parameter(Mandatory)]
        [string]$Path,
        #ModuleForge's template for it
        [Parameter(Mandatory)]
        [string]$Source,
        #The settings to check, usually the ones the project has set. Others aren't settings a workflow reads
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]$Setting
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="

        #The settings the workflows and pipelines read from moduleForgeConfig.xml. A test checks each is named in a template,
        #and that every check setting is here
        $workflowSettings = @(
            'pesterCoverageRunner','pesterAdditionalRunners','pesterCoverageTestsMustPass','pesterAdditionalMustPass'
            'coverageTarget','coverageMustPass','fileCoverageTarget','fileCoverageMustPass','noFilesWithZeroCoverage'
            'lintMustPass','projectRulesMustPass'
            'limitReleasesToBranches','publishStableToPSGallery','allowPSGalleryPublishForPrivateRepo','allowAZDTagRelease','releaseBehaviour','signPrereleases'
            'buildTestReleaseNotes'
        )
    }
    process{
        $wanted = @($workflowSettings.Where({ $_ -in $Setting }))
        if(!$wanted){ return }
        #Full paths, as .NET resolves a relative one from the process's folder, not PowerShell's location
        $template = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Source -ErrorAction Stop).ProviderPath)
        $own = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath)
        foreach($name in $wanted)
        {
            #As a whole word, so coverageTarget isn't found in fileCoverageTarget
            $word = "(?<![A-Za-z0-9])$([regex]::Escape($name))(?![A-Za-z0-9])"
            if($template -match $word -and $own -notmatch $word)
            {
                write-verbose "$Path doesn't name $name, which its template does"
                $name
            }
        }
    }
}
