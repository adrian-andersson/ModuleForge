function Get-MFOwnScript
{
    <#
        .SYNOPSIS
            Lists the scripts in a project that are its own, not ModuleForge's or the module's

        .DESCRIPTION
            The .ps1 and .psm1 files in the project's root, and under .github, .azuredevops, scripts, buildTest, tests and
            tools, apart from those in Exclude. They can call ModuleForge's scripts by path, as a workflow does, so an update
            that moves a script has to look at them. The module's code, under source/, isn't listed, as it can't use them.

        .EXAMPLE
            Get-MFOwnScript -ModulePath . -Exclude $catalog.ProjectPath

            #### DESCRIPTION
            The project's own scripts, leaving out ModuleForge's.

            #### OUTPUT
            Path                         Text
            ----                         ----
            .github/scripts/Send-It.ps1  param([string]$Name)...

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #Root path of the module
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #Paths to leave out, from the project's root, with forward slashes
        [Parameter()]
        [string[]]$Exclude = @()
    )
    process{
        $root = (Resolve-Path -LiteralPath $ModulePath -ErrorAction Stop).ProviderPath
        $files = @(
            Get-ChildItem -LiteralPath $root -File -Force
            foreach($folder in '.github','.azuredevops','scripts','buildTest','tests','tools')
            {
                Get-ChildItem -LiteralPath (Join-Path -Path $root -ChildPath $folder) -File -Recurse -Force -ErrorAction Ignore
            }
        )
        foreach($file in $files.Where({ $_.Extension -in '.ps1','.psm1' }))
        {
            $path = [IO.Path]::GetRelativePath($root, $file.FullName).Replace('\', '/')
            if($path -in $Exclude){ continue }
            Write-Verbose "One of the project's own scripts: $path"
            [PSCustomObject]@{ Path = $path; Text = [IO.File]::ReadAllText($file.FullName) }
        }
    }
}
