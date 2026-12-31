function Add-MFAzureDevOpsScaffold
{

    <#
        .SYNOPSIS
            Initialises a `.azuredevops` scaffold in a PowerShell module, including YAML Azure DevOps Pipelines for pester testing and build and release

            
        .DESCRIPTION
            This function will create a '.azuredevops' folder in the moduleforge root (if one does not exist).
            It will create Azure DevOps pipeline files for Pester testing, linting and Build and Release. Optional
            pipelines, such as Build Test, which installs the published module and checks it exports what source/functions
            or source/public declares, are turned on by name with Add-MFProjectWorkflow.
            A project's first scaffold adds one of them, the Release Handover: it runs Build and Release when a pull
            request merges, only if someone with Contribute asked for that on the pull request. It does nothing until it
            has a pipeline, a build validation and two permissions, which its header lists. To go without it, create no
            pipeline for it, or delete .azuredevops/pipelines/releaseHandover.yml. A project that already has
            Build and Release is left as it is, so running this again doesn't add it.
            It will create 1 Pull Request template.
            It will also add any missing project scripts, as some pipeline templates call them, and the buildTest folder.

            The buildAndRelease pipeline will use Git Tags to mark versions. If you stick with this template you should refrain from
            using tags for other purposes.
            
            The purpose of these workflows and templates is to get you started, creating a quick and easy workflow scaffold. 
            Please feel free to change the workflows and template to your own needs and preferences.
            
        .EXAMPLE
            Add-MFAzureDevOpsScaffold

            #### DESCRIPTION
            Copies the `.azuredevops` folder from the module's `resource` directory to the current module, skipping existing files.

            #### OUTPUT
            Should have a .azuredevops folder, with pipelines and a PR template

        .EXAMPLE
            Add-MFAzureDevOpsScaffold -Force

            #### DESCRIPTION
            Copies the `.azuredevops` scaffold, overwriting existing files and any changes you made to them. To update a project's pipelines and keep your changes, use Update-MFProjectTemplate instead

            #### OUTPUT
            Should have a .azuredevops folder, with pipelines and a PR template
            
        .NOTES
            Author: Adrian Andersson
            
    #>

    [CmdletBinding()]
    PARAM(
        #Root path of the module. Uses the current working directory by default
        [Parameter()]
        [alias('Path')]
        [string]$ModulePath = $(get-location).path,
        #Module Config reference
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml',
        #Azure DevOps folder
        [Parameter(DontShow)]
        [string]$AzdFolder = '.azuredevops',
        #Should we overwrite if files exist?
        [switch]$Force
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        if($mockPsScriptRoot)
        {
            #Assume we are in pester test, and use the $mockPsScriptRoot param
            write-warning 'Assuming PSScriptRoot from $mockPsScriptRoot. This should only be done for testing'
            $resourceFolder = Join-Path $mockPsScriptRoot 'resource'
            
        }else{
            $resourceFolder = Join-Path $PSScriptRoot 'resource'
        }
        write-verbose "ResourceFolder:  $resourceFolder"
        
        if(!(test-path  $resourceFolder))
        {
            throw 'Err: Unable to find resource folder in ModuleForge module'
        }

        $resourceFolderAzd = join-path $resourceFolder 'azureDevOps'
        if(!(test-path  $resourceFolderAzd))
        {
            throw 'Err: Found resource folder, but not azureDevOps folder in ModuleForge module'
        }

        $mfConfigFile = join-path $ModulePath $ConfigFile
        if(!(test-path $mfConfigFile))
        {
            throw 'Err: No Moduleforge Config File found. Please check your module path'
        }

        $moduleAzdFolder = join-path $ModulePath $AzdFolder

    }
    
    process{
        if(!(test-path $moduleAzdFolder)){
            write-verbose "$moduleAzdFolder does not exist, creating"
            new-item -ItemType Directory -Path $moduleAzdFolder|out-null
        }else{
            write-verbose "$moduleAzdFolder already exists"
        }

        #A project's first scaffold, as it has no Build and Release yet. Matched in any case, as Linux file names aren't
        $firstScaffold = !@(get-childitem -LiteralPath (join-path $moduleAzdFolder 'pipelines') -File -ErrorAction Ignore).Where({ $_.Name -ieq 'buildAndRelease.yml' })
        $handoverOn = $firstScaffold -and !(test-path (join-path $moduleAzdFolder 'pipelines' -AdditionalChildPath 'releaseHandover.yml'))

        $childItemSource = get-childitem $resourceFolderAzd -Recurse
        #releaseModule.yml has a version for each releaseBehaviour. The plain one is NoSign's
        $behaviour = "$((Read-MFProjectConfig -Path $mfConfigFile).releaseBehaviour)"
        $releaseModule = $childItemSource.Where({ $behaviour -and $_.Name -ieq "releaseModule.$behaviour.yml.example" }, 'First')[0]
        $childItemSource.foreach{
            #Optional pipelines, ending .example in ModuleForge, are turned on by name with Add-MFProjectWorkflow. A first
            #scaffold adds the Release Handover, which does nothing until it has a pipeline and someone asks for a release
            $turnOn = $firstScaffold -and $_.Name -eq 'releaseHandover.yml.example'
            if($_.Name -like '*.example' -and !$turnOn){ write-verbose "Not adding the optional $($_.Name)"; return }
            $sourcePath = if($releaseModule -and $_.Name -eq 'releaseModule.yml'){ $releaseModule.FullName }else{ $_.FullName }
            write-verbose "Checking file: $($_.name)`n Need to replace $resourceFolderAzd with $moduleAzdFolder"
            #Need to not use .replace method as it is case sensitive.
            $destinationPath = $_.FullName -replace [regex]::Escape($resourceFolderAzd), $moduleAzdFolder
            if($turnOn){ $destinationPath = $destinationPath -replace '\.example$', '' }
            if($destinationPath -eq $_.FullName)
            {
                throw "Destination path matches original file path. Replace has not worked `n$($destinationPath) -> $($_.FullName)"
            }else{
                write-verbose "DestinationPath: $destinationPath"
            }
            
            if(test-path $destinationPath){
                if($force)
                {
                    if ($_.PSIsContainer) {
                        Write-Verbose "Skipping directory: $($_.FullName)"
                    }else{
                        write-warning "Overwrite $destinationPath"
                        copy-item -Path $sourcePath -Destination $destinationPath -Force
                    }
                }elseif($_.PSIsContainer -or (Get-MFTemplateHash -Path $destinationPath) -eq (Get-MFTemplateHash -Path $sourcePath)){
                    #A folder, or a file that's already ModuleForge's template, isn't worth a warning
                    write-verbose "$destinationPath is already there"
                }else{
                    write-warning "Skipping $destinationPath as it exists"
                }
            }else{
                write-verbose "Copying $($sourcePath) to $destinationPath"
                copy-item -Path $sourcePath -Destination $destinationPath
                if($sourcePath -ne $_.FullName){ write-warning "This project signs its releases, which needs the signing certificate as secrets before Build and Release can run. The top of $destinationPath says how to add them" }
            }
        }
        #Pipeline templates call the project scripts, and existing projects may not have them. Skips existing files
        Add-MFProjectScripts -ModulePath $ModulePath -WarningAction SilentlyContinue
        #The Build Test pipeline runs the tests in buildTest/
        $resourceBuildTest = join-path $resourceFolder 'buildTest'
        $moduleBuildTest = join-path $ModulePath 'buildTest'
        if(test-path $resourceBuildTest)
        {
            if(!(test-path $moduleBuildTest)){ $null = new-item -ItemType Directory -Path $moduleBuildTest }
            get-childitem $resourceBuildTest -File | ForEach-Object {
                #Stored as .template so ModuleForge's own test runs never pick it up
                $destinationPath = join-path $moduleBuildTest ($_.Name -replace '\.template$','')
                if((test-path $destinationPath) -and !$Force)
                {
                    #Both platforms' scaffolds add buildTest/, so only warn when it's been changed
                    if((Get-MFTemplateHash -Path $destinationPath) -ne (Get-MFTemplateHash -Path $_.FullName)){ write-warning "Skipping $destinationPath as it exists" }
                }else{
                    write-verbose "Copying $($_.Name) to $destinationPath"
                    copy-item -Path $_.FullName -Destination $destinationPath -Force
                }
            }
        }
        #CONVENTIONS.md lists the platforms and their workflows, so bring it up to date
        $null = Update-MFConventionsBlock -ModulePath $ModulePath -ConfigFile $ConfigFile
        $warning = "We've added the pipeline YAML files to your repo, however Azure DevOps will not automatically create the pipelines.`n`nYou will need to create the pipelines manually and point them to the provided YAML files, except releaseModule.yml and finaliseRelease.yml, which Build and Release includes by itself.`n`nSee https://learn.microsoft.com/en-us/azure/devops/pipelines/create-first-pipeline or `nhttps://adrian-andersson.github.io/ModuleForge/ for guidance, examples and tutorials.`n`nTurn on optional pipelines, such as Build Test, with Add-MFProjectWorkflow. Get-MFProjectTemplate shows whether these files are up to date, and Update-MFProjectTemplate updates them"
        if($handoverOn)
        {
            $warning = "$warning`n`nThe Release Handover pipeline, releaseHandover.yml, is there too. It runs Build and Release when a pull request merges, only if someone with Contribute asked for that on the pull request. It does nothing until it has a pipeline. Its header lists what else it needs: a build validation set to Optional on the default branch, and Queue builds and Edit queue build configuration set to Allow for the build service on Build and Release. To go without it, create no pipeline for it, or delete the file"
        }
        Write-Warning $warning

    }
}