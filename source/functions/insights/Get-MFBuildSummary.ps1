function Get-MFBuildSummary
{

    <#
        .SYNOPSIS
            Summarise a build: its version, exports, size and file hashes, with a markdown version for CI.

        .DESCRIPTION
            Reads the compiled module in the build folder and reports what was built. The SHA256 hashes let anyone
            check that a published module matches this build, which matters most on platforms such as Azure DevOps,
            where a build has no release page to publish them on.

            With -NugetPackagePath, each file's size and hash are of the copy inside the package, as that copy is
            what gets released and installed. The manifest there can differ from the one in the build folder, as
            Add-MFDependencyRecord writes what the module was built with into the package's manifest.

            The Markdown property suits a GitHub job summary ($env:GITHUB_STEP_SUMMARY) or an Azure DevOps build
            summary (##vso[task.uploadsummary]).

        ------------
        .EXAMPLE
            Get-MFBuildSummary

            #### DESCRIPTION
            Summarise the module in the build folder.

        .EXAMPLE
            (Get-MFBuildSummary -NugetPackagePath $nuRef).Markdown | Out-File -FilePath $env:GITHUB_STEP_SUMMARY -Append

            #### DESCRIPTION
            Add the summary to a GitHub Actions job summary, with the package's size and hash, and each file as it is inside the package.

        .OUTPUTS
            [PSCustomObject] - ModuleName, Version, PowerShellVersion, FunctionCount, AliasCount, BuildSizeKB, Files and Markdown

        .NOTES
            Author: Adrian Andersson

    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #Root path of the module. Uses the current working directory by default
        [Parameter(ValueFromPipelineByPropertyName)]
        [alias('Path')]
        [string]$ModulePath = $(get-location).path,
        #Name of the ModuleForge config file. Defaults to 'moduleForgeConfig.xml'
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml',
        #Path to the nupkg made from this build, to include its size and hash, and to read each file's from inside it
        [Parameter()]
        [string]$NugetPackagePath
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }

    process{
        $configPath = join-path -path $ModulePath -ChildPath $ConfigFile
        if(!(test-path $configPath))
        {
            throw "Unable to find config file at: $configPath"
        }
        $moduleName = (Read-MFProjectConfig -Path $configPath -ErrorAction Stop).moduleName

        $moduleFolder = Join-Path -Path $ModulePath -ChildPath 'build' -AdditionalChildPath $moduleName
        $manifestPath = join-path -path $moduleFolder -ChildPath "$moduleName.psd1"
        if(!(test-path $manifestPath))
        {
            throw "Unable to find a built manifest at: $manifestPath. Run Build-MFProject first"
        }
        $manifest = Import-PowerShellDataFile -Path $manifestPath

        $version = if($manifest.PrivateData.PSData.Prerelease){"$($manifest.ModuleVersion)-$($manifest.PrivateData.PSData.Prerelease)"}else{"$($manifest.ModuleVersion)"}
        $builtFiles = @(Get-ChildItem -Path $moduleFolder -File -Recurse)

        #The manifest and module files, plus any external scripts the build wrote beside them
        $hashFiles = [System.Collections.Generic.List[System.IO.FileInfo]]@($builtFiles | Where-Object { $_.DirectoryName -eq $moduleFolder -and $_.Extension -in '.psd1','.psm1','.ps1' } | Sort-Object -Property @{Expression={@('.psd1','.psm1','.ps1').IndexOf($_.Extension)}},'Name')
        #With a package, the files at its root as they are inside it, as that copy is what gets released and installed.
        #The manifest there can differ from the build folder's: Add-MFDependencyRecord writes the record into the package's
        $inPackage = [System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
        if($NugetPackagePath)
        {
            $package = Get-Item -Path $NugetPackagePath -ErrorAction Stop
            try{
                $zip = [System.IO.Compression.ZipFile]::OpenRead($package.FullName)
            }catch{
                throw "Unable to read $($package.FullName) as a package: $($_.Exception.Message)"
            }
            try{
                foreach($entry in $zip.Entries | Where-Object { $_.FullName -notmatch '[\\/]' })
                {
                    $stream = $entry.Open()
                    try{
                        $inPackage[$entry.FullName] = [PSCustomObject]@{
                            Length = $entry.Length
                            SHA256 = [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($stream)).ToLower()
                        }
                    }finally{
                        $stream.Dispose()
                    }
                }
            }finally{
                $zip.Dispose()
            }
        }
        $files = @(
            foreach($file in $hashFiles)
            {
                $released = $null
                if($NugetPackagePath -and !$inPackage.TryGetValue($file.Name, [ref]$released))
                {
                    Write-Warning "$($file.Name) is in the build folder and not at the root of $($package.Name), so its size and hash are the build folder's"
                }
                if($released)
                {
                    [PSCustomObject]@{ Name = $file.Name; SizeKB = [math]::Round($released.Length / 1kb, 1); SHA256 = $released.SHA256 }
                    continue
                }
                [PSCustomObject]@{
                    Name = $file.Name
                    SizeKB = [math]::Round($file.Length / 1kb, 1)
                    SHA256 = (Get-FileHash -Path $file.FullName -Algorithm SHA256).Hash.ToLower()
                }
            }
            if($NugetPackagePath)
            {
                #The package itself, as a file
                [PSCustomObject]@{
                    Name = $package.Name
                    SizeKB = [math]::Round($package.Length / 1kb, 1)
                    SHA256 = (Get-FileHash -Path $package.FullName -Algorithm SHA256).Hash.ToLower()
                }
            }
        )

        $buildSizeKB = [math]::Round((($builtFiles | Measure-Object -Property Length -Sum).Sum) / 1kb, 1)
        $functionCount = @($manifest.FunctionsToExport | Where-Object { $_ -and $_ -ne '*' }).Count
        $aliasCount = @($manifest.AliasesToExport | Where-Object { $_ -and $_ -ne '*' }).Count

        $markdown = @(
            '### 📦 Build Summary'
            ''
            '|||'
            '|-|-|'
            "|Module|$moduleName|"
            "|Version|$version|"
            "|Minimum PowerShell|$($manifest.PowerShellVersion)|"
            "|Exported functions|$functionCount|"
            "|Exported aliases|$aliasCount|"
            "|Build size|$buildSizeKB KB across $($builtFiles.Count) files|"
            ''
            '#### 🔐 SHA256'
            ''
            '|File|Size|SHA256|'
            '|-|-|-|'
            $files.ForEach{ "|$($_.Name)|$($_.SizeKB) KB|``$($_.SHA256)``|" }
            ''
            if($NugetPackagePath){ '_Each file as it is inside the package, which is what gets released and installed._'; '' }
        ) -join "`n"

        [PSCustomObject]@{
            ModuleName = $moduleName
            Version = $version
            PowerShellVersion = $manifest.PowerShellVersion
            FunctionCount = $functionCount
            AliasCount = $aliasCount
            BuildSizeKB = $buildSizeKB
            Files = @($files)
            Markdown = $markdown
        }
    }

}
