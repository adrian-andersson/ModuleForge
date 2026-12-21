function Compress-MFPackageFolder
{
    <#
        .SYNOPSIS
            Packs a folder into a zip file, such as a .nupkg, with every file in it

        .DESCRIPTION
            Compress-Archive leaves out files it sees as hidden, and on Linux and macOS that is every file whose name
            starts with a dot. So a package repacked with it there loses its own _rels/.rels, and any dotfile the module
            ships. This packs every file on every platform, with / between the folders in each name.

            The zip is written beside the destination, then moved over it, so a failure leaves the destination as it was.

        .EXAMPLE
            Compress-MFPackageFolder -Path $extractionPath -DestinationPath ./LocalRepository/MyModule.1.2.0.nupkg

            #### DESCRIPTION
            Packs everything in the folder into MyModule.1.2.0.nupkg, replacing the one there.

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #The folder to pack. Its contents go at the top of the zip, not the folder itself
        [Parameter(Mandatory)]
        [string]$Path,
        #The zip file to write, replacing one that is there
        [Parameter(Mandatory)]
        [string]$DestinationPath
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }

    process{
        #.NET resolves a relative path from the process's folder, not PowerShell's location, so give it full paths
        $folder = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
        $destination = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($DestinationPath)
        $working = "$destination.$([guid]::NewGuid().Guid.Substring(0,8)).tmp"
        write-verbose "Packing $folder into $destination"
        try{
            [System.IO.Compression.ZipFile]::CreateFromDirectory($folder, $working, [System.IO.Compression.CompressionLevel]::Optimal, $false)
            Move-Item -LiteralPath $working -Destination $destination -Force -ErrorAction Stop
        }finally{
            #Only there when the pack or the move failed
            if(Test-Path -LiteralPath $working){ Remove-Item -LiteralPath $working -Force -ErrorAction SilentlyContinue }
        }
    }
}
