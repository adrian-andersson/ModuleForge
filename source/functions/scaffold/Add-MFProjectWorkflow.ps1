function Add-MFProjectWorkflow
{
    <#
        .SYNOPSIS
            Turns on one of ModuleForge's optional workflows in a project, by name

        .DESCRIPTION
            Adds an optional workflow, or pipeline on Azure DevOps, for each platform the project uses:
              BuildTest                     installs the module just published, and checks it exports what the source declares
              DocsUpdate                    updates the docs site from the module's help, on GitHub
              PSGalleryRelease              publishes a release to PSGallery, on GitHub
              ProjectRules                  runs the project's own PSScriptAnalyzer rules on pull requests. See Add-MFProjectRules
              ReleaseHandover               releases when a pull request merges, if someone with write access asked
                                            for it on the pull request. See the workflow's header. A new project's
                                            scaffold already has it, so this is for a project made before that, or one
                                            that deleted it
              SignRelease                   signs a copy of a release with the organisation's code signing certificate. It
                                            needs the certificate as secrets first. See the workflow's header. Most
                                            projects don't need it
              DetailedPullRequestTemplate   the longer pull request template, with a fuller checklist, in place of the short one
              PullRequestTemplate           the short pull request template, the default, to switch back from the detailed one

            A project that still has a workflow's .example file, from an earlier ModuleForge, has it renamed, keeping any
            changes made to it. A workflow that's already there is left alone, unless it's an unchanged ModuleForge template
            being swapped, such as the short pull request template for the detailed one. -Force replaces it anyway.

            Any of ModuleForge's scripts the workflow calls that the project hasn't got are added with it, such as the
            signing scripts for SignRelease, which no other workflow needs. To put back one that's been deleted, run it again.

            On Azure DevOps, create a pipeline for each new file, as Azure DevOps doesn't pick them up by itself.
            Turning on DocsUpdate also pins Microsoft.PowerShell.PlatyPS, which only it needs, in BuildDependencies.psd1,
            unless the file already lists it.
            Get-MFProjectTemplate shows which are turned on. CONVENTIONS.md's Project facts, which list them, are
            brought up to date.

        .EXAMPLE
            Add-MFProjectWorkflow -Name BuildTest

            #### DESCRIPTION
            Turns on Build Test, for GitHub, Azure DevOps or both, as the project uses.

            #### OUTPUT
            Path                                  Action
            ----                                  ------
            .github/workflows/buildTest.yml       Added

        .EXAMPLE
            Add-MFProjectWorkflow -Name PSGalleryRelease,DocsUpdate -Platform GitHub

            #### DESCRIPTION
            Turns on publishing to PSGallery and the docs update, for GitHub.

            #### OUTPUT
            Path                                    Action
            ----                                    ------
            .github/workflows/psgalleryRelease.yml  Added
            .github/workflows/docsUpdate.yml        Added

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([PSCustomObject])]
    PARAM(
        #The workflows to turn on
        [Parameter(Mandatory)]
        [ValidateSet('BuildTest','DocsUpdate','PSGalleryRelease','ProjectRules','ReleaseHandover','SignRelease','DetailedPullRequestTemplate','PullRequestTemplate')]
        [string[]]$Name,
        #The platforms to add them for. By default, each platform the project already has ModuleForge's workflows for
        [Parameter()]
        [ValidateSet('GitHub','AzureDevOps')]
        [string[]]$Platform,
        #Root path of the module. Uses the current working directory by default
        [Parameter()]
        [alias('Path')]
        [string]$ModulePath = $(Get-Location).Path,
        #Replace the workflow even if it's there and changed
        [switch]$Force,
        #Module Config reference
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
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
        if(!(Test-Path -LiteralPath $resourceFolder))
        {
            throw 'Unable to find the resource folder in the ModuleForge module'
        }
        $catalog = @(Get-MFTemplateCatalog -ResourceFolder $resourceFolder)
    }
    process{
        $root = (Resolve-Path -LiteralPath $ModulePath -ErrorAction Stop).ProviderPath
        if(!(Test-Path -LiteralPath (Join-Path -Path $root -ChildPath $ConfigFile)))
        {
            throw "No ModuleForge config found in $root. Please check your module path"
        }
        $platforms = if($Platform){ $Platform }else{ @(Get-MFProjectPlatform -ModulePath $root -Catalog $catalog) }
        if(!$platforms)
        {
            throw 'This project has none of ModuleForge''s GitHub or Azure DevOps workflows, so there''s nowhere to add one. Run Add-MFGithubScaffold or Add-MFAzureDevOpsScaffold first, or give -Platform'
        }
        $changed = $false
        #Each one that's on by the end is read for the scripts it calls
        $turnedOn = [Collections.Generic.List[string]]::new()

        foreach($workflow in $Name | Select-Object -Unique)
        {
            foreach($platformName in $platforms)
            {
                #The detailed pull request template is the second choice for the pull request template's path
                $template = if($workflow -eq 'DetailedPullRequestTemplate')
                {
                    $catalog.Where({ $_.Platform -eq $platformName -and $_.Alternative.Name -eq $workflow }, 'First')[0]
                }else{
                    $catalog.Where({ $_.Platform -eq $platformName -and $_.Name -eq $workflow }, 'First')[0]
                }
                if(!$template)
                {
                    Write-Warning "$workflow isn't available for $platformName"
                    continue
                }
                $source = if($workflow -eq 'DetailedPullRequestTemplate'){ $template.Alternative.Source }else{ $template.Source }
                $destination = Join-Path -Path $root -ChildPath $template.ProjectPath
                $example = "$destination.example"
                $action = $null
                if($template.Kind -eq 'Workflow'){ $turnedOn.Add($destination) }

                if(Test-Path -LiteralPath $destination -PathType Leaf)
                {
                    $existing = Get-MFTemplateHash -Path $destination
                    if($existing -eq (Get-MFTemplateHash -Path $source))
                    {
                        write-verbose "$($template.ProjectPath) is already turned on"
                        continue
                    }
                    #Safe to replace when it's an unchanged ModuleForge template, such as the short pull request template
                    $status = (Get-MFProjectTemplate -ModulePath $root -ConfigFile $ConfigFile -WarningAction SilentlyContinue).Where({ $_.Path -eq $template.ProjectPath }, 'First')[0].Status
                    if($status -notin 'Current','Outdated' -and !$Force)
                    {
                        Write-Warning "$($template.ProjectPath) is there, with changes, so it's left as it is. Use -Force to replace it"
                        continue
                    }
                    if($PSCmdlet.ShouldProcess($template.ProjectPath, "Replace with ModuleForge's $workflow template"))
                    {
                        Copy-Item -LiteralPath $source -Destination $destination -Force
                        $action = 'Replaced'
                    }
                }elseif($workflow -ne 'PullRequestTemplate' -and (Test-Path -LiteralPath $example -PathType Leaf)){
                    #Not for the short pull request template, as an earlier ModuleForge's .example of it is the detailed one
                    #Rename rather than copy, to keep any changes made to the example
                    if($PSCmdlet.ShouldProcess($template.ProjectPath, "Turn on by renaming its .example file"))
                    {
                        Rename-Item -LiteralPath $example -NewName (Split-Path -Path $destination -Leaf)
                        $action = 'Renamed'
                    }
                }else{
                    if($PSCmdlet.ShouldProcess($template.ProjectPath, "Add ModuleForge's $workflow template"))
                    {
                        $folder = Split-Path -Path $destination -Parent
                        #-Force, so a folder that's already there isn't an error
                        $null = New-Item -ItemType Directory -Path $folder -Force
                        Copy-Item -LiteralPath $source -Destination $destination
                        $action = 'Added'
                    }
                }

                #Left as it was, or -WhatIf
                if(!$action){ continue }
                $changed = $true
                if($platformName -eq 'AzureDevOps' -and $template.Kind -eq 'Workflow')
                {
                    Write-Warning "Azure DevOps doesn't create pipelines by itself. Create a pipeline for $($template.ProjectPath)"
                    #Two more steps only a person with the project's settings can take, as its header says
                    if($workflow -eq 'ReleaseHandover')
                    {
                        Write-Warning "Then add that pipeline to the default branch's policies as a build validation, set to Optional, so it posts the release comment on each pull request"
                        Write-Warning "And on Build and Release's security, set Queue builds and Edit queue build configuration to Allow for the project's build service, '<Project> Build Service (<organization>)', so it can start a release"
                    }elseif($workflow -eq 'SignRelease'){
                        Write-Warning "Then give it the signing certificate as two secret variables, as its header says"
                        Write-Warning "And on that pipeline's security, set Queue builds and Edit queue build configuration to Allow for the project's build service, '<Project> Build Service (<organization>)', so Build and Release can start it"
                    }
                }
                [PSCustomObject]@{ Path = $template.ProjectPath; Action = $action }
                #The docs update is the only workflow that needs PlatyPS, so BuildDependencies.psd1 only pins it now
                if($workflow -eq 'DocsUpdate' -and (Add-MFBuildDependency -ModulePath $root -Name 'Microsoft.PowerShell.PlatyPS' -Version '[1.0.3, 2.0.0)'))
                {
                    [PSCustomObject]@{ Path = 'BuildDependencies.psd1'; Action = 'Pinned Microsoft.PowerShell.PlatyPS' }
                }
            }
        }
        #With -WhatIf, a new one isn't there to read
        $toRead = @($turnedOn | Where-Object { Test-Path -LiteralPath $_ })
        foreach($script in $(if($toRead){ (Get-MFWorkflowScript -ModulePath $root -Catalog $catalog -WorkflowPath $toRead).Where({ !$_.Exists -and $_.Template }) }))
        {
            if(!$PSCmdlet.ShouldProcess($script.Path, "Add ModuleForge's script, which $($script.UsedBy) calls")){ continue }
            $destination = Join-Path -Path $root -ChildPath $script.Path
            $null = New-Item -ItemType Directory -Path (Split-Path -Path $destination -Parent) -Force
            Copy-Item -LiteralPath $script.Template.Source -Destination $destination
            [PSCustomObject]@{ Path = $script.Path; Action = 'Added' }
        }
        #CONVENTIONS.md lists the workflows turned on, so bring it up to date
        if($changed){ Update-MFConventionsBlock -ModulePath $root -ConfigFile $ConfigFile }
    }
}
