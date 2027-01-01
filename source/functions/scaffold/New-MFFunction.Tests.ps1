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
        'Read-MFProjectConfig.ps1'
        'Get-MFFolderItems.ps1'
        'Get-MFTypeFileOrder.ps1'
        'Get-MFFolderItemDetails.ps1'
        'Add-MFProjectScripts.ps1'
        'Get-MFEditDistance.ps1'
        'Confirm-MFApprovedVerb.ps1'
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
        'ConvertTo-MFPrefixedName.ps1'
        'Get-MFFileDefinition.ps1'
        'Get-MFNameDefinition.ps1'
        'Test-MFBuiltInCommand.ps1'
        'Confirm-MFNameIsFree.ps1'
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
    #The note on what's left to do is kept out of this run's output. Its own tests take this away to read it
    $quietNote = 'New-MFFunction:InformationAction'
    $PSDefaultParameterValues[$quietNote] = 'Ignore'
}

AfterAll{
    #It's the session's table, so it's put back as it was for the test files after this one
    $PSDefaultParameterValues.Remove($quietNote)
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

    It 'Should refuse a name another file defines, as a function or an alias, saying where' {
        $path = & $newTestProject
        Set-Content -Path (Join-Path $path 'source/private/Things.ps1') -Value "function Get-Thing {}`nfunction Get-Other { [Alias('Get-OldThing')]PARAM() }`nclass Report {}"
        { New-MFFunction -Name Get-Thing -ModulePath $path } | Should -Throw 'Get-Thing is already defined, as a function, at source/private/Things.ps1:1*'
        { New-MFFunction -Name Get-OldThing -ModulePath $path } | Should -Throw 'Get-OldThing is already defined, as an alias of Get-Other, at source/private/Things.ps1:2*'
        { New-MFFunction -Name Report -Type Enums -ModulePath $path } | Should -Throw 'Report is already defined, as a class, at source/private/Things.ps1:3*'
        New-MFFunction -Name Get-Things -ModulePath $path | Should -HaveCount 2
    }

    It 'Should make a function with the name of one of PowerShell''s own commands, and warn' {
        $path = & $newTestProject
        $warnings = @(New-MFFunction -Name Get-Content -ModulePath $path -WarningAction Continue 3>&1 | Where-Object { $_ -is [Management.Automation.WarningRecord] })
        $warnings.Message -like 'PowerShell has a command called Get-Content*' | Should -HaveCount 1
        Join-Path $path 'source/functions/Get-Content.ps1' | Should -Exist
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

Describe 'New-MFFunction -Only' {
    BeforeAll{
        #A module brought across from elsewhere: a public function, the private function it calls, and the class that uses
        $newMigratedProject = {
            param([hashtable]$Settings = @{})
            $path = & $newTestProject $Settings
            $null = New-Item -ItemType Directory -Path (Join-Path $path 'source/functions/reports') -Force
            "class ReportLine`n{`n    [string]`$Text`n    ReportLine([string]`$Text){ `$this.Text = `$Text }`n}" | Set-Content (Join-Path $path 'source/classes/ReportLine.ps1')
            "function Format-ReportLine`n{`n    [CmdletBinding()]`n    param([string]`$Text)`n    [ReportLine]::new(`$Text)`n}" | Set-Content (Join-Path $path 'source/private/Format-ReportLine.ps1')
            "function Get-Report`n{`n    [CmdletBinding()]`n    param()`n    Format-ReportLine -Text 'report'`n}" | Set-Content (Join-Path $path 'source/functions/reports/Get-Report.ps1')
            $path
        }
    }

    It 'Should make only the source file with -Only Function' {
        $path = & $newTestProject
        $created = New-MFFunction -Name Get-Thing -Only Function -ModulePath $path
        $created.FullName | Should -Be (Join-Path $path 'source/functions/Get-Thing.ps1')
        Join-Path $path 'source/functions/Get-Thing.Tests.ps1' | Should -Not -Exist
    }

    It 'Should make a test beside an existing function, loading what it uses first, with -Only Test' {
        $path = & $newMigratedProject
        $created = New-MFFunction -Name Get-Report -Only Test -ModulePath $path
        $created.FullName | Should -Be (Join-Path $path 'source/functions/reports/Get-Report.Tests.ps1')
        Join-Path $path 'source/functions/reports/Get-Report.ps1' | Should -Exist
        $test = Get-Content $created.FullName -Raw
        $class = $test.IndexOf("'ReportLine.ps1'")
        $private = $test.IndexOf("'Format-ReportLine.ps1'")
        $self = $test.IndexOf('"$functionName.ps1"')
        $class | Should -BeGreaterThan 0
        $private | Should -BeGreaterThan $class
        $self | Should -BeGreaterThan $private
    }

    It 'Should make a test that runs, for an existing function' {
        $path = & $newMigratedProject
        $null = New-MFFunction -Name Get-Report -Only Test -ModulePath $path
        $result = & $invokeProjectTests (Join-Path $path 'source/functions/reports/Get-Report.Tests.ps1')
        $result.Result | Should -Be 'Passed'
        $result.Passed | Should -Be 1
    }

    It 'Should load only the file under test with -SkipDependency' {
        $path = & $newMigratedProject
        $created = New-MFFunction -Name Get-Report -Only Test -SkipDependency -ModulePath $path
        $test = Get-Content $created.FullName -Raw
        $test.Contains("'Format-ReportLine.ps1'") | Should -BeFalse
        $test.Contains('"$functionName.ps1"') | Should -BeTrue
    }

    It 'Should make a type''s test for an existing class, from where it is' {
        $path = & $newMigratedProject
        $created = New-MFFunction -Name ReportLine -Only Test -ModulePath $path
        $created.FullName | Should -Be (Join-Path $path 'source/classes/ReportLine.Tests.ps1')
        (Get-Content $created.FullName -Raw).Contains('$typeName') | Should -BeTrue
    }

    It 'Should put the test in the tests folder when the project prefers it' {
        $path = & $newMigratedProject @{ preferredTestFileLocation = 'TestsFolder' }
        $created = New-MFFunction -Name Get-Report -Only Test -ModulePath $path
        $created.FullName | Should -Be (Join-Path $path 'tests/Get-Report.Tests.ps1')
    }

    It 'Should make a test for each file piped in from Get-ChildItem' {
        $path = & $newMigratedProject
        $created = Get-ChildItem (Join-Path $path 'source') -Recurse -Filter *.ps1 | New-MFFunction -Only Test -ModulePath $path
        @($created).Count | Should -Be 3
        foreach($test in 'functions/reports/Get-Report.Tests.ps1','private/Format-ReportLine.Tests.ps1','classes/ReportLine.Tests.ps1')
        {
            Join-Path $path 'source' $test | Should -Exist
        }
    }

    It 'Should refuse -Only Test when there''s no file to test' {
        $path = & $newTestProject
        { New-MFFunction -Name Get-Missing -Only Test -ModulePath $path } | Should -Throw '*no Get-Missing.ps1 under source*'
    }

    It 'Should refuse -Only Test when the test is already there' {
        $path = & $newMigratedProject
        $null = New-MFFunction -Name Get-Report -Only Test -ModulePath $path
        { New-MFFunction -Name Get-Report -Only Test -ModulePath $path } | Should -Throw '*Get-Report.Tests.ps1 already exists*'
    }
}

Describe 'New-MFFunction in a project with a function prefix' {
    BeforeAll{ $path = & $newTestProject @{ functionPrefix = 'ABC' } }

    It 'Should write the prefix into <type> function names, in the file, the function and its test' -ForEach @(
        @{ type = 'Functions'; name = 'Get-Thing'; file = 'source/functions/Get-ABCThing' }
        @{ type = 'Private'; name = 'Format-Thing'; file = 'source/private/Format-ABCThing' }
    ) {
        $created = New-MFFunction -Name $name -Type $type -ModulePath $path
        $created.FullName | Should -Be @((Join-Path $path "$file.ps1"), (Join-Path $path "$file.Tests.ps1"))
        Get-Content -LiteralPath $created[0].FullName -Raw | Should -Match "(?m)^function $(Split-Path $file -Leaf)\s*$"
        (Get-Content -LiteralPath $created[1].FullName -Raw).Contains((Split-Path $file -Leaf)) | Should -BeTrue
    }

    It 'Should not add it to a name that has it, or to a class' {
        (New-MFFunction -Name Get-ABCOther -Only Function -ModulePath $path).Name | Should -Be 'Get-ABCOther.ps1'
        (New-MFFunction -Name Widget -Type Classes -Only Function -ModulePath $path).Name | Should -Be 'Widget.ps1'
    }

    It 'Should refuse a name whose prefixed form is already used' {
        $null = New-MFFunction -Name Get-Used -ModulePath $path
        { New-MFFunction -Name Get-Used -ModulePath $path } | Should -Throw 'Get-ABCUsed.ps1 already exists*'
    }

    It 'Should find the file for -Only Test by the name with or without the prefix, and first as given' {
        $null = New-MFFunction -Name Get-Late -Only Function -ModulePath $path
        (New-MFFunction -Name Get-Late -Only Test -ModulePath $path).Name | Should -Be 'Get-ABCLate.Tests.ps1'
        Set-Content -LiteralPath (Join-Path $path 'source/functions/Get-Plain.ps1') -Value 'function Get-Plain { }'
        (New-MFFunction -Name Get-Plain -Only Test -ModulePath $path).Name | Should -Be 'Get-Plain.Tests.ps1'
    }

    It 'Should never write DefaultCommandPrefix into a name, and warn when a public one has it already' {
        $older = & $newTestProject @{ DefaultCommandPrefix = 'ABC' }
        (New-MFFunction -Name Get-Thing -Only Function -ModulePath $older -WarningVariable plain -WarningAction SilentlyContinue).Name | Should -Be 'Get-Thing.ps1'
        $plain | Where-Object { "$_" -like '*DefaultCommandPrefix*' } | Should -BeNullOrEmpty
        $null = New-MFFunction -Name Get-ABCThing -Only Function -ModulePath $older -WarningVariable twice -WarningAction SilentlyContinue
        "$($twice[-1])" | Should -BeLike '*callers will see Get-ABCABCThing. Leave it out of the name'
        $null = New-MFFunction -Name Format-ABCThing -Type Private -Only Function -ModulePath $older -WarningVariable private -WarningAction SilentlyContinue
        $private | Where-Object { "$_" -like '*DefaultCommandPrefix*' } | Should -BeNullOrEmpty -Because 'the manifest only adds it to exported functions'
    }
}

Describe 'New-MFFunction says what''s left to do' {
    BeforeAll{
        #The information messages a call writes, apart from the files it returns
        $notesFrom = { param([scriptblock]$Call) @(& $Call 6>&1 | Where-Object { $_ -is [Management.Automation.InformationRecord] }) }
        $PSDefaultParameterValues.Remove($quietNote)
    }
    AfterAll{
        $PSDefaultParameterValues[$quietNote] = 'Ignore'
    }

    It 'Should say a new function does nothing yet, and is at 0% coverage until a test calls it' {
        $path = & $newTestProject
        $notes = & $notesFrom { New-MFFunction -Name Get-Thing -ModulePath $path }
        $notes.Count | Should -Be 1
        "$($notes[0].MessageData)" | Should -BeLike 'Get-Thing is a starting point: the function does nothing yet, and its test only checks the file loads. Until a test calls it, its coverage is 0%*Write the function, then tests for what it returns.'
        $notes[0].Tags | Should -Contain 'NextStep'
    }

    It 'Should say it once for several functions piped in, naming each' {
        $path = & $newTestProject
        $notes = & $notesFrom { 'Get-One', 'Get-Two' | ForEach-Object { [PSCustomObject]@{ Name = $_ } } | New-MFFunction -ModulePath $path }
        $notes.Count | Should -Be 1
        "$($notes[0].MessageData)" | Should -BeLike 'Get-One, Get-Two are each a starting point:*'
    }

    It 'Should say nothing for <type>, which coverage doesn''t measure' -ForEach @(
        @{ type = 'Classes'; name = 'Widget' }
        @{ type = 'Enums'; name = 'WidgetKind' }
    ) {
        $path = & $newTestProject
        & $notesFrom { New-MFFunction -Name $name -Type $type -ModulePath $path } | Should -BeNullOrEmpty
    }

    It 'Should say nothing when it made nothing, with -WhatIf' {
        $path = & $newTestProject
        & $notesFrom { New-MFFunction -Name Get-Thing -ModulePath $path -WhatIf } | Should -BeNullOrEmpty
    }

    It 'Should say nothing when asked not to, with -InformationAction' {
        $path = & $newTestProject
        & $notesFrom { New-MFFunction -Name Get-Thing -ModulePath $path -InformationAction Ignore } | Should -BeNullOrEmpty
    }
}