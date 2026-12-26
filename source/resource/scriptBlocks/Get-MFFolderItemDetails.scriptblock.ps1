param($Path,$folderItems)

#The runspace starts in another folder. -LiteralPath, as this one's name can have brackets
Set-Location -LiteralPath $Path

function Get-MFScriptDetails {
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [Parameter()]
        [string]$RelativePath,
        [ValidateSet('Class','Function','All')]
        [Parameter()]
        [string]$Type = 'All',
        [Parameter()]
        [string]$FolderGroup
    )
    begin{
        write-verbose 'Checking Item'
        if($Path[-1] -eq '\' -or $Path[-1] -eq '/')
        {
            write-verbose 'Removing extra \ or / from path'
            $Path = $Path.Substring(0,$($Path.length-1))
            write-verbose "New Path $Path"
        }
        try{
            $file = get-item -LiteralPath $Path -ErrorAction Stop
        }catch{
            throw "File not found at: $Path"
        }
    }
    process{
        $parseTokens = $null
        $parseErrors = $null
        #ParseFile throws when the file can't be read, such as when it's locked or mid-save, which stops the job so the build fails
        $AST = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$parseTokens, [ref]$parseErrors)
        #A type defined in another source file isn't loaded yet when this file is parsed on its own, so those errors are expected and the AST is still complete.
        #Any other error, such as a missing brace, means the file can't be built as written
        $syntaxErrors = @($parseErrors).Where{ $_ -and $_.ErrorId -notin 'TypeNotFound','CustomAttributeTypeNotFound' }
        if($syntaxErrors.Count -ge 1)
        {
            $errorLines = $syntaxErrors.ForEach{ "  line $($_.Extent.StartLineNumber): $($_.Message)" }
            throw "Unable to parse $($Path):`n$($errorLines -join "`n")"
        }

        # FindAll returns every function at every nesting depth.
        # We only want top-level functions, so we filter out any function whose
        # line range is entirely contained within another function's line range.
        $AllFunctions = $AST.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
        $TopLevelFunctions = New-Object System.Collections.Generic.List[Object]
        foreach($func in $allFunctions){
            $isNested = $false
            foreach($parentFunc in $allFunctions)
            {
                if($func -ne $parentFunc -and $func.Extent.StartLineNumber -ge $parentFunc.Extent.StartLineNumber -and $func.Extent.EndLineNumber -le $parentFunc.Extent.EndLineNumber)
                {
                    $isNested = $true
                    break
                }
            }
            if(-not $isNested) {
                $TopLevelFunctions.add($func)
            }
        }

        $Classes = $AST.FindAll({ $args[0] -is [System.Management.Automation.Language.TypeDefinitionAst] }, $true)
        if($Type -eq 'All' -or $Type -eq 'Function')
        {
            $functionDetails = foreach ($Function in $TopLevelFunctions) {
                $cmdletDependenciesList      = New-Object System.Collections.Generic.List[string]
                $TypeDependenciesList        = New-Object System.Collections.Generic.List[string]
                $paramTypeDependenciesList   = New-Object System.Collections.Generic.List[string]
                $validatorTypeDependenciesList = New-Object System.Collections.Generic.List[string]
                $aliasList = New-Object System.Collections.Generic.List[string]
                $FunctionName = $Function.Name
                #Aliases declared with [Alias()] on the function, so the manifest can export them by name
                $aliasAttributes = $Function.Body.ParamBlock.Attributes | Where-Object { $_.TypeName.Name -in 'Alias','AliasAttribute','System.Management.Automation.AliasAttribute' }
                foreach($aliasArgument in $aliasAttributes.PositionalArguments)
                {
                    $aliasArgument.FindAll({ $args[0] -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true).Value.foreach{ $aliasList.add($_) }
                }
                $Cmdlets = $Function.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] }, $true)
                foreach($c in $Cmdlets)
                {
                    $cmdletDependenciesList.add($c.GetCommandName())
                }
                $TypeExpressions = $Function.FindAll({ $args[0] -is [System.Management.Automation.Language.TypeExpressionAst] }, $true)
                $TypeExpressions.TypeName.FullName.foreach{
                    $tname = $_
                    [string]$tnameReplace = $($tname.Replace('[','')).replace(']','')
                    $TypeDependenciesList.add($tnameReplace)
                }
                $Parameters = $Function.Body.ParamBlock.Parameters
                $Parameters.StaticType.Name.foreach{$paramTypeDependenciesList.add($_)}
                $attributes = $Parameters.Attributes
                foreach($att in $attributes)
                {
                    $refType = $att.TypeName.GetReflectionType()
                    if($refType -and ($refType.IsSubclassOf([System.Management.Automation.ValidateArgumentsAttribute]) -or [System.Management.Automation.ValidateArgumentsAttribute].IsAssignableFrom($refType))) {
                        [string]$tname = $Att.TypeName.FullName
                        [string]$tname = $($tname.Replace('[','')).replace(']','')
                        $validatorTypeDependenciesList.Add($tname)
                    }
                }

                [psCustomObject]@{
                    functionName   = $FunctionName
                    cmdLets        = $cmdletDependenciesList|group-object|Select-Object Name,Count
                    types          = $TypeDependenciesList|group-object|Select-Object Name,Count
                    parameterTypes = $paramTypeDependenciesList|group-object|Select-Object name,count
                    Validators     = $validatorTypeDependenciesList|Group-Object|Select-Object name,count
                    aliases        = $aliasList.ToArray()
                }
            }
            #Set-Alias or New-Alias outside a function runs at module load, so the manifest has to name its alias too.
            #Bind the parameters statically to read the name, whether passed as -Name, positionally or abbreviated.
            #Name is null when it is only known at runtime, such as a variable, so the build can warn about it
            $scriptLevelAliases = $AST.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] -and $args[0].GetCommandName() -in 'Set-Alias','New-Alias','sal','nal' }, $true) | Where-Object {
                $parent = $_.Parent
                while($parent -and $parent -isnot [System.Management.Automation.Language.FunctionDefinitionAst]){ $parent = $parent.Parent }
                !$parent
            } | ForEach-Object {
                $aliasName = $null
                $binding = [System.Management.Automation.Language.StaticParameterBinder]::BindCommand($_, $true)
                $nameArgument = $binding.BoundParameters['Name']
                if($nameArgument -and $nameArgument.ConstantValue -is [string])
                {
                    $aliasName = $nameArgument.ConstantValue
                }
                [psCustomObject]@{
                    Name = $aliasName
                    Text = $_.Extent.Text
                }
            }
        }
        if($Type -eq 'all' -or $Type -eq 'Class')
        {
            $classDetails = foreach ($Class in $Classes) {
                $className          = $Class.Name
                $classMethodsList   = New-Object System.Collections.Generic.List[string]
                $classPropertiesList = New-Object System.Collections.Generic.List[string]
                $Methods = $Class.Members | Where-Object { $_ -is [System.Management.Automation.Language.FunctionMemberAst] }
                foreach($m in $Methods)
                {
                    $classMethodsList.add($m.Name)
                }
                $Properties = $Class.Members | Where-Object { $_ -is [System.Management.Automation.Language.PropertyMemberAst] }
                foreach($p in $Properties)
                {
                    $classPropertiesList.add($p.Name)
                }
                [psCustomObject]@{
                    className  = $className
                    methods    = $classMethodsList|group-object|Select-Object Name,Count
                    properties = $classPropertiesList|group-object|Select-Object Name,Count
                }
            }
        }
        $objectHash = @{
            Name            = $file.Name
            Path            = $file.FullName
            FileSize        = "$([math]::round($file.length / 1kb,2)) kb"
            FunctionDetails = $functionDetails
            ScriptLevelAliases = @($scriptLevelAliases)
            ClassDetails    = $classDetails
            Content         = $AST.ToString()
        }
        if($RelativePath)
        {
            $objectHash.relativePath = $RelativePath
        }
        if($FolderGroup)
        {
            $objectHash.group = $FolderGroup
        }
        [psCustomObject]$objectHash
    }
}

#Function files are known by the source folder they were listed from, not by their full path.
#A path match also caught projects stored under any folder named private or functions, such as macOS's /private/var temp folder
$functionFolders = 'functions','public','private'

$folderItems.ForEach{
    if($_.folder -notin $functionFolders)
    {
        # Dot-source non-function files so custom types are reflected correctly
        # Only used to recognise validator types, so a file that won't load warns rather than failing the build. Reading it below still fails the build
        $typeFilePath = $_.Path
        try{
            . $typeFilePath
        }catch{
            Write-Warning "Unable to load types from $typeFilePath for dependency analysis: $($_.Exception.Message)"
        }
    }
}

$thisPath   = (Get-Item -LiteralPath $Path)
$relPathBase = ".$([IO.Path]::DirectorySeparatorChar)$($thisPath.name)"

$itemDetails = $folderItems.ForEach{
    $folderPath = join-path -path $_.folder -childpath $_.RelativePath.Substring(1)
    $relPath    = join-path -path $relPathBase -childpath $folderPath
    if($_.folder -in $functionFolders)
    {
        write-verbose "$($_.Path) matched on type: Function"
        Get-mfScriptDetails -Path $_.Path -RelativePath $relPath -type Function -folderGroup $_.folder
    }else{
        write-verbose "$($_.Path) matched on type: Class"
        Get-mfScriptDetails -Path $_.Path -RelativePath $relPath -type Class -folderGroup $_.folder
    }
}

write-verbose 'Return items in Context'
$inContextList           = New-Object System.Collections.Generic.List[string]
$filenameReference       = @{}
$filenameRelativeReference = @{}

$itemDetails.foreach{
    $fullPath = $_.path
    $relPath  = $_.relativePath
    write-verbose "Getting details for $($_.name)"
    $_.FunctionDetails.Foreach{
        $inContextList.add($_.functionName)
        $filenameReference.add($_.functionName,$fullPath)
        $filenameRelativeReference.Add($_.functionName,$relPath)
    }
    $_.ClassDetails.Foreach{
        $inContextList.add($_.className)
        $filenameReference.add($_.className,$fullPath)
        $filenameRelativeReference.Add($_.className,$relPath)
    }
}

$checklist = $filenameReference.GetEnumerator().name

foreach($item in $itemDetails)
{
    write-verbose "Checking dependencies for file: $($item.name)"
    $compareList = New-Object System.Collections.Generic.List[string]
    $item.ClassDetails.methods.name.foreach{$compareList.add($_)}
    $item.FunctionDetails.cmdlets.name.foreach{$compareList.add($_)}
    $item.FunctionDetails.types.Name.foreach{$compareList.add($_)}
    $item.FunctionDetails.validators.name.foreach{$compareList.add($_)}
    $item.FunctionDetails.parameterTypes.name.foreach{$compareList.add($_)}

    $dependenciesList = New-Object System.Collections.Generic.List[object]

    foreach($c in $compareList)
    {
        write-verbose "Checking dependency of $c"
        if($c -in $checklist)
        {
            write-verbose "$c found in checklist"
            if($item.path -ne $filenameReference["$c"])
            {
                $dependenciesList.add([psCustomObject]@{Reference=$c;ReferenceFile=$filenameRelativeReference["$c"]})
            }else{
                write-verbose "$c found in checklist - but in same file, ignoring"
            }
        }
    }

    #An array, as PowerShell mishandles a List[object] in some expressions, such as @($list)
    $item|add-member -MemberType NoteProperty -Name 'Dependencies' -Value $dependenciesList.ToArray()
    $item
}
