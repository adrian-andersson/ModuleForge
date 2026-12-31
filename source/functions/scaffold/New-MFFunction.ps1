function New-MFFunction
{
    <#
        .SYNOPSIS
            Adds a function, class, enum or validation attribute to a ModuleForge project, with its Pester test, ready to work on.

        .DESCRIPTION
            Creates the source file in the folder its type belongs in, from a template with the project's conventions built
            in, and its test file beside it or in the project's tests folder.

            For a function, the source file has comment-based help with an .EXAMPLE, which the docs are generated from,
            [CmdletBinding()], and the verbose and debug lines. Classes, enums and validation attributes get a starting
            shape to fill in.

            The test finds the project root, loads the file under test from source by name with
            scripts/Get-MFTestDependency.ps1, and checks it was loaded from there. That's all it tests: what the code does
            is yours to test. It loads the file by name, so it works whether it's beside the source or in the tests folder.

            A new function does nothing yet, and no test calls it, so its coverage is 0% until one does. New-MFFunction
            says so when it's done, as an information message, which -InformationAction SilentlyContinue turns off.

            Where the test goes comes from preferredTestFileLocation in moduleForgeConfig.xml: SideBySide, the default,
            or TestsFolder. Set it with Update-MFProject -PreferredTestFileLocation.

            An exported function goes in source/functions or source/public, from preferredPublicFolder in
            moduleForgeConfig.xml. The build reads both. Set it with Update-MFProject -PreferredPublicFolder.

            A project with a functionPrefix in moduleForgeConfig.xml has it written into each new function's name, public or
            private, so with ABC, Get-Thing is made as Get-ABCThing, in Get-ABCThing.ps1. A name that has it already is left
            as it is. Set it with Update-MFProject -FunctionPrefix.

            It won't create a file whose name is already used anywhere under source, as the build and the tests both find
            files by name. Nor one for a name another file already defines, as a function or an alias, or a class or an
            enum, as the build would put both in the module and only the last would be used. A function whose verb isn't an
            approved PowerShell verb is refused too, unless you use -Force. One with the name of one of PowerShell's own
            commands is made, with a warning, as it would run instead of PowerShell's.

            -Only makes one of the two files. -Only Test is for code that's already written, such as a module brought
            across from another project: it finds the file by name, makes its test, and lists the files it uses in the
            test's BeforeAll, from Get-MFDependencyTree, so the test loads what it needs. -SkipDependency leaves them out.
            Pipe files from Get-ChildItem to make a test for each.

        .EXAMPLE
            New-MFFunction -Name Get-Thing

            #### DESCRIPTION
            Adds a public function, exported by the module, and its test.

            #### OUTPUT
            source/public/Get-Thing.ps1 and source/public/Get-Thing.Tests.ps1, or in source/functions, when that's the
            project's preferredPublicFolder

        .EXAMPLE
            New-MFFunction -Name Format-ThingSize -Type Private -Folder reports

            #### DESCRIPTION
            Adds a helper function, in an area subfolder. Private functions are built into the module but not exported.

            #### OUTPUT
            source/private/reports/Format-ThingSize.ps1 and its test

        .EXAMPLE
            New-MFFunction -Name ValidateThingName -Type ValidationClasses

            #### DESCRIPTION
            Adds a validation attribute. The name gets Attribute added to the end, so it's used on a parameter as
            [ValidateThingName()].

            #### OUTPUT
            source/validationClasses/ValidateThingNameAttribute.ps1 and its test

        .EXAMPLE
            New-MFFunction -Name Get-Report -Only Test

            #### DESCRIPTION
            Makes a test for Get-Report.ps1, which is already under source. Its BeforeAll loads the files Get-Report
            uses, and the files they use, before Get-Report itself.

            #### OUTPUT
            Get-Report.Tests.ps1, beside Get-Report.ps1, or in the tests folder

        .EXAMPLE
            Get-ChildItem source/public -Recurse -Filter *.ps1 | Where-Object Name -notlike '*.Tests.ps1' | New-MFFunction -Only Test

            #### DESCRIPTION
            Makes a test for every exported function, after moving a module's functions into source/public. A function
            that already has a test is refused, and the rest carry on.

            #### OUTPUT
            A test file for each function

        .EXAMPLE
            New-MFFunction -Name Get-Thing -Only Function

            #### DESCRIPTION
            Makes only the source file, without a test.

            #### OUTPUT
            source/public/Get-Thing.ps1

        .OUTPUTS
            [System.IO.FileInfo] - The source file and the test file it created

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.IO.FileInfo])]
    PARAM(
        #The name of the function, class, enum or validation attribute. A function's name is Verb-Noun, such as Get-Thing.
        #A file name, such as Get-Thing.ps1, is read as its name, so files from Get-ChildItem can be piped in
        [Parameter(Mandatory, Position = 0, ValueFromPipelineByPropertyName)]
        [ValidatePattern('^[A-Za-z][A-Za-z0-9]*(-[A-Za-z0-9]+)?(\.ps1)?$')]
        [string]$Name,
        #Make only one of the two files. Function makes only the source file, of whatever type. Test makes only the test,
        #for a function, class, enum or validation attribute already under source, such as one brought from another
        #project. It's found by name, and the test goes beside it, or in the tests folder
        [Parameter()]
        [ValidateSet('Function','Test')]
        [string]$Only,
        #With -Only Test, load only the file under test, rather than also listing the files it uses, from
        #Get-MFDependencyTree, in the test's BeforeAll
        [Parameter()]
        [switch]$SkipDependency,
        #What to add, which decides the source folder: Functions, the default, which are exported, and also called Public;
        #Private helper functions; Classes; Enums; or ValidationClasses, for validation attributes
        [Parameter()]
        [ValidateSet('Functions','Public','Private','Classes','Enums','ValidationClasses')]
        [string]$Type = 'Functions',
        #A subfolder to group it in, such as reports, under the type's folder
        [Parameter()]
        [ValidatePattern('^[\w.-]+([\\/][\w.-]+)*$')]
        [string]$Folder,
        #Root path of the module. Uses the current working directory by default
        [Parameter()]
        [alias('Path')]
        [string]$ModulePath = $(Get-Location).path,
        #Create a function even if its verb isn't an approved PowerShell verb
        [Parameter()]
        [switch]$Force
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        if($mockPsScriptRoot)
        {
            #Assume we are in pester test, and use the $mockPsScriptRoot param
            write-warning 'Assuming PSScriptRoot from $mockPsScriptRoot. This should only be done for testing'
            $resourceFolder = Join-Path $mockPsScriptRoot 'resource'
        }else{
            $resourceFolder = Join-Path $PSScriptRoot 'resource'
        }
        $templateFolder = Join-Path $resourceFolder 'newFunction'
        if(!(Test-Path $templateFolder))
        {
            throw "Unable to find the New-MFFunction templates at $templateFolder"
        }
        #The functions started, for the note at the end on what's left to do
        $startedFunctions = [System.Collections.Generic.List[string]]::new()

        #Each type's source folder and templates
        $types = @{
            Functions         = @{ Folder = 'functions'; Template = 'Function.ps1.txt'; Test = 'Function.Tests.ps1.txt'; Kind = 'function' }
            Private           = @{ Folder = 'private'; Template = 'Function.ps1.txt'; Test = 'Function.Tests.ps1.txt'; Kind = 'function' }
            Classes           = @{ Folder = 'classes'; Template = 'Class.ps1.txt'; Test = 'Type.Tests.ps1.txt'; Kind = 'class' }
            Enums             = @{ Folder = 'enums'; Template = 'Enum.ps1.txt'; Test = 'Type.Tests.ps1.txt'; Kind = 'enum' }
            ValidationClasses = @{ Folder = 'validationClasses'; Template = 'ValidationClass.ps1.txt'; Test = 'Type.Tests.ps1.txt'; Kind = 'validation attribute' }
        }

        #What each project's source files depend on, worked out once however many names are piped in
        $detailCache = @{}
    }
    process{
        #A file name, such as Get-Thing.ps1 from Get-ChildItem, is read as its name
        $Name = $Name -replace '\.ps1$',''
        if($SkipDependency -and $Only -ne 'Test')
        {
            write-warning '-SkipDependency only changes -Only Test, as a new file has no dependencies yet'
        }
        $configPath = Join-Path $ModulePath 'moduleForgeConfig.xml'
        if(!(Test-Path $configPath))
        {
            throw "No moduleForgeConfig.xml in $ModulePath. Run this from the root of a ModuleForge project, or use -ModulePath"
        }
        $config = Read-MFProjectConfig -Path $configPath

        #Exported functions go in the project's preferred folder. The build reads both. Configs made before the setting existed use functions
        $preferredPublic = if($config.preferredPublicFolder){ "$($config.preferredPublicFolder)" }else{ 'Functions' }
        if($preferredPublic -notin 'Functions','Public')
        {
            throw "preferredPublicFolder in moduleForgeConfig.xml is '$preferredPublic'. It should be Functions or Public. Set it with Update-MFProject -PreferredPublicFolder"
        }
        $types.Functions.Folder = $preferredPublic.ToLowerInvariant()
        #Public is another name for Functions
        if($Type -eq 'Public'){ $Type = 'Functions' }
        $sourceRoot = Join-Path $ModulePath 'source'
        #Written into the name, so the name in the source is the one callers use
        $functionPrefix = "$($config.functionPrefix)".Trim()

        #A test for a file that's already there: its type and folder come from where it is
        $existingSource = $null
        if($Only -eq 'Test')
        {
            $candidates = @("$Name.ps1"; if($Name -notlike '*Attribute'){ "$($Name)Attribute.ps1" })
            $found = @(foreach($candidate in $candidates){
                Get-ChildItem -Path $sourceRoot -Recurse -File -Filter $candidate -ErrorAction Ignore
            })
            #The name as it was given comes first, then as New-MFFunction would have made it
            if(!$found)
            {
                $found = @(Get-ChildItem -Path $sourceRoot -Recurse -File -Filter "$(ConvertTo-MFPrefixedName -Name $Name -Prefix $functionPrefix).ps1" -ErrorAction Ignore)
            }
            if(!$found)
            {
                throw "There's no $Name.ps1 under source to make a test for. -Only Test makes a test for a file that's already there. Without -Only, New-MFFunction makes both"
            }
            if($found.Count -gt 1)
            {
                throw "$Name is in more than one file under source: $($found.FullName -join ', '). Each name can only be used once, as the build and the tests find files by name"
            }
            $existingSource = $found[0]
            $Name = $existingSource.BaseName
            $group = ($existingSource.FullName.Substring($sourceRoot.Length).TrimStart('\','/') -split '[\\/]')[0]
            $Type = switch($group){
                'functions' { 'Functions' }
                'public' { 'Functions' }
                'private' { 'Private' }
                'classes' { 'Classes' }
                'enums' { 'Enums' }
                'validationClasses' { 'ValidationClasses' }
                default { throw "$($existingSource.FullName) isn't in a folder New-MFFunction makes tests for: functions, public, private, classes, enums or validationClasses" }
            }
            write-verbose "Making a test for $($existingSource.FullName), a $($types[$Type].Kind)"
        }
        $typeDetail = $types[$Type]

        if($existingSource)
        {
            #Already written, so its name isn't checked again
        }elseif($typeDetail.Kind -eq 'function')
        {
            if($Name -notmatch '^(?<verb>[A-Za-z]+)-(?<noun>[A-Za-z0-9]+)$')
            {
                throw "A function's name is Verb-Noun, such as Get-Thing. '$Name' isn't"
            }
            $verb = $Matches.verb
            $approved = (Get-Verb).Verb
            if($verb -notin $approved)
            {
                #Quiet, as with -Verbose it would write a line for each of the hundred or so approved verbs
                $nearest = $approved | Sort-Object { Get-MFEditDistance -First $verb -Second $_ -Verbose:$false }, { $_ } | Select-Object -First 3
                $message = "'$verb' isn't an approved PowerShell verb, so PSScriptAnalyzer will warn about $Name and Import-Module shows a warning. Nearest approved verbs: $($nearest -join ', '). Get-Verb lists them all"
                if(!$Force)
                {
                    throw "$message. Use -Force to create it anyway"
                }
                write-warning $message
            }
            $Name = ConvertTo-MFPrefixedName -Name $Name -Prefix $functionPrefix
            #The manifest adds this one at import, so a name that has it too gives callers it twice
            $importPrefix = "$($config.DefaultCommandPrefix)".Trim()
            if($importPrefix -and $Type -eq 'Functions' -and (ConvertTo-MFPrefixedName -Name $Name -Prefix $importPrefix) -ceq $Name)
            {
                write-warning "This project's DefaultCommandPrefix adds $importPrefix to each name when the module is imported, so callers will see $verb-$importPrefix$(($Name -split '-', 2)[1]). Leave it out of the name"
            }
        }elseif($Name -match '-'){
            throw "A $($typeDetail.Kind)'s name can't have a hyphen in it, as functions' names do. '$Name' does"
        }

        $shortName = $Name
        if($Type -eq 'ValidationClasses')
        {
            if($Name -notlike '*Attribute' -and !$existingSource)
            {
                $Name = "$($Name)Attribute"
                write-warning "Named $Name, so it can be used on a parameter as [$shortName()]"
            }
            $shortName = $Name -replace 'Attribute$',''
        }

        $sourceFolder = Join-Path $sourceRoot $typeDetail.Folder
        if($existingSource)
        {
            $sourceFolder = $existingSource.DirectoryName
            if($Folder){ write-warning "-Folder is left out with -Only Test, as the test goes beside $($existingSource.Name), or in the tests folder" }
        }elseif($Folder)
        {
            #A subfolder of the type's folder only, so the file can't end up outside source, or in another type's folder
            if(($Folder -split '[\\/]') -contains '..' -or ($Folder -split '[\\/]') -contains '.')
            {
                throw "-Folder is a subfolder of source/$($typeDetail.Folder), such as reports, so it can't contain . or .. ('$Folder')"
            }
            $sourceFolder = Join-Path $sourceFolder $Folder
        }
        $sourceFile = Join-Path $sourceFolder "$Name.ps1"

        #Where the test goes. Configs made before the setting existed don't have it, and get the default
        $testLocation = if($config.preferredTestFileLocation){ "$($config.preferredTestFileLocation)" }else{ 'SideBySide' }
        if($testLocation -notin 'SideBySide','TestsFolder')
        {
            throw "preferredTestFileLocation in moduleForgeConfig.xml is '$testLocation'. It should be SideBySide or TestsFolder. Set it with Update-MFProject -PreferredTestFileLocation"
        }
        $testFolder = if($testLocation -eq 'TestsFolder'){ Join-Path $ModulePath 'tests' }else{ $sourceFolder }
        $testFile = Join-Path $testFolder "$Name.Tests.ps1"

        #The build and the tests find files by name, so a name can only be used once
        $makeSource = $Only -ne 'Test'
        $makeTest = $Only -ne 'Function'
        foreach($fileName in @(if($makeSource){ "$Name.ps1" }; if($makeTest){ "$Name.Tests.ps1" }))
        {
            $existing = Get-ChildItem -Path $sourceRoot,(Join-Path $ModulePath 'tests') -Recurse -File -Filter $fileName -ErrorAction Ignore | Select-Object -First 1
            if($existing)
            {
                throw "$fileName already exists, at $($existing.FullName). Each name can only be used once, as the build and the tests find files by name"
            }
        }

        #Whatever file it's in, as the build puts them all in one module. A test is for what's there already
        if($makeSource){ Confirm-MFNameIsFree -Root (Get-Item -LiteralPath $ModulePath).FullName -Name $Name -Type:($typeDetail.Kind -ne 'function') }

        $author = if($config.moduleAuthors){ @($config.moduleAuthors)[0] }else{ 'Your Name' }
        $fill = {
            param([string]$TemplateName)
            (Get-Content -Path (Join-Path $templateFolder $TemplateName) -Raw).Replace('{{Name}}', $Name).Replace('{{ShortName}}', $shortName).Replace('{{Author}}', $author).Replace('{{Kind}}', $typeDetail.Kind)
        }

        #The test loads the file under test with this, and older projects may not have it. Skips existing files
        if($makeTest -and !(Test-Path (Join-Path $ModulePath 'scripts' -AdditionalChildPath 'Get-MFTestDependency.ps1')) -and $PSCmdlet.ShouldProcess($ModulePath, 'Add the project scripts the test uses'))
        {
            Add-MFProjectScripts -ModulePath $ModulePath -WarningAction SilentlyContinue
        }

        $testContent = if($makeTest){ & $fill $typeDetail.Test }
        if($existingSource -and !$SkipDependency)
        {
            #The files it uses, and the files they use, each before what needs it, so the test loads them in a working order
            if(!$detailCache.ContainsKey($sourceRoot))
            {
                $detailCache[$sourceRoot] = try{
                    @(Get-MFFolderItemDetails -Path $sourceRoot -WarningAction SilentlyContinue -ErrorAction Stop)
                }catch{
                    write-warning "Couldn't work out what the files under source depend on, so the test only loads $Name.ps1. Add what it needs to its BeforeAll. $($_.Exception.Message)"
                    @()
                }
            }
            $byFile = @{}
            foreach($item in $detailCache[$sourceRoot]){ $byFile["$($item.Name)"] = $item }
            $ordered = [System.Collections.Generic.List[string]]::new()
            $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            $visit = {
                param([string]$FileName)
                if(!$seen.Add($FileName)){ return }
                foreach($dependency in @($byFile[$FileName].Dependencies))
                {
                    #The reference is a relative path, with either separator
                    $leaf = [regex]::Match("$($dependency.ReferenceFile)", '[^\\/]+$').Value
                    if($leaf){ & $visit $leaf }
                }
                $ordered.Add($FileName)
            }
            & $visit "$Name.ps1"
            $dependencyNames = @($ordered.Where{ $_ -ne "$Name.ps1" })
            write-verbose "$Name.ps1 depends on $($dependencyNames.Count) file(s): $($dependencyNames -join ', ')"
            if($dependencyNames.Count)
            {
                $testContent = [regex]::Replace($testContent, '(?m)^(?<indent>[ \t]*)"\$(functionName|typeName)\.ps1"', {
                    param($match)
                    $indent = $match.Groups['indent'].Value
                    $lineEnd = if($testContent.Contains("`r`n")){ "`r`n" }else{ "`n" }
                    (@($dependencyNames).ForEach{ "$indent'$_'" } -join $lineEnd) + $lineEnd + $match.Value
                })
            }
        }

        foreach($file in @(
            if($makeSource){ @{ Path = $sourceFile; Content = & $fill $typeDetail.Template } }
            if($makeTest){ @{ Path = $testFile; Content = $testContent } }
        ))
        {
            if($PSCmdlet.ShouldProcess($file.Path, "Create $($typeDetail.Kind) file"))
            {
                $folderPath = Split-Path $file.Path -Parent
                if(!(Test-Path $folderPath)){ $null = New-Item -ItemType Directory -Path $folderPath -Force }
                write-verbose "Creating $($file.Path)"
                Set-Content -Path $file.Path -Value $file.Content -Encoding utf8NoBOM -NoNewline
                Get-Item -Path $file.Path
                if($file.Path -eq $sourceFile -and $typeDetail.Kind -eq 'function'){ $startedFunctions.Add($Name) }
            }
        }
    }
    end{
        #A new function does nothing yet, and its test only loads it, so the first test run reports it at 0% coverage.
        #Said here, so that result isn't a surprise. Shown unless the caller says otherwise, with -InformationAction
        if($startedFunctions.Count)
        {
            $each = if($startedFunctions.Count -eq 1){ "$($startedFunctions[0]) is" }else{ "$($startedFunctions -join ', ') are each" }
            $show = if($PSBoundParameters.ContainsKey('InformationAction')){ $PSBoundParameters['InformationAction'] }else{ 'Continue' }
            Write-Information "$each a starting point: the function does nothing yet, and its test only checks the file loads. Until a test calls it, its coverage is 0%, which Invoke-MFPreFlight's Tests check reports, and which fails that check where the project's settings say coverage must pass. Write the function, then tests for what it returns." -Tags 'NextStep' -InformationAction $show
        }
    }
}
