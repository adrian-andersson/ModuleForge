function Update-MFReleaseModule
{
    <#
        .SYNOPSIS
            Gives a project the releaseModule.yml its ReleaseBehaviour setting asks for, with the scripts it runs

        .DESCRIPTION
            releaseModule.yml is what decides how a project releases, so ModuleForge has one for each ReleaseBehaviour. Build
            and Release stops when the one in the project isn't the one the setting asks for. This puts the right one in place
            for each platform the project uses, and adds the scripts it runs that aren't there.

            One the project has changed is kept, with a warning. It also warns when Build and Release is too old, or changed
            too much, to read the setting, and when there's a certificate to set up.

        .EXAMPLE
            Update-MFReleaseModule -ModulePath C:\Projects\MyModule

            #### DESCRIPTION
            Brings the project's releaseModule.yml in line with its settings.

            #### OUTPUT
            Nothing. It writes the files.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(SupportsShouldProcess)]
    PARAM(
        #Root path of the module
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #Module Config reference
        [Parameter()]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
    }
    process{
        $behaviour = "$((Read-MFProjectConfig -Path (Join-Path -Path $ModulePath -ChildPath $ConfigFile)).releaseBehaviour)"
        $templates = @(Get-MFProjectTemplate -ModulePath $ModulePath -ConfigFile $ConfigFile -WarningAction SilentlyContinue)
        $releases = $templates.Where({ $_.Kind -eq 'Workflow' -and $_.Path -like '*/releaseModule.yml' })
        if(!$releases){ write-verbose 'The project has no workflows yet. The scaffold gives it the right releaseModule.yml'; return }

        foreach($release in $releases)
        {
            if($release.Status -eq 'Customised')
            {
                #A changed one for the right behaviour only needs what an update would say about it
                if($release.Note){ Write-Warning "$($release.Path): $($release.Note)" }
                continue
            }
            if($release.Status -in 'Outdated','Missing' -and $PSCmdlet.ShouldProcess($release.Path, "Write ModuleForge's template for $behaviour"))
            {
                Copy-Item -LiteralPath $release.Source -Destination $release.FullPath -Force
                write-verbose "$($release.Path) is now the one for $behaviour"
            }
            if($behaviour -eq 'SimpleSign'){ Write-Warning "$($release.Path) needs the signing certificate as secrets before Build and Release can run. The top of the file says how to add them" }
        }

        #Only the scripts in a folder of their own, as those are the ones a project has just for what calls them
        foreach($script in $templates.Where({ $_.Kind -eq 'Script' -and $_.Status -eq 'Missing' -and $_.Path -like 'scripts/*/*' }))
        {
            if(!$PSCmdlet.ShouldProcess($script.Path, "Add ModuleForge's script, which releaseModule.yml runs")){ continue }
            $null = New-Item -ItemType Directory -Path (Split-Path -Path $script.FullPath -Parent) -Force
            Copy-Item -LiteralPath $script.Source -Destination $script.FullPath
        }

        #The setting is read by Build and Release and finaliseRelease.yml, so older ones release without signing, and say nothing
        foreach($old in $templates.Where({ $_.Path -match '/(buildandrelease|finaliseRelease)\.yml$' -and ($_.Status -in 'Outdated','Missing' -or ($_.Status -eq 'Customised' -and $_.Note)) }))
        {
            Write-Warning "$($old.Path) $(if($old.Status -eq 'Customised'){ 'has your changes, and may not read ReleaseBehaviour. Bring it up to date with Update-MFProjectTemplate -WriteNew' }else{ "is $($old.Status.ToLowerInvariant()). Run Update-MFProjectTemplate too" }), or releases may not be signed"
        }
    }
}
