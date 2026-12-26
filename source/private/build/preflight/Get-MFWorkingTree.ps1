function Get-MFWorkingTree
{
    <#
        .SYNOPSIS
            The git tree of the repository as it stands now, with the work not yet committed, or nothing without one

        .DESCRIPTION
            Two states of a project with the same files have the same tree, committed or not, so comparing trees says whether
            anything has changed between two runs of Invoke-MFPreFlight, and git can list what has. New files count, and
            ignored ones, such as build output, don't.

            It stages everything in a copy of the index, so the project's own staging is left as it is. git keeps the files'
            contents in the repository's .git folder, and its housekeeping clears them away when nothing uses them.

        .EXAMPLE
            Get-MFWorkingTree -ModulePath C:\Projects\MyModule

            #### DESCRIPTION
            The tree of the project now.

            #### OUTPUT
            Tree    : 4b825dc642cb6eb9a060e54bf8d69288fbee4904
            Project : 4b825dc642cb6eb9a060e54bf8d69288fbee4904

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's root folder, or a snapshot's
        [Parameter(Mandatory)]
        [string]$ModulePath
    )
    process{
        $index = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfIndex-$([guid]::NewGuid().Guid)"
        $before = $env:GIT_INDEX_FILE
        Push-Location -LiteralPath $ModulePath
        try{
            #Both in one call, as starting git takes longer than its answer. The first is an empty line at the repository's root
            $prefix, $own = @(git rev-parse --show-prefix --git-path index 2>$null) | ForEach-Object { "$_".Trim() }
            if($LASTEXITCODE){ write-verbose "$ModulePath isn't in a git repository"; return }
            $prefix = "$prefix".TrimEnd('/')
            #From the project's own index, so git only reads the files that have changed. A repository with nothing staged yet has none
            if($own -and (Test-Path -LiteralPath $own)){ Copy-Item -LiteralPath $own -Destination $index -ErrorAction Stop }
            $env:GIT_INDEX_FILE = $index
            $null = git add -A 2>&1
            if($LASTEXITCODE){ write-verbose "git couldn't read every file in $ModulePath"; return }
            $tree = "$(git write-tree 2>$null)".Trim()
            if($LASTEXITCODE -or !$tree){ write-verbose "git couldn't write the tree of $ModulePath"; return }
            [PSCustomObject][ordered]@{
                Tree = $tree
                #The project's own part, as a repository can hold several, and a change to another isn't one to this
                Project = $(if($prefix){ "$(git rev-parse --verify --quiet "${tree}:$prefix" 2>$null)".Trim() }else{ $tree })
            }
        }catch{
            write-verbose "No tree for ${ModulePath}: $($_.Exception.Message)"
        }finally{
            $env:GIT_INDEX_FILE = $before
            Pop-Location
            #Not there when git stopped before writing it
            Remove-Item -LiteralPath $index, "$index.lock" -Force -ErrorAction Ignore
        }
    }
}
