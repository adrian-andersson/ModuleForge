[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $mockPsScriptRoot = $sourcePath

    #Dependencies by filename anywhere under source/, loaded in this order. Throws if a name is missing or found more than once
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Add-MFProjectScripts.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'New-MFFunction'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A project with a config and the source folders, as New-MFProject makes them
    $newTestProject = {
        param([hashtable]$Settings = @{})
        $path = Join-Path $TestDrive ([guid]::NewGuid().Guid)
        foreach($folder in 'functions','private','classes','enums','validationClasses'){ $null = New-Item -ItemType Directory -Path (Join-Path $path 'source' $folder) -Force }
        $config = @{ moduleName = 'TestModule'; moduleAuthors = @('Ada Lovelace') }
        foreach($key in $Settings.Keys){ $config[$key] = $Settings[$key] }
        [PSCustomObject]$config | Export-Clixml -Path (Join-Path $path 'moduleForgeConfig.xml')
        $path
    }
    #Runs a project's tests in a separate process, so this Pester run isn't disturbed
    $invokeProjectTests = {
        param([string]$Path)
        $script = "`$r = Invoke-Pester -Path '$Path' -PassThru -Output None; '{0}|{1}|{2}' -f `$r.PassedCount, `$r.FailedCount, `$r.Result"
        $parts = (pwsh -NoProfile -Command $script | Select-Object -Last 1) -split '\|'
        [PSCustomObject]@{ Passed = [int]$parts[0]; Failed = [int]$parts[1]; Result = $parts[2] }
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (get-command $functionName).source | should -BeNullOrEmpty
    }
}

Describe 'New-MFFunction places each type' {
    It 'Should add a public function and its test, beside it, by default' {
        $path = & $newTestProject
        $created = New-MFFunction -Name Get-Thing -ModulePath $path
        $created.FullName | Should -Be @((Join-Path $path 'source/functions/Get-Thing.ps1'), (Join-Path $path 'source/functions/Get-Thing.Tests.ps1'))
    }

    It 'Should put <type> in <folder>' -ForEach @(
        @{ type = 'Private'; name = 'Format-Thing'; folder = 'source/private' }
        @{ type = 'Classes'; name = 'Widget'; folder = 'source/classes' }
        @{ type = 'Enums'; name = 'WidgetSize'; folder = 'source/enums' }
    ) {
        $path = & $newTestProject
        $null = New-MFFunction -Name $name -Type $type -ModulePath $path
        Join-Path $path $folder "$name.ps1" | Should -Exist
        Join-Path $path $folder "$name.Tests.ps1" | Should -Exist
    }

    It 'Should name a validation attribute so it can be used without its Attribute ending' {
        $path = & $newTestProject
        $null = New-MFFunction -Name ValidateWidget -Type ValidationClasses -ModulePath $path -WarningVariable warned
        $file = Join-Path $path 'source/validationClasses/ValidateWidgetAttribute.ps1'
        $file | Should -Exist
        Get-Content $file -Raw | Should -BeLike '*class ValidateWidgetAttribute : System.Management.Automation.ValidateArgumentsAttribute*'
        Get-Content $file -Raw | Should -BeLike '*`[ValidateWidget()`]*'
        "$warned" | Should -BeLike '*`[ValidateWidget()`]*'
    }

    It 'Should leave a validation attribute name that already ends with Attribute as it is' {
        $path = & $newTestProject
        $null = New-MFFunction -Name ValidateSizeAttribute -Type ValidationClasses -ModulePath $path
        Join-Path $path 'source/validationClasses/ValidateSizeAttribute.ps1' | Should -Exist
    }

    It 'Should put it in a subfolder with -Folder' {
        $path = & $newTestProject
        $null = New-MFFunction -Name Get-Report -Folder reports -ModulePath $path
        Join-Path $path 'source/functions/reports/Get-Report.ps1' | Should -Exist
        Join-Path $path 'source/functions/reports/Get-Report.Tests.ps1' | Should -Exist
    }

    It 'Should put the test in the tests folder, with no subfolders, when the project prefers TestsFolder' {
        $path = & $newTestProject @{ preferredTestFileLocation = 'TestsFolder' }
        $null = New-MFFunction -Name Get-Report -Folder reports -ModulePath $path
        Join-Path $path 'source/functions/reports/Get-Report.ps1' | Should -Exist
        Join-Path $path 'tests/Get-Report.Tests.ps1' | Should -Exist
    }

    It 'Should put an exported function in source/public when that is the preferred folder' {
        $path = & $newTestProject @{ preferredPublicFolder = 'Public' }
        $null = New-MFFunction -Name Get-Thing -ModulePath $path
        Join-Path $path 'source/public/Get-Thing.ps1' | Should -Exist
        Join-Path $path 'source/functions/Get-Thing.ps1' | Should -Not -Exist
    }

    It 'Should treat -Type Public as another name for Functions' {
        $path = & $newTestProject
        $null = New-MFFunction -Name Get-Thing -Type Public -ModulePath $path
        Join-Path $path 'source/functions/Get-Thing.ps1' | Should -Exist
    }

    It 'Should refuse a name already used in the other exported folder' {
        $path = & $newTestProject @{ preferredPublicFolder = 'Public' }
        $null = New-Item -ItemType File -Path (Join-Path $path 'source/functions/Get-Thing.ps1') -Force
        { New-MFFunction -Name Get-Thing -ModulePath $path } | Should -Throw '*Get-Thing.ps1 already exists*'
    }

    It 'Should throw for a preferredPublicFolder it does not know' {
        $path = & $newTestProject @{ preferredPublicFolder = 'Exported' }
        { New-MFFunction -Name Get-Thing -ModulePath $path } | Should -Throw '*Functions or Public*'
    }

    It 'Should throw for a preferredTestFileLocation it does not know' {
        $path = & $newTestProject @{ preferredTestFileLocation = 'Elsewhere' }
        { New-MFFunction -Name Get-Thing -ModulePath $path } | Should -Throw '*SideBySide or TestsFolder*'
    }
}

Describe 'New-MFFunction fills in the templates' {
    BeforeAll {
        $path = & $newTestProject
        $null = New-MFFunction -Name Get-Thing -ModulePath $path
        $function = Get-Content (Join-Path $path 'source/functions/Get-Thing.ps1') -Raw
        $test = Get-Content (Join-Path $path 'source/functions/Get-Thing.Tests.ps1') -Raw
    }

    It 'Should give a function its name, help with an example, and the project author' {
        $function | Should -BeLike 'function Get-Thing*'
        $function | Should -BeLike '*.EXAMPLE*Get-Thing*'
        $function | Should -BeLike '*Author: Ada Lovelace*'
        $function | Should -BeLike '*`[CmdletBinding()`]*'
        $function | Should -Not -BeLike '*{{*'
    }

    It 'Should give the test the walk up to the project, the function name, and the clean environment test' {
        $test | Should -BeLike '*moduleForgeConfig.xml*'
        $test | Should -BeLike "*`$functionName = 'Get-Thing'*"
        $test | Should -BeLike '*Get-MFTestDependency.ps1*'
        $test | Should -BeLike "*Describe 'Check Clean Environment'*"
        $test | Should -Not -BeLike '*{{*'
    }

    It 'Should add the project scripts the test uses, when the project has none' {
        Join-Path $path 'scripts/Get-MFTestDependency.ps1' | Should -Exist
    }
}

Describe 'New-MFFunction refuses' {
    It 'Should refuse a name already used anywhere under source' {
        $path = & $newTestProject
        $null = New-MFFunction -Name Get-Thing -Type Private -ModulePath $path
        { New-MFFunction -Name Get-Thing -ModulePath $path } | Should -Throw '*Get-Thing.ps1 already exists*'
    }

    It 'Should refuse a name whose test file is already in the tests folder' {
        $path = & $newTestProject
        $null = New-Item -ItemType File -Path (Join-Path $path 'tests/Get-Thing.Tests.ps1') -Force
        { New-MFFunction -Name Get-Thing -ModulePath $path } | Should -Throw '*Get-Thing.Tests.ps1 already exists*'
    }

    It 'Should refuse an unapproved verb, naming the nearest approved ones' {
        $path = & $newTestProject
        { New-MFFunction -Name Fetch-Thing -ModulePath $path } | Should -Throw "*'Fetch' isn't an approved PowerShell verb*-Force*"
        Join-Path $path 'source/functions/Fetch-Thing.ps1' | Should -Not -Exist
    }

    It 'Should create it anyway with -Force, and warn' {
        $path = & $newTestProject
        $null = New-MFFunction -Name Fetch-Thing -ModulePath $path -Force -WarningVariable warned
        Join-Path $path 'source/functions/Fetch-Thing.ps1' | Should -Exist
        "$warned" | Should -BeLike '*Nearest approved verbs*'
    }

    It 'Should refuse a function name that is not Verb-Noun' {
        $path = & $newTestProject
        { New-MFFunction -Name Thing -ModulePath $path } | Should -Throw '*Verb-Noun*'
    }

    It 'Should refuse a hyphen in a class name' {
        $path = & $newTestProject
        { New-MFFunction -Name Get-Widget -Type Classes -ModulePath $path } | Should -Throw '*hyphen*'
    }

    It 'Should refuse a path in -Folder that leaves the source folder' {
        $path = & $newTestProject
        { New-MFFunction -Name Get-Thing -Folder '../elsewhere' -ModulePath $path } | Should -Throw "*can't contain . or ..*"
        { New-MFFunction -Name Get-Thing -Folder 'reports/../..' -ModulePath $path } | Should -Throw "*can't contain . or ..*"
        Join-Path $path 'elsewhere' | Should -Not -Exist
    }

    It 'Should throw outside a ModuleForge project' {
        { New-MFFunction -Name Get-Thing -ModulePath $TestDrive } | Should -Throw '*No moduleForgeConfig.xml*'
    }

    It 'Should create nothing with -WhatIf' {
        $path = & $newTestProject
        $null = New-MFFunction -Name Get-Thing -ModulePath $path -WhatIf
        Join-Path $path 'source/functions/Get-Thing.ps1' | Should -Not -Exist
        Join-Path $path 'scripts' | Should -Not -Exist
    }
}

Describe 'What New-MFFunction creates is ready to use' {
    BeforeAll {
        $sideBySide = & $newTestProject
        $null = New-MFFunction -Name Get-Thing -ModulePath $sideBySide
        $null = New-MFFunction -Name Format-Thing -Type Private -Folder helpers -ModulePath $sideBySide
        $null = New-MFFunction -Name Widget -Type Classes -ModulePath $sideBySide
        $null = New-MFFunction -Name WidgetSize -Type Enums -ModulePath $sideBySide
        $null = New-MFFunction -Name ValidateWidget -Type ValidationClasses -ModulePath $sideBySide
        $testsFolder = & $newTestProject @{ preferredTestFileLocation = 'TestsFolder' }
        $null = New-MFFunction -Name Get-Thing -Folder reports -ModulePath $testsFolder
        $null = New-MFFunction -Name Widget -Type Classes -ModulePath $testsFolder
    }

    It 'Should pass its own tests, for every type, beside the source' {
        $result = & $invokeProjectTests $sideBySide
        $result.Failed | Should -Be 0
        $result.Passed | Should -Be 5
        $result.Result | Should -Be 'Passed'
    }

    It 'Should pass its own tests from the tests folder' {
        $result = & $invokeProjectTests $testsFolder
        $result.Failed | Should -Be 0
        $result.Passed | Should -Be 2
        $result.Result | Should -Be 'Passed'
    }

    It 'Should have nothing for PSScriptAnalyzer to report' -Skip:(!(Get-Module -ListAvailable PSScriptAnalyzer)) {
        $findings = Get-ChildItem -Path $sideBySide -Recurse -Filter *.ps1 | Where-Object { $_.FullName -notlike '*scripts*' } | ForEach-Object { Invoke-ScriptAnalyzer -Path $_.FullName }
        $findings | ForEach-Object { "$($_.ScriptName):$($_.Line) $($_.RuleName)" } | Should -BeNullOrEmpty
    }
}
