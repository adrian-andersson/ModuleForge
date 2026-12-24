function Get-MFWorkflowFile
{
    <#
        .SYNOPSIS
            Lists a project's workflow and pipeline files, on GitHub and Azure DevOps

        .DESCRIPTION
            Every .yml and .yaml file in .github/workflows and .azuredevops/pipelines, the project's own included.

        .EXAMPLE
            Get-MFWorkflowFile -ModulePath .

            #### DESCRIPTION
            The workflows of the project in the current folder.

            #### OUTPUT
            Path                             FullName
            ----                             --------
            .github/workflows/pesterTest.yml C:\git\MyModule\.github\workflows\pesterTest.yml

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #Root path of the module
        [Parameter(Mandatory)]
        [string]$ModulePath
    )
    process{
        foreach($folder in '.github/workflows','.azuredevops/pipelines')
        {
            write-verbose "Listing the workflows in $folder"
            foreach($file in (Get-ChildItem -LiteralPath (Join-Path -Path $ModulePath -ChildPath $folder) -File -Force -ErrorAction Ignore).Where({ $_.Extension -in '.yml','.yaml' }))
            {
                [PSCustomObject]@{ Path = "$folder/$($file.Name)"; FullName = $file.FullName }
            }
        }
    }
}
