function Get-MFProjectPlatform
{
    <#
        .SYNOPSIS
            Gives the CI platforms a project uses: GitHub, AzureDevOps, both or neither

        .DESCRIPTION
            A platform is in use when the project has its workflows folder, .github/workflows or .azuredevops/pipelines, or
            any of ModuleForge's templates for it, or the .example of one. Not just a .github folder, which can be there for
            other things, such as an Azure DevOps project's scripts.

        .EXAMPLE
            Get-MFProjectPlatform -ModulePath . -Catalog (Get-MFTemplateCatalog -ResourceFolder $resourceFolder)

            #### DESCRIPTION
            The platforms of the project in the current folder.

            #### OUTPUT
            GitHub

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #Root path of the module
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #The templates, from Get-MFTemplateCatalog
        [Parameter(Mandatory)]
        [PSCustomObject[]]$Catalog
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        $workflowFolders = @{ GitHub = '.github/workflows'; AzureDevOps = '.azuredevops/pipelines' }
        foreach($platform in 'GitHub','AzureDevOps')
        {
            $inUse = (Test-Path -LiteralPath (Join-Path -Path $ModulePath -ChildPath $workflowFolders[$platform]) -PathType Container) -or
                $Catalog.Where({ $_.Platform -eq $platform }).Where({
                    $path = Join-Path -Path $ModulePath -ChildPath $_.ProjectPath
                    (Test-Path -LiteralPath $path -PathType Leaf) -or (Test-Path -LiteralPath "$path.example" -PathType Leaf)
                }, 'First')
            if($inUse){ $platform }
        }
    }
}
