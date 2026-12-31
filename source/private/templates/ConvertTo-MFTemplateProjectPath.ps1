function ConvertTo-MFTemplateProjectPath
{
    <#
        .SYNOPSIS
            Gives the path in a project that a file in ModuleForge's resource folder is copied to

        .DESCRIPTION
            ModuleForge copies workflows, pull request templates, scripts, Build Test and Project Rules from its resource
            folder into a project. This maps a path in the resource folder, relative to it with / between folders, to the
            path it has in a project, also with /:
              github/...          .github/...
              azureDevOps/...     .azuredevops/...
              scripts/...         scripts/...
              buildTest/...       buildTest/...
              projectRules/...    PSScriptAnalyzer/...
            A .example ending, for an optional file, and a .template ending, which keeps ModuleForge's own test runs from
            reading a file, are dropped. Anything else isn't copied into projects, so gives nothing.

            releaseModule.yml has a version for each ReleaseBehaviour. releaseModule.simpleSign.yml.example is the one for
            SimpleSign: it goes to the same path, and Variant says which it is.

            Keyed by the path in the project, a template keeps its history across renames in ModuleForge, such as
            buildTest.yml becoming buildTest.yml.example.

        .EXAMPLE
            ConvertTo-MFTemplateProjectPath -ResourcePath 'github/workflows/buildTest.yml.example'

            #### DESCRIPTION
            Where the optional Build Test workflow goes in a project.

            #### OUTPUT
            ProjectPath                     Optional Variant
            -----------                     -------- -------
            .github/workflows/buildTest.yml     True

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The file's path relative to the resource folder, such as github/workflows/pesterTest.yml
        [Parameter(Mandatory,ValueFromPipeline)]
        [string]$ResourcePath
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="

        #Resource folder to project folder, in the order they're checked
        $folders = [ordered]@{
            'github/'       = '.github/'
            'azureDevOps/'  = '.azuredevops/'
            'scripts/'      = 'scripts/'
            'buildTest/'    = 'buildTest/'
            'projectRules/' = 'PSScriptAnalyzer/'
        }
    }
    process{
        $path = $ResourcePath -replace '\\', '/'
        foreach($folder in $folders.Keys)
        {
            #-clike, as the folders are named with this case in ModuleForge
            if($path -clike "$folder*")
            {
                $projectPath = $folders[$folder] + $path.Substring($folder.Length)
                #Its name in ModuleForge says which behaviour it's for. In a project it's always releaseModule.yml
                $variant = if($projectPath -match '/releaseModule\.(?<name>\w+)\.yml\.example$'){ $Matches.name.Substring(0,1).ToUpperInvariant() + $Matches.name.Substring(1) }
                if($variant){ $projectPath = $projectPath -replace '/releaseModule\.\w+\.yml', '/releaseModule.yml' }
                [PSCustomObject]@{
                    ProjectPath = $projectPath -replace '\.(example|template)$', ''
                    Optional    = $projectPath -like '*.example'
                    Variant     = $variant
                }
                return
            }
        }
        write-verbose "$ResourcePath isn't copied into projects"
    }
}
