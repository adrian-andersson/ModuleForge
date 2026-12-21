function Compare-MFPackageToBuild
{
    <#
        .SYNOPSIS
            Says how a package differs from the folder its module was built into. Nothing, when it holds what was built

        .DESCRIPTION
            Between the build and the release, nothing should change a file. So every file in the build folder must be
            in the package with the same SHA256, the manifest and the root module included, and the package must hold
            nothing else but the files a .nupkg has of its own: its .nuspec, [Content_Types].xml, _rels/.rels and the
            .psmdcp under package/.

            Each difference comes back as a sentence naming the file, with / between folders. Older packaging wrote
            some characters in a file's name with escapes, such as %20 for a space, so a file is looked for under both
            names.

        .EXAMPLE
            $problems = @(Compare-MFPackageToBuild -Module MyModule -File (Get-MFPackageContent -Path $package).Files -BuildPath ./build/MyModule)

            #### DESCRIPTION
            Empty when the package holds exactly what is in ./build/MyModule

        .OUTPUTS
            [string] - One for each file that was changed, is missing from the package, or was never built

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The module's name, which the package's .nuspec is named for
        [Parameter(Mandatory)]
        [string]$Module,
        #Each file in the package and its SHA256, as Get-MFPackageContent gives them in Files
        [Parameter(Mandatory)]
        [System.Collections.Generic.Dictionary[string,string]]$File,
        #The folder the module was built into, such as build/MyModule
        [Parameter(Mandatory)]
        [string]$BuildPath
    )
    process{
        $buildRoot = (Get-Item -LiteralPath $BuildPath -ErrorAction Stop).FullName.TrimEnd('\', '/')
        write-verbose "Comparing the package's $($File.Count) files with $buildRoot"
        $unescaped = [System.Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        foreach($name in $File.Keys){ $unescaped[[uri]::UnescapeDataString($name)] = $name }
        $matched = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach($built in @(Get-ChildItem -LiteralPath $buildRoot -Recurse -File -Force | Sort-Object -Property FullName))
        {
            $relative = $built.FullName.Substring($buildRoot.Length).TrimStart('\', '/').Replace('\', '/')
            $name = if($File.ContainsKey($relative)){ $relative }elseif($unescaped.ContainsKey($relative)){ $unescaped[$relative] }
            if(!$name)
            {
                "$relative was built, and isn't in the package"
                continue
            }
            $null = $matched.Add($name)
            if($File[$name] -ne (Get-FileHash -LiteralPath $built.FullName -Algorithm SHA256).Hash.ToLower())
            {
                "$relative in the package isn't the file that was built"
            }
        }
        #What a .nupkg holds of its own, beside the module
        $ownFiles = "$Module.nuspec", '[Content_Types].xml', '_rels/.rels'
        foreach($name in @($File.Keys | Sort-Object))
        {
            if(!$matched.Contains($name) -and $name -notin $ownFiles -and $name -notmatch '^package/services/metadata/core-properties/[^/]+\.psmdcp$')
            {
                "$name is in the package, and wasn't built"
            }
        }
    }
}
