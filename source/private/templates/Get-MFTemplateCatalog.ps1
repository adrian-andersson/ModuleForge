function Get-MFTemplateCatalog
{
    <#
        .SYNOPSIS
            Lists every file ModuleForge copies into a project, from its resource folder

        .DESCRIPTION
            One entry for each path in a project: the workflows and pull request templates for GitHub and Azure DevOps, the
            scripts, Build Test, and the Project Rules modules and settings. Each has:
              ProjectPath   where it goes in a project, with / between folders
              Platform      GitHub, AzureDevOps, or Any for the scripts, Build Test and Project Rules
              Kind          Workflow, PullRequestTemplate, Script, BuildTest or ProjectRule
              RuleSet       for Project Rules, the rule set it belongs to, such as CLM or SecretsScan
              Optional      for a workflow that's only there when a project enables it, from its .example name in ModuleForge
              Name          its name for Add-MFProjectWorkflow: an optional workflow's, such as BuildTest, or
                            PullRequestTemplate for the short pull request template, which has a second choice
              OnlyIfCalled  for a script in a folder under scripts/, such as scripts/signing/, which only a workflow runs. A
                            project has it only when one of its workflows calls it
              Source        the file in the resource folder
              Alternative   another template for the same path, with its own Name and Source: the detailed pull request template
              Variants      for releaseModule.yml, the template for each ReleaseBehaviour: NoSign, which is Source, and SimpleSign

            BuildDependencies.psd1 is left out: it's copied in once, then belongs to the project, as its pins are meant to change.

        .EXAMPLE
            Get-MFTemplateCatalog -ResourceFolder (Join-Path $PSScriptRoot 'resource') | Where-Object Optional

            #### DESCRIPTION
            The optional workflows a project can enable.

            #### OUTPUT
            ProjectPath                                   Platform    Name
            -----------                                   --------    ----
            .azuredevops/pipelines/buildTest.yml          AzureDevOps BuildTest
            .azuredevops/pipelines/projectRules.yml       AzureDevOps ProjectRules
            .github/workflows/buildTest.yml               GitHub      BuildTest

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #ModuleForge's resource folder
        [Parameter(Mandatory)]
        [string]$ResourceFolder
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="

        #Names for Add-MFProjectWorkflow, by the template's file name
        $workflowNames = @{
            buildTest        = 'BuildTest'
            docsUpdate       = 'DocsUpdate'
            psgalleryRelease = 'PSGalleryRelease'
            projectRules     = 'ProjectRules'
        }
    }
    process{
        $root = (Resolve-Path -LiteralPath $ResourceFolder -ErrorAction Stop).ProviderPath
        $entries = foreach($folder in 'github','azureDevOps','scripts','buildTest','projectRules')
        {
            $folderPath = Join-Path -Path $root -ChildPath $folder
            if(!(Test-Path -LiteralPath $folderPath)){ continue }
            foreach($file in Get-ChildItem -LiteralPath $folderPath -File -Recurse)
            {
                $relative = [IO.Path]::GetRelativePath($root, $file.FullName) -replace '\\', '/'
                $mapped = ConvertTo-MFTemplateProjectPath -ResourcePath $relative
                if($mapped){ [PSCustomObject]@{ ProjectPath = $mapped.ProjectPath; Optional = $mapped.Optional; Variant = $mapped.Variant; Source = $file.FullName; Relative = $relative } }
            }
        }

        foreach($group in $entries | Group-Object -Property ProjectPath | Sort-Object -Property Name)
        {
            $projectPath = $group.Name
            Write-Verbose "Cataloguing template: $projectPath"
            #A path with both a plain and a .example template, as the pull request template has, isn't optional:
            #the .example is a second choice for the same file
            $main = @($group.Group | Where-Object { !$_.Optional })[0]
            $alternative = $null
            $variants = $null
            $others = @($group.Group | Where-Object { $_.Variant })
            if($main -and $others)
            {
                $variants = [ordered]@{ NoSign = $main.Source }
                foreach($other in $others | Sort-Object -Property Variant){ $variants[$other.Variant] = $other.Source }
            }
            if($main)
            {
                $other = @($group.Group | Where-Object { $_.Optional -and !$_.Variant })[0]
                if($other){ $alternative = [PSCustomObject]@{ Name = 'DetailedPullRequestTemplate'; Source = $other.Source } }
            }else{
                $main = $group.Group[0]
            }

            $platform = switch -Wildcard ($projectPath){ '.github/*' { 'GitHub' } '.azuredevops/*' { 'AzureDevOps' } default { 'Any' } }
            $kind = switch -Wildcard ($projectPath){
                'scripts/*'                 { 'Script' }
                'buildTest/*'               { 'BuildTest' }
                'PSScriptAnalyzer/*'        { 'ProjectRule' }
                '*/pull_request_template.md' { 'PullRequestTemplate' }
                default                     { 'Workflow' }
            }
            $ruleSet = if($projectPath -match '^PSScriptAnalyzer/(rules|testRules)/(?<set>[^/]+)/'){ $Matches.set }elseif($projectPath -match '^PSScriptAnalyzer/(?<file>[^/]+\.psd1)$'){ @{ 'clm.psd1' = 'CLM'; 'compatibility.psd1' = 'Compatibility' }[$Matches.file] }
            $name = if($main.Optional)
            {
                $baseName = [IO.Path]::GetFileNameWithoutExtension($projectPath)
                if($workflowNames.ContainsKey($baseName)){ $workflowNames[$baseName] }else{ $baseName.Substring(0,1).ToUpper() + $baseName.Substring(1) }
            }elseif($alternative){
                #The usual choice for a path that has a second one, so Add-MFProjectWorkflow can switch back to it by name
                'PullRequestTemplate'
            }

            [PSCustomObject]@{
                ProjectPath = $projectPath
                Platform    = $platform
                Kind        = $kind
                RuleSet     = $ruleSet
                Optional    = [bool]$main.Optional
                Name        = $name
                OnlyIfCalled = $projectPath -match '^scripts/[^/]+/'
                Source      = $main.Source
                Alternative = $alternative
                Variants    = $variants
            }
        }
    }
}
