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
            - validationClasses: see below

            A class property can't use a validator from its own file, as PowerShell needs the validator to exist before it
            reads the class. So a module with validators is built as three files: {ModuleName}.Types.ps1, with the enums and
            validators, {ModuleName}.Main.ps1, with everything else, and a module file that loads one, then the other.
            ScriptsToProcess would load them in order too, but PowerShell refuses it on a machine in Constrained Language
            Mode, even for a signed file.

            With -ExportClasses or -ExportEnums, the validators go in {ModuleName}.Validators.ps1, which the manifest loads
            through ScriptsToProcess beside the classes or enums. With -NoExternalFiles, they stay in the module file.

            A class or enum with a ModuleForgeTypeHelper comment that asks for it is exported by code at the end of the
            module: see Get-MFTypeHelper and Get-MFTypeExportContent. One that -ExportClasses or -ExportEnums already puts in
            ScriptsToProcess isn't, with a warning.

            Returns the functions and aliases to export, the scripts the manifest runs through ScriptsToProcess, the files
            the module's functions are in, whether the module file loads the others, and the types it exports.

        .EXAMPLE
            $exports = Write-MFBuildModuleContent -Item $folderItemDetails -ModuleFile $moduleFile -ModuleOutputFolder $moduleOutputFolder -ModuleName 'MyModule'

            #### DESCRIPTION
            Writes every source file into MyModule.psm1, or into MyModule.Types.ps1 and MyModule.Main.ps1 when there are
            validators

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
        [switch]$NoExternalFiles,
        #The comment to start each other code file with, as the module file already starts
        [Parameter()]
        [string]$Header
    )
    process{
        $scriptsToProcess = [System.Collections.Generic.List[string]]::new()
        $functionsToExport = [System.Collections.Generic.List[string]]::new()
        $aliasesToExport = [System.Collections.Generic.List[string]]::new()
        $typesToExport = [System.Collections.Generic.List[string]]::new()

        #References for external files, if needed
        $classesFileShortname = "$ModuleName.Classes.ps1"
        $classesFile = join-path -path $ModuleOutputFolder -ChildPath $classesFileShortname

        $validatorsFileShortname = "$ModuleName.Validators.ps1"
        $validatorsFile = join-path -path $ModuleOutputFolder -ChildPath $validatorsFileShortname

        $enumsFileShortname = "$ModuleName.Enums.ps1"
        $enumsFile = join-path -path $ModuleOutputFolder -ChildPath $enumsFileShortname

        $loadsFiles = !$NoExternalFiles -and !$ExportClasses -and !$ExportEnums -and $Item.group -contains 'validationClasses'
        $mainFile = $ModuleFile
        if($loadsFiles)
        {
            write-verbose 'There are validators, so the module file loads the types, then everything that uses them'
            $typesFile = Join-Path -Path $ModuleOutputFolder -ChildPath "$ModuleName.Types.ps1"
            $mainFile = Join-Path -Path $ModuleOutputFolder -ChildPath "$ModuleName.Main.ps1"
            foreach($codeFile in $typesFile, $mainFile)
            {
                if($Header){ $Header | Out-File -LiteralPath $codeFile -Force }else{ $null = New-Item -Path $codeFile -ItemType File -Force }
            }
            #Get-MFSigningFile.ps1 reads these two lines to find what else to sign
            @(
                '#Validators have to load before the code that uses them, so the types come first'
                ". `"`$PSScriptRoot/$ModuleName.Types.ps1`""
                ". `"`$PSScriptRoot/$ModuleName.Main.ps1`""
            ) | Out-File -LiteralPath $ModuleFile -Append
        }

        write-verbose 'Starting module Compile'
        write-debug 'Starting module Compile'
        foreach($sourceItem in $Item)
        {
            $typeHelper = Get-MFTypeHelper -Item $sourceItem
            $content = $typeHelper.Content
            $exportSwitch = @{ classes = 'ExportClasses'; enums = 'ExportEnums' }[$sourceItem.group]
            if($typeHelper.ExportedTypes -and $PSBoundParameters[$exportSwitch] -and !$NoExternalFiles)
            {
                write-warning "$($sourceItem.name) asks for $($typeHelper.ExportedTypes -join ', ') as a type accelerator, but -$exportSwitch already exports it, through ScriptsToProcess. Leave out -$exportSwitch to use the type accelerator"
            }else{
                foreach($typeName in $typeHelper.ExportedTypes){ $typesToExport.Add($typeName) }
            }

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

                    $content|out-file -LiteralPath $mainFile -Append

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

                    if($loadsFiles){
                        write-verbose 'Exporting enum content to types file'
                        $content|out-file -LiteralPath $typesFile -Append
                    }elseif($ExportEnums -and !$NoExternalFiles){
                        write-verbose 'Exporting enum content to external enum file'
                        $content|Out-file -LiteralPath $enumsFile -Append

                        if($enumsFileShortname -notIn $scriptsToProcess)
                        {
                            $scriptsToProcess.Add($enumsFileShortname)
                        }
                    }else{
                        write-verbose 'Exporting enum content to module file'
                        $content|out-file -LiteralPath $ModuleFile -Append

                    }
                }

                'validationClasses' {
                    Write-Information "Processing $($sourceItem.name) as a ValidationClass" -tags 'FilesProcessed'
                    write-verbose "Processing $($sourceItem.name) as ValidationClass"

                    if($loadsFiles)
                    {
                        write-verbose 'Exporting validator content to types file'
                        $content|out-file -LiteralPath $typesFile -Append
                    }elseif($NoExternalFiles){
                        write-verbose 'No ExternalFiles flag set'
                        write-warning 'By setting NoExternalFiles with files in the validationClasses folder, you run the risk of your validator class objects not loading correctly.'
                        write-warning 'If your module has DSC Classes, the NoExternalFiles switch will be forced. Avoid using custom validators with DSC Modules for predictable results'
                        write-verbose 'Exporting validator content to external module file'
                        $content|out-file -LiteralPath $ModuleFile -append
                    }else{
                        write-verbose 'Exporting validator content to external validators file'
                        $content|Out-file -LiteralPath $validatorsFile -Append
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
                        $content|Out-file -LiteralPath $classesFile -Append

                        if($classesFileShortname -notIn $scriptsToProcess)
                        {
                            $scriptsToProcess.Add($classesFileShortname)
                        }

                    }else{
                        write-verbose 'Exporting classes content to module file'
                        $content|out-file -LiteralPath $mainFile -append
                    }

                }

                'private' {
                    Write-Information "Processing $($sourceItem.name) as a Private (Non Exported) Function" -tags 'FilesProcessed'
                    write-verbose "Processing $($sourceItem.name) as a Private (Non Exported) Function"

                    $content|out-file -LiteralPath $mainFile -Append
                }

                Default {
                    write-warning "$($sourceItem.group) grouptype is unknown. Uncertain how to handle file: $($sourceItem.name). Will be skipped"
                }

            }
        }
        if($typesToExport.Count -ge 1)
        {
            write-verbose "Exporting as type accelerators: $($typesToExport -join ', ')"
            Get-MFTypeExportContent -ModuleName $ModuleName -TypeName $typesToExport | Out-File -LiteralPath $mainFile -Append
        }
        write-verbose 'Finished compiling module file'

        [PSCustomObject]@{
            FunctionsToExport = [string[]]$functionsToExport.ToArray()
            AliasesToExport   = [string[]]$aliasesToExport.ToArray()
            ScriptsToProcess  = [string[]]$scriptsToProcess.ToArray()
            FunctionFile      = [string[]]@(@($ModuleFile, $mainFile) | Select-Object -Unique)
            LoadsFiles        = [bool]$loadsFiles
            TypesToExport     = [string[]]$typesToExport.ToArray()
        }
    }
}
