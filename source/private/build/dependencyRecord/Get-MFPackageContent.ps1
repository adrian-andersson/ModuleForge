function Get-MFPackageContent
{
    <#
        .SYNOPSIS
            Reads a .nupkg without unpacking it: the module it holds, its manifest, and the SHA256 of every file in it

        .DESCRIPTION
            A .nupkg is a zip. This opens it to read, and changes nothing. The module's name comes from the id in the
            package's .nuspec, and the manifest is the .psd1 of that name at the package's root.

        .EXAMPLE
            $content = Get-MFPackageContent -Path ./repo/MyModule.1.2.0.nupkg

            #### DESCRIPTION
            $content.Files['MyModule.psm1'] is then the SHA256 of the root module in the package

        .OUTPUTS
            [PSCustomObject] - Path, Name, Module, ManifestName, ManifestBytes, and Files: each file's path in the package, with / between folders, and its SHA256 in lower case

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The package
        [Parameter(Mandatory)]
        [string]$Path
    )
    process{
        $package = Get-Item -LiteralPath $Path -ErrorAction Stop
        write-verbose "Reading the package $($package.FullName)"
        $files = [System.Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        $bytes = @{}
        $zip = [System.IO.Compression.ZipFile]::OpenRead($package.FullName)
        try{
            foreach($entry in $zip.Entries)
            {
                #A name ending in a slash is a folder
                if($entry.FullName -match '[\\/]$'){ continue }
                $stream = $entry.Open()
                try{
                    $buffer = [System.IO.MemoryStream]::new()
                    $stream.CopyTo($buffer)
                }finally{
                    $stream.Dispose()
                }
                $name = $entry.FullName.Replace('\', '/')
                $files[$name] = [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($buffer.ToArray())).ToLower()
                #Kept only for the files at the root, where the .nuspec and the manifest are
                if(!$name.Contains('/')){ $bytes[$entry.FullName] = $buffer.ToArray() }
            }
        }finally{
            $zip.Dispose()
        }

        $nuspec = @($bytes.Keys | Where-Object { $_ -like '*.nuspec' })
        if($nuspec.Count -ne 1)
        {
            throw "$($package.FullName) should hold one .nuspec file, and holds $($nuspec.Count)"
        }
        $nuspecXml = [xml]::new()
        $nuspecXml.LoadXml([System.Text.Encoding]::UTF8.GetString($bytes[$nuspec[0]]).TrimStart([char]0xFEFF))
        $moduleName = "$($nuspecXml.package.metadata.id)"
        $manifest = @($bytes.Keys | Where-Object { $_ -eq "$moduleName.psd1" })
        if(!$moduleName -or $manifest.Count -ne 1)
        {
            throw "$($package.FullName) has no manifest named for its package, '$moduleName.psd1'"
        }
        [PSCustomObject]@{
            Path = $package.FullName
            Name = $package.Name
            Module = $moduleName
            ManifestName = $manifest[0]
            ManifestBytes = [byte[]]$bytes[$manifest[0]]
            Files = $files
        }
    }
}
