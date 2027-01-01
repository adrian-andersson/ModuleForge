function Get-MFFolderItemDetails
{

    <#
        .SYNOPSIS
            This function analyses a PS1 file, returning its content, any functions, classes and dependencies, as well as a relative location

        .DESCRIPTION
            The `Get-MFFolderItemDetails` function takes a path to source folder

            It generates details about all found PS1 files,
            including: The content of PS1 files, the names of any functions, the names of any classes, and any inter-related dependencies

            It loads the project's types in a runspace of its own, so they can be reflected correctly without having to load the module,
            So it works without having to build the manifest etc

            Files come back in the order the build puts them in the module: by folder, then by name, with a parent class
            before the classes that inherit from it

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
                $items = @(get-mfFolderItems -path $folderPath -psScriptsOnly)
                #A validator can inherit from another, as a class can
                if($_ -in 'classes','validationClasses'){ Get-MFTypeFileOrder -Item $items }else{ $items }
            }
        }

        write-verbose "Reading files; arguments `nPath:$($Path|out-string)`nFiles:`n$($folderItems.name|out-string))"
        #A runspace keeps the project's types and location out of this session, without the third of a second a job's process
        #takes to start. Not a thread job: only five run at once, so five builds started as thread jobs would wait forever
        $shell = [powershell]::Create()
        $output = $null
        $readErrors = [System.Collections.Generic.List[string]]::new()
        try{
            $output = @($shell.AddScript($sblock.ToString()).AddArgument($Path).AddArgument($folderItems).Invoke())
        }catch{
            #Invoke() wraps the error that stopped the script in one of its own
            $readErrors.Add(($_.Exception.InnerException ?? $_.Exception).Message)
        }finally{
            #Not .ForEach{}, which does nothing on these streams, without an error
            foreach($readError in $shell.Streams.Error){ $readErrors.Add($readError.Exception.Message) }
            foreach($readWarning in $shell.Streams.Warning){ Write-Warning $readWarning.Message }
            $shell.Dispose()
        }

        #A file that can't be read or parsed would otherwise be left out of the build without failing it
        if($readErrors.Count -ge 1)
        {
            throw "Unable to read every source file. The build would be missing their content:`n  $($readErrors -join "`n  ")"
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
