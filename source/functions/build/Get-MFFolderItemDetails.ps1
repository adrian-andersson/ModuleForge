function Get-MFFolderItemDetails
{

    <#
        .SYNOPSIS
            This function analyses a PS1 file, returning its content, any functions, classes and dependencies, as well as a relative location

        .DESCRIPTION
            The `Get-MFFolderItemDetails` function takes a path to source folder

            It creates a job that generates a details about all found PS1 files,
            including: The content of PS1 files, the names of any functions, the names of any classes, and any inter-related dependencies

            This function uses a job to import all the ps1 items so that all types can be reflected correctly without having to load the module,
            So it works without having to build the manifest etc

            This function is primary used to build dependency trees and during build to get file contents

        ------------
        .EXAMPLE
            Get-MFFolderItemDetails .\source

        .INPUTS
            [STRING] - Path to Source Folder is accepted as Pipeline Input or direct assignment

        .OUTPUTS
            [Object[]] - Returns an array of objects with detailed file metadata, including:
                - **Name** (`[String]`) - Name of the file.
                - **Path** (`[String]`) - Full file path.
                - **FileSize** (`[Int]`) - File size in kilobytes.
                - **FunctionDetails** (`[Object[]]`) - Details of functions within the file.
                - **ClassDetails** (`[Object[]]`) - Details of classes within the file.
                - **Contents** (`[String]`) - Entire script content.
                - **Group** (`[String]`) - Subfolder grouping.
                - **Dependencies** (`[Object[]]`) - References to other files with name and full path.

            Child Object Details:
            #### FunctionDetails (`[Object]`)
                - **functionName** (`[String]`) - Name of the function.
                - **cmdLets** (`[Object]`) - Functions/cmdlets called, with name and usage count.
                - **types** (`[Object]`) - Classes referenced, with name and usage count.
                - **parameterTypes** (`[Object]`) - Enums used.
                - **Validators** (`[Object]`) - Validator classes used.
                - **Properties** (`[String[]]`) - Properties within the function.

            #### ClassDetails (`[Object]`)
                - **ClassName** (`[String]`) - Name of the class.
                - **Methods** (`[String]`) - Methods defined in the class.
                - **Properties** (`[String[]]`) - Properties within the class.


        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFDynamicCodeScriptBlock', '', Justification = "Builds the script block from ModuleForge's own resource/scriptBlocks/Get-MFFolderItemDetails.scriptblock.ps1, which ships with the module, so it can run in parallel jobs")]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification='Plural Details reflects multiple attributes returned and improves clarity.')]
    PARAM(
        #Path to source folder.
        [Parameter(ValueFromPipelineByPropertyName,ValueFromPipeline)]
        [string]$Path = ((get-item 'source').fullname)
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        if($mockPsScriptRoot)
        {
            write-warning 'Assuming PSScriptRoot from $mockPsScriptRoot. This should only be done for testing'
            $resourceFolder = Join-Path $mockPsScriptRoot 'resource'
        }else{
            $resourceFolder = Join-Path $PSScriptRoot 'resource'
        }

        $scriptBlockPath = Join-Path -Path $resourceFolder -ChildPath 'scriptBlocks' -AdditionalChildPath 'Get-MFFolderItemDetails.scriptblock.ps1'
        if(!(Test-Path $scriptBlockPath))
        {
            throw "Unable to find scriptblock resource at: $scriptBlockPath"
        }
    }

    process{
        write-verbose 'Loading Scriptblock'
        [scriptblock]$sblock = [scriptblock]::Create((Get-Content $scriptBlockPath -Raw))

        write-verbose 'Getting Folder Items'
        #Exported functions can be in source/functions, source/public or both
        [array]$folders = @('enums','validationClasses','classes','dscClasses','functions','public','private')
        $folderItems = $folders.ForEach{
            $folderPath = Join-Path $Path -ChildPath $_
            if(!(test-path -LiteralPath $folderPath))
            {
                write-verbose "$folderPath not found. Skipping"
            }else{
                write-verbose "Getting items from $folderPath"
                get-mfFolderItems -path $folderPath -psScriptsOnly
            }
        }

        write-verbose "Starting Job; arguments `nPath:$($Path|out-string)`nFiles:`n$($folderItems.name|out-string))"
        #Start-Job can't start in a folder whose name has brackets: -WorkingDirectory reads wildcards, and an escaped
        #path reaches the job still escaped. So it starts in the temp folder, and the scriptblock moves to $Path itself
        $job = Start-Job -ScriptBlock $sblock -ArgumentList @($Path, $folderItems) -WorkingDirectory ([IO.Path]::GetTempPath())
        $job|Wait-Job|out-null
        write-verbose 'Retrieving output and returning result'
        $jobErrors = $null
        #The job's errors are collected in jobErrors and thrown together below, rather than written one by one as they arrive
        $output = Receive-Job -Job $job -ErrorVariable jobErrors -ErrorAction SilentlyContinue
        $jobState = $job.State
        remove-job -job $job

        #A file that can't be read or parsed would otherwise be left out of the build without failing it
        if($jobState -ne 'Completed' -or $jobErrors.Count -ge 1)
        {
            $errorText = @($jobErrors).ForEach{ "  $($_.Exception.Message)" } -join "`n"
            throw "Unable to read every source file (job state: $jobState). The build would be missing their content:`n$errorText"
        }

        [array]$expectedPaths = @($folderItems).ForEach{ $_.Path }
        [array]$returnedPaths = @($output).ForEach{ $_.Path }
        [array]$missingPaths = $expectedPaths.Where{ $_ -notin $returnedPaths }
        if($missingPaths.Count -ge 1 -or $returnedPaths.Count -ne $expectedPaths.Count)
        {
            throw "Found $($expectedPaths.Count) source files but read $($returnedPaths.Count). Missing:`n  $($missingPaths -join "`n  ")"
        }

        return $output
    }
}
