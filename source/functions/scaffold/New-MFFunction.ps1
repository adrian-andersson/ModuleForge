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

            Where the test goes comes from preferredTestFileLocation in moduleForgeConfig.xml: SideBySide, the default,
            or TestsFolder. Set it with Update-MFProject -PreferredTestFileLocation.

            An exported function goes in source/functions or source/public, from preferredPublicFolder in
            moduleForgeConfig.xml. The build reads both. Set it with Update-MFProject -PreferredPublicFolder.

            It won't create a file whose name is already used anywhere under source, as the build and the tests both find
            files by name. A function whose verb isn't an approved PowerShell verb is refused too, unless you use -Force.

        .EXAMPLE
            New-MFFunction -Name Get-Thing

            #### DESCRIPTION
            Adds a public function, exported by the module, and its test.

            #### OUTPUT
            source/functions/Get-Thing.ps1 and source/functions/Get-Thing.Tests.ps1, or in source/public, when that's the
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

        .OUTPUTS
            [System.IO.FileInfo] - The source file and the test file it created

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.IO.FileInfo])]
    PARAM(
        #The name of the function, class, enum or validation attribute. A function's name is Verb-Noun, such as Get-Thing
        [Parameter(Mandatory, Position = 0)]
        [ValidatePattern('^[A-Za-z][A-Za-z0-9]*(-[A-Za-z0-9]+)?$')]
        [string]$Name,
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
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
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

        #Each type's source folder and templates
        $types = @{
            Functions         = @{ Folder = 'functions'; Template = 'Function.ps1.txt'; Test = 'Function.Tests.ps1.txt'; Kind = 'function' }
            Private           = @{ Folder = 'private'; Template = 'Function.ps1.txt'; Test = 'Function.Tests.ps1.txt'; Kind = 'function' }
            Classes           = @{ Folder = 'classes'; Template = 'Class.ps1.txt'; Test = 'Type.Tests.ps1.txt'; Kind = 'class' }
            Enums             = @{ Folder = 'enums'; Template = 'Enum.ps1.txt'; Test = 'Type.Tests.ps1.txt'; Kind = 'enum' }
            ValidationClasses = @{ Folder = 'validationClasses'; Template = 'ValidationClass.ps1.txt'; Test = 'Type.Tests.ps1.txt'; Kind = 'validation attribute' }
        }

        #How many single-letter changes turn one word into another, to suggest the nearest approved verbs
        $editDistance = {
            param([string]$First,[string]$Second)
            $First = $First.ToLowerInvariant(); $Second = $Second.ToLowerInvariant()
            $previous = [int[]](0..$Second.Length)
            for($i = 1; $i -le $First.Length; $i++)
            {
                $current = [int[]]::new($Second.Length + 1)
                $current[0] = $i
                for($j = 1; $j -le $Second.Length; $j++)
                {
                    $cost = if($First[$i - 1] -eq $Second[$j - 1]){ 0 }else{ 1 }
                    $current[$j] = [math]::Min([math]::Min($current[$j - 1] + 1, $previous[$j] + 1), $previous[$j - 1] + $cost)
                }
                $previous = $current
            }
            $previous[$Second.Length]
        }
    }
    process{
        $configPath = Join-Path $ModulePath 'moduleForgeConfig.xml'
        if(!(Test-Path $configPath))
        {
            throw "No moduleForgeConfig.xml in $ModulePath. Run this from the root of a ModuleForge project, or use -ModulePath"
        }
        $config = Import-Clixml -Path $configPath

        #Exported functions go in the project's preferred folder. The build reads both. Configs made before the setting existed use functions
        $preferredPublic = if($config.preferredPublicFolder){ "$($config.preferredPublicFolder)" }else{ 'Functions' }
        if($preferredPublic -notin 'Functions','Public')
        {
            throw "preferredPublicFolder in moduleForgeConfig.xml is '$preferredPublic'. It should be Functions or Public. Set it with Update-MFProject -PreferredPublicFolder"
        }
        $types.Functions.Folder = $preferredPublic.ToLowerInvariant()
        #Public is another name for Functions
        if($Type -eq 'Public'){ $Type = 'Functions' }
        $typeDetail = $types[$Type]

        if($typeDetail.Kind -eq 'function')
        {
            if($Name -notmatch '^(?<verb>[A-Za-z]+)-(?<noun>[A-Za-z0-9]+)$')
            {
                throw "A function's name is Verb-Noun, such as Get-Thing. '$Name' isn't"
            }
            $verb = $Matches.verb
            $approved = (Get-Verb).Verb
            if($verb -notin $approved)
            {
                $nearest = $approved | Sort-Object { & $editDistance $verb $_ }, { $_ } | Select-Object -First 3
                $message = "'$verb' isn't an approved PowerShell verb, so PSScriptAnalyzer will warn about $Name and Import-Module shows a warning. Nearest approved verbs: $($nearest -join ', '). Get-Verb lists them all"
                if(!$Force)
                {
                    throw "$message. Use -Force to create it anyway"
                }
                write-warning $message
            }
        }elseif($Name -match '-'){
            throw "A $($typeDetail.Kind)'s name can't have a hyphen in it, as functions' names do. '$Name' does"
        }

        $shortName = $Name
        if($Type -eq 'ValidationClasses')
        {
            if($Name -notlike '*Attribute')
            {
                $Name = "$($Name)Attribute"
                write-warning "Named $Name, so it can be used on a parameter as [$shortName()]"
            }
            $shortName = $Name -replace 'Attribute$',''
        }

        $sourceRoot = Join-Path $ModulePath 'source'
        $sourceFolder = Join-Path $sourceRoot $typeDetail.Folder
        if($Folder)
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
        foreach($fileName in "$Name.ps1","$Name.Tests.ps1")
        {
            $existing = Get-ChildItem -Path $sourceRoot,(Join-Path $ModulePath 'tests') -Recurse -File -Filter $fileName -ErrorAction Ignore | Select-Object -First 1
            if($existing)
            {
                throw "$fileName already exists, at $($existing.FullName). Each name can only be used once, as the build and the tests find files by name"
            }
        }

        $author = if($config.moduleAuthors){ @($config.moduleAuthors)[0] }else{ 'Your Name' }
        $fill = {
            param([string]$TemplateName)
            (Get-Content -Path (Join-Path $templateFolder $TemplateName) -Raw).Replace('{{Name}}', $Name).Replace('{{ShortName}}', $shortName).Replace('{{Author}}', $author).Replace('{{Kind}}', $typeDetail.Kind)
        }

        #The test loads the file under test with this, and older projects may not have it. Skips existing files
        if(!(Test-Path (Join-Path $ModulePath 'scripts' -AdditionalChildPath 'Get-MFTestDependency.ps1')) -and $PSCmdlet.ShouldProcess($ModulePath, 'Add the project scripts the test uses'))
        {
            Add-MFProjectScripts -ModulePath $ModulePath -WarningAction SilentlyContinue
        }

        foreach($file in @(
            @{ Path = $sourceFile; Content = & $fill $typeDetail.Template }
            @{ Path = $testFile; Content = & $fill $typeDetail.Test }
        ))
        {
            if($PSCmdlet.ShouldProcess($file.Path, "Create $($typeDetail.Kind) file"))
            {
                $folderPath = Split-Path $file.Path -Parent
                if(!(Test-Path $folderPath)){ $null = New-Item -ItemType Directory -Path $folderPath -Force }
                write-verbose "Creating $($file.Path)"
                Set-Content -Path $file.Path -Value $file.Content -Encoding utf8NoBOM -NoNewline
                Get-Item -Path $file.Path
            }
        }
    }
}
