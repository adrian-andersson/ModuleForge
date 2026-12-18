function Get-MFLinkItem
{
    <#
        .SYNOPSIS
            Finds the links in a folder, such as junctions and symbolic links, without following them

        .DESCRIPTION
            Walks the folder given and returns each junction and symbolic link in it, file or folder, with where it points.
            It never goes into a link, so a link to a folder outside, or back up the tree, can't take it anywhere else, and
            it never goes into .git.

            Each result has the link's FileSystemInfo, its path relative to the folder, the full path it points to, and
            whether that is inside the folder. A link whose target can't be read has no Target, and isn't inside.

        .EXAMPLE
            Get-MFLinkItem -Path C:\Projects\ModuleForge

            #### DESCRIPTION
            ModuleForge's scripts junction, which points inside the project.

            #### OUTPUT
            Item         RelativePath Target                                          Inside
            ----         ------------ ------                                          ------
            scripts      scripts      C:\Projects\ModuleForge\source\resource\scripts   True

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The folder to look in
        [Parameter(Mandatory)]
        [string]$Path
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        $root = [IO.Path]::GetFullPath($Path).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
        $comparison = if($IsWindows -or $IsMacOS){ [StringComparison]::OrdinalIgnoreCase }else{ [StringComparison]::Ordinal }
        $folders = [Collections.Generic.Stack[IO.DirectoryInfo]]::new()
        $folders.Push([IO.DirectoryInfo]::new($root))
        while($folders.Count)
        {
            $folder = $folders.Pop()
            foreach($item in $folder.EnumerateFileSystemInfos())
            {
                if($item.Attributes -band [IO.FileAttributes]::ReparsePoint)
                {
                    $target = $null
                    if($item.LinkTarget)
                    {
                        #A relative target is relative to the folder the link is in
                        $target = [IO.Path]::GetFullPath($item.LinkTarget, $folder.FullName).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
                    }
                    Write-Verbose "Link: $($item.FullName) -> $target"
                    [PSCustomObject]@{
                        Item = $item
                        RelativePath = [IO.Path]::GetRelativePath($root, $item.FullName)
                        Target = $target
                        Inside = [bool]($target -and ($target.Equals($root, $comparison) -or $target.StartsWith($root + [IO.Path]::DirectorySeparatorChar, $comparison)))
                    }
                    continue
                }
                if($item -is [IO.DirectoryInfo] -and $item.Name -ne '.git'){ $folders.Push($item) }
            }
        }
    }
}
