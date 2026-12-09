function Update-MFProjectTemplate
{
    <#
        .SYNOPSIS
            Brings the workflows, scripts and Project Rules ModuleForge gave a project up to date, keeping your changes

        .DESCRIPTION
            Updates each file Get-MFProjectTemplate reports, by its Status:
              Outdated     replaced with this ModuleForge's template, as it's unchanged from an earlier one
              Missing      added
              Customised   left as it is, with this ModuleForge's template written beside it as a .new file, such as
                           buildandrelease.yml.new, to compare and bring across what you need. Then delete the .new file
              Leftover     a .example file from an earlier ModuleForge, left alone with a warning saying whether to
                           delete it, or turn its workflow on with Add-MFProjectWorkflow
              Current and NotEnabled files are left alone. Add-MFProjectWorkflow turns on an optional workflow.

            In CONVENTIONS.md, only the block of project facts between ModuleForge's markers is updated, so it matches the
            project's settings again. The rest of the file is yours, and isn't touched.

            BuildDependencies.psd1 is never changed, the ModuleForge pin's lower bound included, so CI keeps building with
            the version the pin allows. Move the pin yourself, in a pull request of its own, to build with a newer one.

            So an update needs a review only where you've changed a file. A project that kept the detailed pull request
            template gets the detailed one's update.

            -WhatIf shows what it would do. Returns what it changed.

        .EXAMPLE
            Update-MFProjectTemplate -WhatIf

            #### DESCRIPTION
            What an update would change, without changing anything.

            #### OUTPUT
            What if: Performing the operation "Update to ModuleForge's template" on target ".github/workflows/pesterTest.yml".
            What if: Performing the operation "Write ModuleForge's template beside it, as a .new file" on target ".github/workflows/buildandrelease.yml".

        .EXAMPLE
            Update-MFProjectTemplate

            #### DESCRIPTION
            Updates the project in the current folder.

            #### OUTPUT
            WARNING: .github/workflows/buildandrelease.yml has your changes, so ModuleForge's template is beside it as buildandrelease.yml.new.

            Path                                    Action
            ----                                    ------
            .github/workflows/buildandrelease.yml   WroteNew
            .github/workflows/pesterTest.yml        Updated
            scripts/Get-MFTestDependency.ps1        Added

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([PSCustomObject])]
    PARAM(
        #Root path of the module. Uses the current working directory by default
        [Parameter(ValueFromPipelineByPropertyName)]
        [alias('Path')]
        [string]$ModulePath = $(Get-Location).Path,
        #Module Config reference
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        foreach($template in Get-MFProjectTemplate -ModulePath $ModulePath -ConfigFile $ConfigFile)
        {
            $action = $null
            switch($template.Status)
            {
                'Outdated' {
                    if($template.Kind -eq 'Conventions')
                    {
                        #Only the block between the markers, keeping the rest of the file, and its line endings
                        if($PSCmdlet.ShouldProcess($template.Path, 'Update the project facts between the ModuleForge markers'))
                        {
                            $text = [IO.File]::ReadAllText($template.FullPath)
                            $newline = if($text.Contains("`r`n")){ "`r`n" }else{ "`n" }
                            $block = $template.Block -replace "`n", $newline
                            $text = [regex]::Replace($text, '(?s)<!-- moduleforge:start.*?<!-- moduleforge:end -->', { $block }, 'None')
                            #Keep a UTF-8 byte order mark if the file had one, as ReadAllText drops it
                            $head = [byte[]]::new(3)
                            $stream = [IO.File]::OpenRead($template.FullPath)
                            try{ $null = $stream.Read($head, 0, 3) }finally{ $stream.Dispose() }
                            $hasBom = $head[0] -eq 0xEF -and $head[1] -eq 0xBB -and $head[2] -eq 0xBF
                            [IO.File]::WriteAllText($template.FullPath, $text, [Text.UTF8Encoding]::new($hasBom))
                            $action = 'Updated'
                        }
                    }elseif($PSCmdlet.ShouldProcess($template.Path, "Update to ModuleForge's template")){
                        Copy-Item -LiteralPath $template.Source -Destination $template.FullPath -Force
                        $action = 'Updated'
                    }
                }
                'Missing' {
                    if($PSCmdlet.ShouldProcess($template.Path, "Add ModuleForge's template"))
                    {
                        $folder = Split-Path -Path $template.FullPath -Parent
                        if(!(Test-Path -LiteralPath $folder)){ $null = New-Item -ItemType Directory -Path $folder }
                        Copy-Item -LiteralPath $template.Source -Destination $template.FullPath
                        $action = 'Added'
                    }
                }
                'Customised' {
                    if($PSCmdlet.ShouldProcess($template.Path, "Write ModuleForge's template beside it, as a .new file"))
                    {
                        Copy-Item -LiteralPath $template.Source -Destination "$($template.FullPath).new" -Force
                        Write-Warning "$($template.Path) has your changes, so ModuleForge's template is beside it as $(Split-Path -Path $template.Path -Leaf).new. Bring across what you need, then delete the .new file"
                        $action = 'WroteNew'
                    }
                }
                'Leftover' {
                    #Deleting a file is the project's choice, as it may hold changes, so only say what to do
                    Write-Warning "$($template.Path) is left from an earlier ModuleForge. $($template.Note)"
                }
                default {
                    write-verbose "$($template.Path) is $($template.Status), so it's left as it is"
                }
            }
            if($action)
            {
                [PSCustomObject]@{
                    Path   = $template.Path
                    Action = $action
                    Was    = $(if($template.Version){ "$($template.Status) ($($template.Version))" }else{ $template.Status })
                }
            }
        }
    }
}
