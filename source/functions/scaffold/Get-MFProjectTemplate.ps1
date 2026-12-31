function Get-MFProjectTemplate
{
    <#
        .SYNOPSIS
            Shows whether each workflow, script and Project Rules file ModuleForge gave a project is up to date

        .DESCRIPTION
            Checks every file ModuleForge copies into a project, without changing anything: the GitHub workflows and pull
            request template, the Azure DevOps pipelines and pull request template, the scripts, Build Test, and the Project
            Rules a project has. Only the platforms the project uses are checked, by whether it has any of their workflows or
            pull request templates, and only the rule sets in its PSScriptAnalyzer folder.

            Each file has a Status:
              Current      the same as the template this ModuleForge has
              Outdated     the same as a template an earlier ModuleForge had, named in Version, so it can be updated safely.
                           Also a releaseModule.yml for another ReleaseBehaviour than the project's setting, as Note says
              Customised   the same as no ModuleForge template, so it's been changed, or came from somewhere else. Every
                           update keeps it as it is, so it can predate a setting. When a workflow doesn't name a
                           setting the project has set, and ModuleForge's template reads, Note names the setting
              Missing      not there, though the project should have it. A script in a subfolder of scripts/ is one only a
                           workflow runs, so it's listed only when it's there, or when one of the project's workflows
                           calls it, once that workflow is up to date
              Moved        a script that's now in another folder, named in MovedTo. Update-MFProjectTemplate moves it
              NotEnabled   an optional workflow the project hasn't turned on. Add-MFProjectWorkflow turns one on
              Leftover     a file an earlier ModuleForge left, with what to do in Note. Either a .example file, from before
                           optional workflows were turned on by name: delete it if its workflow is on, or turn the workflow
                           on with Add-MFProjectWorkflow, which keeps any changes made to it. Or a script this ModuleForge
                           has moved, or doesn't need. Removable says whether Update-MFProjectTemplate deletes it, as
                           it does when it's unchanged and nothing calls it
              Merge        a .new file Update-MFProjectTemplate -WriteNew wrote beside one with your changes, or
                           Add-MFConventions -WriteNew beside CONVENTIONS.md. Bring across what you need from it, then
                           delete it

            CONVENTIONS.md, from Add-MFConventions, is the project's own, apart from the block of project facts between
            its <!-- moduleforge:start --> and <!-- moduleforge:end --> markers. That block is Current when it matches the
            project's settings, and Outdated when they've changed, such as a workflow turned on, or a prefix added.

            It also warns when git doesn't ignore build/, which a local build writes.

            Line endings and white space at the end of a file are ignored, as git and editors change them.
            Update-MFProjectTemplate brings Outdated and Missing files up to date, and sets out the changes for Customised ones.
            It moves a Moved script, and deletes a Leftover one only when it's Removable. It leaves any other Leftover file,
            and each Merge one, alone, as deleting it is the project's choice, and warns about each Leftover.
            -AsJson returns them as one JSON array, with every field, for a script or an AI assistant.

        .EXAMPLE
            Get-MFProjectTemplate

            #### DESCRIPTION
            Every file ModuleForge manages in the project in the current folder.

            #### OUTPUT
            Path                                   Status     Version
            ----                                   ------     -------
            .github/PULL_REQUEST_TEMPLATE.md       Current
            .github/workflows/buildandrelease.yml  Customised
            .github/workflows/buildTest.yml        NotEnabled
            .github/workflows/pesterTest.yml       Outdated   1.4.1
            scripts/Invoke-MFPester.ps1            Outdated   1.4.1

        .EXAMPLE
            Get-MFProjectTemplate | Where-Object Status -ne 'Current'

            #### DESCRIPTION
            Only the files that need attention.

            #### OUTPUT
            Path                                   Status     Version
            ----                                   ------     -------
            .github/workflows/buildandrelease.yml  Customised
            .github/workflows/pesterTest.yml       Outdated   1.4.1

        .EXAMPLE
            Get-MFProjectTemplate -AsJson

            #### DESCRIPTION
            Every file, as JSON, with its full path and the template an update would write.

            #### OUTPUT
            [
              {
                "Path": ".github/workflows/pesterTest.yml",
                "Status": "Outdated",
                "Version": "1.4.1",
                ...
              },
              ...
            ]

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ModulePath', Justification='Used inside & { }, which the rule doesn''t look in')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ConfigFile', Justification='Used inside & { }, which the rule doesn''t look in')]
    [OutputType([PSCustomObject])]
    PARAM(
        #Root path of the module. Uses the current working directory by default
        [Parameter(ValueFromPipelineByPropertyName)]
        [alias('Path')]
        [string]$ModulePath = $(Get-Location).Path,
        #Return JSON, with every field, for a script or an AI assistant to read
        [Parameter()]
        [switch]$AsJson,
        #Module Config reference
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="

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
        $historyPath = Join-Path -Path $resourceFolder -ChildPath 'templateHistory.psd1'
        $history = if(Test-Path -LiteralPath $historyPath){ Import-PowerShellDataFile -LiteralPath $historyPath }else{ @{} }
        $catalog = @(Get-MFTemplateCatalog -ResourceFolder $resourceFolder)
        $collected = [Collections.Generic.List[psobject]]::new()

        #One row, with every field whichever kind it is, so a caller can read any of them
        $newRow = {
            param([hashtable]$Field)
            $row = [ordered]@{ PSTypeName = 'ModuleForge.ProjectTemplate' }
            foreach($name in 'Path','Status','Version','Platform','Kind','Name','FullPath','Source','MovedTo','Removable','Block','Note'){ $row[$name] = $Field[$name] }
            if(!$row.Platform){ $row.Platform = 'Any' }
            $row.Removable = [bool]$row.Removable
            [PSCustomObject]$row
        }
    }
    process{
        #Gathered, so -AsJson can return them together
        $items = @(& {
            $root = (Resolve-Path -LiteralPath $ModulePath -ErrorAction Stop).ProviderPath
            if(!(Test-Path -LiteralPath (Join-Path -Path $root -ChildPath $ConfigFile)))
            {
                throw "No ModuleForge config found in $root. Please check your module path"
            }

            #What the project uses: its platforms, by their templates, and its rule sets, by what's in PSScriptAnalyzer
            $platforms = @('Any') + @(Get-MFProjectPlatform -ModulePath $root -Catalog $catalog)
            $rulesFolder = Join-Path -Path $root -ChildPath 'PSScriptAnalyzer'
            $ruleSets = @(
                foreach($folder in 'rules','testRules')
                {
                    Get-ChildItem -LiteralPath (Join-Path -Path $rulesFolder -ChildPath $folder) -Directory -ErrorAction Ignore | ForEach-Object { $_.Name }
                }
                if(Test-Path -LiteralPath (Join-Path -Path $rulesFolder -ChildPath 'clm.psd1')){ 'CLM' }
                if(Test-Path -LiteralPath (Join-Path -Path $rulesFolder -ChildPath 'compatibility.psd1')){ 'Compatibility' }
            )
            write-verbose "Platforms: $($platforms -join ', '). Rule sets: $($ruleSets -join ', ')"

            #The settings the project has set, to check a workflow it has changed still reads them. A config that can't be
            #read is another command's to report
            $config = $null
            $setSettings = @(
                try{
                    $config = Read-MFProjectConfig -Path (Join-Path -Path $root -ChildPath $ConfigFile) -ErrorAction Stop
                    #A config saved from a hashtable reads back as one, whose names are its keys
                    $names = if($config -is [Collections.IDictionary]){ @($config.Keys) }else{ @($config.PSObject.Properties.Name) }
                    #An empty list or text is the same as not set
                    $names.Where({ "$($config.$_)" -ne '' })
                }catch{
                    write-verbose "Couldn't read the settings, so customised workflows aren't checked against them: $($_.Exception.Message)"
                }
            )

            #Each workflow as an update would leave it: ModuleForge's template for an outdated one, and the project's own file
            #otherwise. What they call, not what the old ones did, is what the project needs. So the scripts come last
            $workflowText = @{}
            foreach($file in Get-MFWorkflowFile -ModulePath $root){ $workflowText[$file.Path] = $file.FullName }
            $called = $null
            $moved = @()
            foreach($template in $catalog.Where({ $_.Kind -ne 'Script' }) + $catalog.Where({ $_.Kind -eq 'Script' }))
            {
                if($template.Kind -eq 'Script' -and $null -eq $called)
                {
                    $called = @(if($workflowText.Count){ Get-MFWorkflowScript -ModulePath $root -Catalog $catalog -WorkflowPath @($workflowText.Values) })
                    $moved = @(Get-MFMovedScript -ModulePath $root -Catalog $catalog -History $history -Called $called)
                }
                if($template.Platform -notin $platforms){ continue }
                if($template.Kind -eq 'ProjectRule' -and $template.RuleSet -notin $ruleSets){ continue }
                Write-Verbose "Checking template: $($template.ProjectPath)"

                $fullPath = Join-Path -Path $root -ChildPath $template.ProjectPath
                #Not this project's to have, or about to be moved there, so not missing either
                if(!(Test-Path -LiteralPath $fullPath -PathType Leaf) -and (($template.OnlyIfCalled -and $template.ProjectPath -notin $called.Path) -or $template.ProjectPath -in $moved.MovedTo)){ continue }
                #The template an update would write is the alternative, such as the detailed pull request template, if
                #that's the one the project has
                $found = Get-MFTemplateStatus -Template $template -Path $fullPath -History $history -ReleaseBehaviour "$($config.releaseBehaviour)"
                $status = $found.Status
                $source = $found.Source
                $templateNote = $found.Note

                if($status -in 'Outdated','Missing' -and $template.Kind -eq 'Workflow'){ $workflowText[$template.ProjectPath] = $source }

                #A workflow the project changed is kept as it is by every update, so it may be from before a setting was
                #added, which then does nothing in it, with no error
                $unread = @(if($status -eq 'Customised' -and $template.Kind -eq 'Workflow'){ Get-MFTemplateUnreadSetting -Path $fullPath -Source $source -Setting $setSettings })
                if($unread -and !$templateNote)
                {
                    $templateNote = "Doesn't read $($unread -join ', '), which this project sets and ModuleForge's template reads, so $(if($unread.Count -eq 1){ 'it does' }else{ 'they do' }) nothing here. Update-MFProjectTemplate -WriteNew writes the template beside it, to bring the change across"
                }

                & $newRow @{
                    Path       = $template.ProjectPath
                    Status     = $status
                    Version    = $found.Version
                    Platform   = $template.Platform
                    Kind       = $template.Kind
                    Name       = $template.Name
                    FullPath   = $fullPath
                    Source     = $source
                    Note       = $templateNote
                }

                #Written beside a changed file to compare it with, and easy to forget once it has been
                $written = "$fullPath.new"
                if(Test-Path -LiteralPath $written -PathType Leaf)
                {
                    & $newRow @{
                        Path       = "$($template.ProjectPath).new"
                        Status     = 'Merge'
                        Platform   = $template.Platform
                        Kind       = $template.Kind
                        Name       = $template.Name
                        FullPath   = $written
                        Note       = "Bring across what you need to $($template.ProjectPath), then delete it"
                    }
                }

                #An earlier ModuleForge put optional workflows, and the detailed pull request template, in the project as
                #.example files, to rename when wanted. Workflows are now turned on by name, so one left behind is either
                #unused, as the workflow is on, or waiting to be turned on
                $leftover = "$fullPath.example"
                if(Test-Path -LiteralPath $leftover -PathType Leaf)
                {
                    #The pull request template's .example was the detailed one
                    $turnOn = if($template.Kind -eq 'PullRequestTemplate'){ 'DetailedPullRequestTemplate' }else{ $template.Name }
                    $note = if($status -ne 'NotEnabled' -and $status -ne 'Missing')
                    {
                        "Unused, as $($template.ProjectPath) is there. Delete it"
                    }else{
                        "Add-MFProjectWorkflow -Name $turnOn turns it on, keeping any changes made to it. Or delete it"
                    }
                    & $newRow @{
                        Path       = "$($template.ProjectPath).example"
                        Status     = 'Leftover'
                        Platform   = $template.Platform
                        Kind       = $template.Kind
                        Name       = $turnOn
                        FullPath   = $leftover
                        Note       = $note
                    }
                }
            }

            $moved

            #New-MFProject's .gitignore has it, but a project made another way, or before that, shows every build as new files.
            #The project's own file, so it's said rather than changed. A folder that isn't a repository ignores nothing
            $ignored = try{ Get-MFIgnoredOutput -ModulePath $root -ErrorAction Stop }catch{ write-verbose "Can't say what git ignores: $($_.Exception.Message)" }
            if($ignored -and !$ignored.Build){ Write-Warning "git doesn't ignore build/, which every local build writes, so its files show as new. Add a line to .gitignore: /build/" }

            #CONVENTIONS.md is the project's own, apart from the block of facts between ModuleForge's markers, which is
            #checked against what the project's settings give now
            $conventions = Join-Path -Path $root -ChildPath 'CONVENTIONS.md'
            if(Test-Path -LiteralPath $conventions -PathType Leaf)
            {
                $text = [IO.File]::ReadAllText($conventions)
                $found = [regex]::Match($text, '(?s)<!-- moduleforge:start.*?<!-- moduleforge:end -->')
                if($found.Success)
                {
                    $block = ConvertTo-MFConventionsBlock -Facts (Get-MFProjectFacts -ModulePath $root -Catalog $catalog -ConfigFile $ConfigFile)
                    $isCurrent = ($found.Value -replace "`r`n", "`n").Trim() -ceq $block.Trim()
                    & $newRow @{
                        Path       = 'CONVENTIONS.md'
                        Status     = $(if($isCurrent){ 'Current' }else{ 'Outdated' })
                        Kind       = 'Conventions'
                        FullPath   = $conventions
                        Block      = $block
                    }
                }else{
                    write-verbose 'CONVENTIONS.md has no ModuleForge block, so it''s all the project''s own'
                }
            }
            if(Test-Path -LiteralPath "$conventions.new" -PathType Leaf)
            {
                & $newRow @{
                    Path       = 'CONVENTIONS.md.new'
                    Status     = 'Merge'
                    Kind       = 'Conventions'
                    FullPath   = "$conventions.new"
                    Note       = 'Bring across what you need to CONVENTIONS.md, then delete it'
                }
            }
        })
        foreach($item in $items){ if($AsJson){ $collected.Add($item) }else{ $item } }
    }
    end{
        #One JSON array for every project checked, rather than one per project
        if($AsJson){ ConvertTo-MFJson -InputObject $collected.ToArray() }
    }
}
