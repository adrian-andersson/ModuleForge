function Get-MFDependencyStatus
{
    <#
        .SYNOPSIS
            Says whether each module BuildDependencies.psd1 lists is on this machine, at a version its pin allows

        .DESCRIPTION
            Looks for each module in the folders given, PSModulePath by default, by its folder and version folders, so
            no module is imported and no manifest is read unless its version is one to weigh. Each dependency gets a
            Status:
              Installed     a version the pin allows is there. Installed gives the newest such version
              OutsideRange  the module is there, but at no version the pin allows. Installed gives the newest found
              Missing       the module isn't there
              Unknown       the module is there, but its pin isn't a version or range ModuleForge can read

            A folder that isn't there, or that this user isn't allowed to read, is left out.

            A range allows prereleases only when the entry has prerelease = 'true', as PSResourceGet reads it. A pin
            that is one exact prerelease, such as '1.5.0-prev011', allows that version.

        .EXAMPLE
            Get-MFDependencyStatus -Dependency (& ./scripts/Get-MFBuildRepository.ps1).Dependencies

            #### DESCRIPTION
            Where each of the project's dependencies stands on this machine.

            #### OUTPUT
            Name        Version          Repository BuildTool Status       Installed
            ----        -------          ---------- --------- ------       ---------
            ImportExcel [7.8.0, 8.0.0)   PSGallery      False Installed    7.8.10
            Pester      [6.3.0, 7.0.0)   PSGallery       True OutsideRange 5.7.1

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The dependencies, as scripts/Get-MFBuildRepository.ps1 gives them: Name, Version, Prerelease, Repository, Feed and BuildTool
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Dependency,
        #The folders to look for modules in. Every folder on PSModulePath by default
        [Parameter()]
        [string[]]$SearchPath = @($env:PSModulePath -split [IO.Path]::PathSeparator)
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        #A folder this user isn't allowed to read counts as not there. On Linux, Test-Path fails on one rather than
        #saying no, and a hosted runner has one on PSModulePath: root's own module folder
        $isFolder = { PARAM([string]$Path) try{ Test-Path -LiteralPath $Path -PathType Container -ErrorAction Stop }catch{ write-verbose "Can't read $Path, so it's left out: $($_.Exception.Message)"; $false } }
        $folders = @($SearchPath | Where-Object { $_ } | Select-Object -Unique | Where-Object { & $isFolder $_ })
        foreach($entry in $Dependency)
        {
            #Each copy of the module: a version folder holding its manifest, or the module's own folder when it has none
            $manifests = foreach($folder in $folders)
            {
                $moduleFolder = Join-Path -Path $folder -ChildPath $entry.Name
                if(!(& $isFolder $moduleFolder)){ continue }
                Get-ChildItem -LiteralPath $moduleFolder -Filter "$($entry.Name).psd1" -File -Depth 1 -ErrorAction Ignore
            }
            $found = foreach($manifest in $manifests)
            {
                #As data, so nothing in the manifest runs. One that isn't plain data is left out
                $data = try{ Import-PowerShellDataFile -LiteralPath $manifest.FullName -ErrorAction Stop }catch{ write-verbose "Can't read $($manifest.FullName): $($_.Exception.Message)" }
                $parsed = $null
                if(!$data -or ![version]::TryParse("$($data.ModuleVersion)", [ref]$parsed)){ continue }
                #Module versions can have two or four parts, and a semantic version has three
                $text = "$($parsed.Major).$($parsed.Minor).$([Math]::Max($parsed.Build, 0))"
                $label = "$($data.PrivateData.PSData.Prerelease)".TrimStart('-')
                [semver]"$text$(if($label){ "-$label" })"
            }
            $found = @($found | Sort-Object -Descending -Unique)

            $pin = "$($entry.Version)".Trim()
            $exact = $null
            #One exact prerelease is allowed as it is. A range needs prerelease = 'true' to allow any
            $allowsPrerelease = $entry.Prerelease -or ([semver]::TryParse($pin, [ref]$exact) -and $exact.PreReleaseLabel)
            $status = 'Missing'
            $installed = $null
            if($found)
            {
                $installed = $found[0]
                if(!$pin)
                {
                    $status = 'Installed'
                }else{
                    $readable = $null -ne (Test-MFVersionInRange -Version $found[0] -Range $pin)
                    $allowed = @($found | Where-Object { ($allowsPrerelease -or !$_.PreReleaseLabel) -and (Test-MFVersionInRange -Version $_ -Range $pin) })
                    $status = if(!$readable){ 'Unknown' }elseif($allowed){ 'Installed' }else{ 'OutsideRange' }
                    if($allowed){ $installed = $allowed[0] }
                }
            }
            [PSCustomObject][ordered]@{
                Name = $entry.Name
                Version = $entry.Version
                Prerelease = [bool]$entry.Prerelease
                Repository = $entry.Repository
                Feed = $entry.Feed
                BuildTool = [bool]$entry.BuildTool
                Status = $status
                Installed = if($installed){ "$installed" }
            }
        }
    }
}
