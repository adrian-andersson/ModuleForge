[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory, wherever the test is
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'
    #Functions that read source/resource use this in place of the built module's folder
    $mockPsScriptRoot = $sourcePath

    #The function under test, and anything it needs, by file name anywhere under source/, loaded in this order.
    #Put the files it depends on before it. Throws if a name is missing or found more than once
    $functionName = 'Get-MFNameDefinition'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFFolderItems.ps1'
        'Get-MFFileDefinition.ps1'
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function from its file, not from an installed module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFNameDefinition' {
    BeforeAll{
        $root = (New-Item -ItemType Directory -Path (Join-Path $TestDrive 'project')).FullName
        $files = @{
            'source/functions/reports/Get-Thing.ps1' = "function Get-Thing`n{`n    [Alias('Get-OldThing', 'gth')]`n    PARAM()`n    function Get-Inner {}`n}"
            'source/private/Things.ps1'              = "function script:Get-Helper {}`nfunction get-thing {}`n'Get-Named in text'"
            'source/classes/Ticket.ps1'              = 'class Ticket {}'
            'source/enums/Kind.ps1'                  = 'enum Kind { One }'
            'source/private/Get-Left.skip.ps1'       = 'function Get-Left {}'
        }
        foreach($file in $files.Keys)
        {
            $null = New-Item -ItemType Directory -Path (Split-Path (Join-Path $root $file) -Parent) -Force
            Set-Content -LiteralPath (Join-Path $root $file) -Value $files[$file]
        }
    }

    It 'Should find each place that defines a name, whatever its case or file' {
        $found = @(Get-MFNameDefinition -Root $root -Name 'GET-THING')
        $found.File | Should -Be @('source/functions/reports/Get-Thing.ps1', 'source/private/Things.ps1')
        $found.Line | Should -Be @(1, 2)
        $found.Folder | Should -Be @('functions', 'private')
        $found[1].Path | Should -Be (Get-Item (Join-Path $root 'source/private/Things.ps1')).FullName
    }

    It 'Should find <Name>, <Kind> of <Function>' -ForEach @(
        @{ Name = 'gth'; Kind = 'Alias'; Function = 'Get-Thing' }
        @{ Name = 'Get-Helper'; Kind = 'Function'; Function = 'Get-Helper' }
        @{ Name = 'Ticket'; Kind = 'Class'; Function = '' }
        @{ Name = 'Kind'; Kind = 'Enum'; Function = '' }
    ) {
        $found = Get-MFNameDefinition -Root $root -Name $Name
        $found.Kind | Should -Be $Kind
        "$($found.Function)" | Should -Be $Function
    }

    It 'Should find nothing for <Case>' -ForEach @(
        @{ Case = 'a helper inside a function'; Name = 'Get-Inner' }
        @{ Case = 'a name that''s only in text'; Name = 'Get-Named' }
        @{ Case = 'part of a name'; Name = 'Get-Thin' }
        @{ Case = 'a file the build leaves out'; Name = 'Get-Left' }
    ) {
        Get-MFNameDefinition -Root $root -Name $Name | Should -BeNullOrEmpty
    }
}
