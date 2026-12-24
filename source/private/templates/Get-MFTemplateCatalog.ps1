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
              ForWorkflow   for a script in a folder of its own under scripts/, the optional workflow it's for, such as
                            SignRelease for scripts/signing/. A project has it only when one of its workflows calls it
              Source        the file in the resource folder
              Alternative   another template for the same path, with its own Name and Source: the detailed pull request template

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
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        #Names for Add-MFProjectWorkflow, by the template's file name
        $workflowNames = @{
            buildTest        = 'BuildTest'
            docsUpdate       = 'DocsUpdate'
            psgalleryRelease = 'PSGalleryRelease'
            projectRules     = 'ProjectRules'
        }
        #Folders under scripts/ that most projects never need, by the optional workflow that does
        $workflowScripts = @{ signing = 'SignRelease' }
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
                if($mapped){ [PSCustomObject]@{ ProjectPath = $mapped.ProjectPath; Optional = $mapped.Optional; Source = $file.FullName; Relative = $relative } }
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
            if($main)
            {
                $other = @($group.Group | Where-Object { $_.Optional })[0]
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

            $forWorkflow = if($projectPath -match '^scripts/(?<folder>[^/]+)/'){ $workflowScripts[$Matches.folder] }

            [PSCustomObject]@{
                ProjectPath = $projectPath
                Platform    = $platform
                Kind        = $kind
                RuleSet     = $ruleSet
                Optional    = [bool]$main.Optional
                Name        = $name
                ForWorkflow = $forWorkflow
                Source      = $main.Source
                Alternative = $alternative
            }
        }
    }
}
