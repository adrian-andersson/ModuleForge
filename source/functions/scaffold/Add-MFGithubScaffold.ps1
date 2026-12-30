function Add-MFGithubScaffold
{

    <#
        .SYNOPSIS
            Initialises a `.GitHub` scaffold in a PowerShell module, including GH Actions workflows for pester testing and build and release

            
        .DESCRIPTION
            This function will create a '.github' folder in the moduleforge root (if one does not exist).
            It will create GitHub Actions workflows for Pester testing, linting and Build and Release. Optional workflows,
            such as Build Test, which installs the published module and checks it exports what source/functions or
            source/public declares, are turned on by name with Add-MFProjectWorkflow.
            A project's first scaffold turns one of them on, the Release Handover: it posts a release comment on each
            pull request, and runs Build and Release when the pull request merges, only if someone with write access
            asked for that on the pull request. To go without it, delete .github/workflows/releaseHandover.yml. A project
            that already has Build and Release is left as it is, so running this again doesn't add it.
            It will create 1 Pull Request template.
            It will also add any missing project scripts, as some workflow templates call them, and the buildTest folder.

            The buildAndRelease template will use Git Tags to mark versions. If you stick with this template you should refrain from
            using tags for other purposes.
            
            The purpose of these workflows and templates is to get you started, creating a quick and easy workflow scaffold. 
            Please feel free to change the workflows and template to your own needs and preferences.
            
        .EXAMPLE
            Add-MFGithubScaffold

            #### DESCRIPTION
            Copies the `.GitHub` folder from the module's `resource` directory to the current module, skipping existing files.

            #### OUTPUT
            Should have a .github folder, with workflows and a PR template

        .EXAMPLE
            Add-MFGithubScaffold -Force

            #### DESCRIPTION
            Copies the `.github` scaffold, overwriting existing files and any changes you made to them. To update a project's workflows and keep your changes, use Update-MFProjectTemplate instead

            #### OUTPUT
            Should have a .github folder, with workflows and a PR template
            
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
        #githubFolder
        [Parameter(DontShow)]
        [string]$GithubFolder = '.github',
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

        $resourceFolderGithub = join-path $resourceFolder 'github'
        if(!(test-path  $resourceFolderGithub))
        {
            throw 'Err: Found resource folder, but not Github folder in ModuleForge module'
        }

        $mfConfigFile = join-path $ModulePath $ConfigFile
        if(!(test-path $mfConfigFile))
        {
            throw 'Err: No Moduleforge Config File found. Please check your module path'
        }

        $moduleGitFolder = join-path $ModulePath $GithubFolder

    }
    
    process{
        if(!(test-path $moduleGitFolder)){
            write-verbose "$moduleGitFolder does not exist, creating"
            $null = new-item -ItemType Directory -Path $moduleGitFolder
        }else{
            write-verbose "$moduleGitFolder already exists"
        }

        #A project's first scaffold, as it has no Build and Release yet. Matched in any case, as Linux file names aren't
        $firstScaffold = !@(get-childitem -LiteralPath (join-path $moduleGitFolder 'workflows') -File -ErrorAction Ignore).Where({ $_.Name -ieq 'buildandrelease.yml' })
        $handoverOn = $firstScaffold -and !(test-path (join-path $moduleGitFolder 'workflows' -AdditionalChildPath 'releaseHandover.yml'))

        $childItemSource = get-childitem $resourceFolderGithub -Recurse
        #releaseModule.yml has a version for each releaseBehaviour. The plain one is NoSign's
        $behaviour = "$((Read-MFProjectConfig -Path $mfConfigFile).releaseBehaviour)"
        $releaseModule = $childItemSource.Where({ $behaviour -and $_.Name -ieq "releaseModule.$behaviour.yml.example" }, 'First')[0]
        $childItemSource.foreach{
            #Optional workflows, ending .example in ModuleForge, are turned on by name with Add-MFProjectWorkflow. A first
            #scaffold turns on the Release Handover, which releases nothing until someone asks for it on a pull request
            $turnOn = $firstScaffold -and $_.Name -eq 'releaseHandover.yml.example'
            if($_.Name -like '*.example' -and !$turnOn){ write-verbose "Not adding the optional $($_.Name)"; return }
            $sourcePath = if($releaseModule -and $_.Name -eq 'releaseModule.yml'){ $releaseModule.FullName }else{ $_.FullName }
            write-verbose "Checking file: $($_.name)`n Need to replace $resourceFolderGithub with $moduleGitFolder"
            #Need to not use .replace method as it is case sensitive.
            $destinationPath = $_.FullName -replace [regex]::Escape($resourceFolderGithub), $moduleGitFolder
            if($turnOn){ $destinationPath = $destinationPath -replace '\.example$', '' }
            write-verbose "DestinationPath: $destinationPath"
            if($destinationPath -eq $_.FullName)
            {
                throw "Destination path matches original file path. Replace has not worked `n$($destinationPath) -> $($_.FullName)"
            }else{
                write-verbose "DestinationPath: $destinationPath"
            }
            if(test-path $destinationPath){
                if($Force)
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
        #Workflow templates call the project scripts, and existing projects may not have them. Skips existing files
        Add-MFProjectScripts -ModulePath $ModulePath -WarningAction SilentlyContinue
        #The Build Test workflow runs the tests in buildTest/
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
        $warning = "We've added the GitHub Actions workflows and PR template to your repo. GitHub will pick these up automatically once you push to GitHub.`n`nYou may need to enable workflow permissions (read/write) for the build and release workflow to run.`n`nProtect your main branch, so changes reach it through pull requests that Pester has checked: `nhttps://adrian-andersson.github.io/ModuleForge/tutorials/github/github-tutorial-01-getting-started.html#protect-the-main-branch`n`nSee https://docs.github.com/actions or `nhttps://adrian-andersson.github.io/ModuleForge/ for guidance, examples and tutorials.`n`nTurn on optional workflows, such as Build Test or PSGallery Release, with Add-MFProjectWorkflow. Get-MFProjectTemplate shows whether these files are up to date, and Update-MFProjectTemplate updates them"
        if($handoverOn)
        {
            $warning = "$warning`n`nThe Release Handover is turned on. Each pull request gets a release comment, and Build and Release runs when the pull request merges only if someone with write access asked for it there, with the release label or a rocket reaction on that comment. To go without it, delete .github/workflows/releaseHandover.yml"
        }
        Write-Warning $warning

    }

}