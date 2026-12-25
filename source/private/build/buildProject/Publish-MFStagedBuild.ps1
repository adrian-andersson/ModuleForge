function Publish-MFStagedBuild
{
    <#
        .SYNOPSIS
            Moves a finished build out of the staging folder, in place of the last one

        .DESCRIPTION
            With the project's stageBuilds setting on, Build-MFProject builds in build/.staging, so a build that fails leaves
            the last good one where it was. Once a build has worked, this puts it in build/. Build-MFProject removes the staging
            folder, however the build ends.

            The last build is set aside first, and put back if the new one can't be moved in, such as when a file in it is in
            use. So build/ always holds one whole build.

        .EXAMPLE
            Publish-MFStagedBuild -StagingFolder C:\repos\MyModule\build\.staging -ModuleName MyModule

            #### DESCRIPTION
            Replaces C:\repos\MyModule\build\MyModule with the build in the staging folder

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    PARAM(
        #The staging folder, inside the project's build folder
        [Parameter(Mandatory)]
        [string]$StagingFolder,
        #The module's name, which names its folder in both
        [Parameter(Mandatory)]
        [string]$ModuleName
    )
    process{
        #.NET's move, as Move-Item reads a destination with brackets in it as a wildcard
        $staged = Join-Path -Path $StagingFolder -ChildPath $ModuleName
        $final = Join-Path -Path (Split-Path -Path $StagingFolder -Parent) -ChildPath $ModuleName
        $previous = Join-Path -Path $StagingFolder -ChildPath '.previous'
        write-verbose "Replacing $final with the build in $staged"
        if(Test-Path -LiteralPath $previous){ Remove-Item -LiteralPath $previous -Recurse -Force -ErrorAction Stop }
        $hadBuild = Test-Path -LiteralPath $final
        try{
            if($hadBuild){ [IO.Directory]::Move($final, $previous) }
            [IO.Directory]::Move($staged, $final)
        }catch{
            if($hadBuild -and !(Test-Path -LiteralPath $final) -and (Test-Path -LiteralPath $previous)){ [IO.Directory]::Move($previous, $final) }
            throw "The build worked, but couldn't be moved to $final$(if($hadBuild){ ", so the last build is still there. A session may be using it" }). $($_.Exception.InnerException ? $_.Exception.InnerException.Message : $_.Exception.Message)"
        }
    }
}
