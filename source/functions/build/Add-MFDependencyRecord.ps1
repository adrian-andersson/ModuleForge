function Add-MFDependencyRecord
{

    <#
        .SYNOPSIS
            Writes what a module was built against into the manifest inside its package: its dependencies, the build tools and the environment

        .DESCRIPTION
            Install-MFProjectDependency, or scripts/Install-MFBuildDependencies.ps1 -SavePath, saves the modules
            BuildDependencies.psd1 lists and writes a build setup file, mfBuildSetup.json, saying what it saved. This
            writes that into PrivateData.ModuleForge, in the manifest inside a .nupkg, beside the ModuleForge version
            and hashes Build-MFProject put there:

              Dependencies           what the module needs when it runs, and everything those need
              BuildToolDependencies  what built and tested it, such as Pester, and anything else that was saved
              Environment            the PowerShell version and edition, the OS and the runner image

            Each list is flat, with one entry for each module at each version: Name, Version, Repository, RepositoryUri
            for PSGallery and the Microsoft Artifact Registry only, Psd1SHA256, Psm1SHA256, ContentSHA256 over every
            file in the module, DependsOn, as 'Name@Version', Direct for a module the project names itself, and
            Installed. A list with nothing in it is written as @().

            It's a record of what the module was built and tested against, not a lock: installing the module still
            resolves RequiredModules as PowerShell does.

            Only the manifest changes, and only by gaining those three keys. Before anything is written, the manifest
            is read as data with the record in it, and must hold exactly what it held before, plus the record. With
            -BuildPath, the package is first checked against the build: every file the build made must be in the
            package unchanged, the manifest included, and the package must hold nothing else but the files a .nupkg
            has of its own. A difference stops it, naming the files, and nothing is written.

            The manifest's hash changes with the record, so take the hashes of a release from this command's output,
            or from the package afterwards, not from the build folder.

            A module built with Build-MFProject -NoBuildProvenance has no ModuleForge section, so no record is
            written, with a warning.

        ------------
        .EXAMPLE
            Add-MFDependencyRecord -NugetPackagePath ./repo/MyModule.1.2.0.nupkg -SetupFile $dependencies.SetupFile -BuildPath ./build/MyModule

            #### DESCRIPTION
            Checks the package holds what is in ./build/MyModule, then writes the record from the build setup file Install-MFProjectDependency made into the package's manifest

            #### OUTPUT
            Package               : C:\repo\MyModule.1.2.0.nupkg
            Module                : MyModule
            Recorded              : True
            ComparedWithBuild     : True
            Dependencies          : 3
            BuildToolDependencies : 4
            Psd1SHA256            : 5f0c...
            Psm1SHA256            : 9a41...
            PackageSHA256         : c2d7...

        .OUTPUTS
            [PSCustomObject] - The package, whether the record was written and the package compared with the build, how many entries each list has, and the SHA256 of the manifest, the root module and the package as they now are

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The package to write the record into, such as the one Publish-PSResource made in a local repository
        [Parameter(Mandatory)]
        [string]$NugetPackagePath,
        #The build setup file, mfBuildSetup.json, that Install-MFProjectDependency or scripts/Install-MFBuildDependencies.ps1 -SavePath wrote
        [Parameter(Mandatory)]
        [string]$SetupFile,
        #The folder the module was built into, such as build/MyModule. When given, the package is checked against it first
        [Parameter()]
        [string]$BuildPath
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        $package = Get-Item -LiteralPath $NugetPackagePath -ErrorAction Stop
        if($package.Extension -ne '.nupkg')
        {
            throw "$NugetPackagePath isn't a .nupkg file"
        }
        $record = ConvertTo-MFDependencyRecord -SetupFile $SetupFile

        #Read first, and change nothing until every check has passed
        $content = Get-MFPackageContent -Path $package.FullName
        if($BuildPath)
        {
            $problems = @(Compare-MFPackageToBuild -Module $content.Module -File $content.Files -BuildPath $BuildPath)
            if($problems)
            {
                throw "$($package.Name) doesn't hold what is in $BuildPath, so no record is written:`n  $($problems -join "`n  ")"
            }
        }

        $hashOf = { param([byte[]]$Bytes) [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($Bytes)).ToLower() }
        $result = [ordered]@{
            Package = $package.FullName
            Module = $content.Module
            Recorded = $false
            ComparedWithBuild = [bool]$BuildPath
            Dependencies = $record.Dependencies.Count
            BuildToolDependencies = $record.BuildToolDependencies.Count
            Psd1SHA256 = & $hashOf $content.ManifestBytes
            Psm1SHA256 = if($content.Files.ContainsKey("$($content.Module).psm1")){ $content.Files["$($content.Module).psm1"] }
            PackageSHA256 = $null
        }

        #The manifest's text, in the encoding it has, so it's written back the same way
        $reader = [System.IO.StreamReader]::new([System.IO.MemoryStream]::new($content.ManifestBytes), [System.Text.UTF8Encoding]::new($false), $true)
        $manifestText = $reader.ReadToEnd()
        $encoding = $reader.CurrentEncoding
        $reader.Dispose()
        $newText = Add-MFManifestSectionKey -ManifestText $manifestText -Section 'ModuleForge' -Data $record -Source $package.Name
        if(!$newText)
        {
            write-warning "The manifest in $($package.Name) has no PrivateData.ModuleForge section, as with Build-MFProject -NoBuildProvenance, so no dependency record is written"
            $result.PackageSHA256 = (Get-FileHash -LiteralPath $package.FullName -Algorithm SHA256).Hash.ToLower()
            return [PSCustomObject]$result
        }

        [byte[]]$newBytes = $encoding.GetPreamble() + $encoding.GetBytes($newText)
        #Only the manifest's entry is rewritten: every other file in the package stays byte for byte what it was.
        #Something else, such as a virus scanner, can hold a file just written for a moment, so try again a few times
        write-verbose "Writing the manifest back into $($package.FullName)"
        $zip = $null
        foreach($wait in 0,1,2,4)
        {
            if($wait){ Start-Sleep -Seconds $wait }
            try{
                $zip = [System.IO.Compression.ZipFile]::Open($package.FullName, [System.IO.Compression.ZipArchiveMode]::Update)
                break
            }catch [System.IO.IOException]{
                if($wait -eq 4){ throw }
                write-verbose "Can't open the package yet, trying again: $($_.Exception.Message)"
            }
        }
        try{
            $stream = $zip.GetEntry($content.ManifestName).Open()
            try{
                $stream.SetLength(0)
                $stream.Write($newBytes, 0, $newBytes.Length)
            }finally{
                $stream.Dispose()
            }
        }finally{
            $zip.Dispose()
        }

        #And the finished package: the manifest in it is the one just checked, and nothing else moved
        $expected = [System.Collections.Generic.Dictionary[string,string]]::new($content.Files, [StringComparer]::Ordinal)
        $expected[$content.ManifestName] = & $hashOf $newBytes
        $finished = (Get-MFPackageContent -Path $package.FullName).Files
        $moved = @(@($expected.Keys) + @($finished.Keys) | Sort-Object -Unique | Where-Object { !$expected.ContainsKey($_) -or !$finished.ContainsKey($_) -or $expected[$_] -ne $finished[$_] })
        if($moved)
        {
            throw "$($moved -join ', ') in $($package.Name) isn't what it should be after writing the dependency record"
        }

        $result.Recorded = $true
        $result.Psd1SHA256 = $expected[$content.ManifestName]
        $result.PackageSHA256 = (Get-FileHash -LiteralPath $package.FullName -Algorithm SHA256).Hash.ToLower()
        [PSCustomObject]$result
    }

}
