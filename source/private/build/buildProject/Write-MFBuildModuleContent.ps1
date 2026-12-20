function Write-MFBuildModuleContent
{
    <#
        .SYNOPSIS
            Writes each source file into the module file, or the script it belongs in, and returns what the manifest exports

        .DESCRIPTION
            Takes the source files, as Get-MFFolderItemDetails returns them, in the order they should load, and adds
            each one's content by its folder:

            - functions or public: the module file, exporting its functions and their aliases
            - private: the module file
            - classes and enums: the module file, or {ModuleName}.Classes.ps1 and {ModuleName}.Enums.ps1 with
              -ExportClasses and -ExportEnums
            - validationClasses: {ModuleName}.Validators.ps1, as a validator only resolves once loaded through
              ScriptsToProcess, or the module file with -NoExternalFiles

            Returns the functions and aliases to export, and the scripts the manifest runs through ScriptsToProcess.

        .EXAMPLE
            $exports = Write-MFBuildModuleContent -Item $folderItemDetails -ModuleFile $moduleFile -ModuleOutputFolder $moduleOutputFolder -ModuleName 'MyModule'

            #### DESCRIPTION
            Writes every source file into MyModule.psm1, and the validators into MyModule.Validators.ps1

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The source files, as Get-MFFolderItemDetails returns them
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Item,
        #The module file, already started, that the content is added to
        [Parameter(Mandatory)]
        [string]$ModuleFile,
        #The folder the module is built in, where the external scripts go
        [Parameter(Mandatory)]
        [string]$ModuleOutputFolder,
        #The module's name, which names the external scripts
        [Parameter(Mandatory)]
        [string]$ModuleName,
        #Put any classes in ScriptsToProcess
        [Parameter()]
        [switch]$ExportClasses,
        #Put any enums in ScriptsToProcess
        [Parameter()]
        [switch]$ExportEnums,
        #Keep everything in the module file
        [Parameter()]
        [switch]$NoExternalFiles
    )
    process{
        $scriptsToProcess = [System.Collections.Generic.List[string]]::new()
        $functionsToExport = [System.Collections.Generic.List[string]]::new()
        $aliasesToExport = [System.Collections.Generic.List[string]]::new()

        #References for external files, if needed
        $classesFileShortname = "$ModuleName.Classes.ps1"
        $classesFile = join-path -path $ModuleOutputFolder -ChildPath $classesFileShortname

        $validatorsFileShortname = "$ModuleName.Validators.ps1"
        $validatorsFile = join-path -path $ModuleOutputFolder -ChildPath $validatorsFileShortname

        $enumsFileShortname = "$ModuleName.Enums.ps1"
        $enumsFile = join-path -path $ModuleOutputFolder -ChildPath $enumsFileShortname

        write-verbose 'Starting module Compile'
        write-debug 'Starting module Compile'
        foreach($sourceItem in $Item)
        {
            switch($sourceItem.group)
            {
                'dscClasses' {
                    Write-Information "Processing $($sourceItem.name) as a DSCClass" -tags 'FilesProcessed'
                    write-verbose "Processing $($sourceItem.name) as a DSCClass"
                    throw 'DSC Classes currently not supported, sorry!'
                }

                #Exported functions, from source/functions or source/public
                { $_ -in 'functions','public' } {
                    Write-Information "Processing $($sourceItem.name) as a Function" -tags 'FilesProcessed'
                    write-verbose "Processing $($sourceItem.name) as a Function"

                    $sourceItem.content|out-file -LiteralPath $ModuleFile -Append

                    $sourceItem.functionDetails.functionName.forEach{
                        write-verbose "Adding $_ as functionToExport"
                        $functionsToExport.add($_)
                    }

                    $sourceItem.functionDetails.aliases.forEach{
                        write-verbose "Adding $_ as aliasToExport"
                        $aliasesToExport.add($_)
                    }

                    #Set-Alias or New-Alias at the top of the file, which the psm1 runs at load time
                    $sourceItem.ScriptLevelAliases.forEach{
                        if($_.Name)
                        {
                            write-verbose "Adding $($_.Name) as aliasToExport, from $($_.Text)"
                            $aliasesToExport.add($_.Name)
                        }else{
                            write-warning "$($sourceItem.name) creates an alias whose name is only known at runtime, so it will not be exported: $($_.Text). Use a literal name, or [Alias()] on the function"
                        }
                    }

                }

                'enums' {
                    Write-Information "Processing $($sourceItem.name) as a Enum" -tags 'FilesProcessed'
                    write-verbose "Processing $($sourceItem.name) as an Enum"

                    if($ExportEnums -and !$NoExternalFiles){
                        write-verbose 'Exporting enum content to external enum file'
                        $sourceItem.content|Out-file -LiteralPath $enumsFile -Append

                        if($enumsFileShortname -notIn $scriptsToProcess)
                        {
                            $scriptsToProcess.Add($enumsFileShortname)
                        }
                    }else{
                        write-verbose 'Exporting enum content to module file'
                        $sourceItem.content|out-file -LiteralPath $ModuleFile -Append

                    }
                }

                'validationClasses' {
                    Write-Information "Processing $($sourceItem.name) as a ValidationClass" -tags 'FilesProcessed'
                    write-verbose "Processing $($sourceItem.name) as ValidationClass"

                    if($NoExternalFiles)
                    {
                        write-verbose 'No ExternalFiles flag set'
                        write-warning 'By setting NoExternalFiles with files in the validationClasses folder, you run the risk of your validator class objects not loading correctly.'
                        write-warning 'If your module has DSC Classes, the NoExternalFiles switch will be forced. Avoid using custom validators with DSC Modules for predictable results'
                        write-verbose 'Exporting validator content to external module file'
                        $sourceItem.content|out-file -LiteralPath $ModuleFile -append
                    }else{
                        write-verbose 'Exporting validator content to external validators file'
                        $sourceItem.content|Out-file -LiteralPath $validatorsFile -Append
                        if($validatorsFileShortname -notIn $scriptsToProcess)
                        {
                            $scriptsToProcess.Add($validatorsFileShortname)
                        }

                    }
                }

                'classes' {
                    Write-Information "Processing $($sourceItem.name) as a Class" -tags 'FilesProcessed'
                    write-verbose "Processing $($sourceItem.name) as Class"

                    if($ExportClasses -and !$NoExternalFiles){
                        write-verbose 'Exporting classes content to external classes file'
                        $sourceItem.content|Out-file -LiteralPath $classesFile -Append

                        if($classesFileShortname -notIn $scriptsToProcess)
                        {
                            $scriptsToProcess.Add($classesFileShortname)
                        }

                    }else{
                        write-verbose 'Exporting classes content to external module file'
                        $sourceItem.content|out-file -LiteralPath $ModuleFile -append
                    }

                }

                'private' {
                    Write-Information "Processing $($sourceItem.name) as a Private (Non Exported) Function" -tags 'FilesProcessed'
                    write-verbose "Processing $($sourceItem.name) as a Private (Non Exported) Function"

                    $sourceItem.content|out-file -LiteralPath $ModuleFile -Append
                }

                Default {
                    write-warning "$($sourceItem.group) grouptype is unknown. Uncertain how to handle file: $($sourceItem.name). Will be skipped"
                }

            }
        }
        write-verbose 'Finished compiling module file'

        [PSCustomObject]@{
            FunctionsToExport = [string[]]$functionsToExport.ToArray()
            AliasesToExport   = [string[]]$aliasesToExport.ToArray()
            ScriptsToProcess  = [string[]]$scriptsToProcess.ToArray()
        }
    }
}
