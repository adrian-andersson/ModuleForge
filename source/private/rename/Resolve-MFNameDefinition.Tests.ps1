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
    $functionName = 'Resolve-MFNameDefinition'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ConvertTo-MFPrefixedName.ps1'
        'Get-MFFileDefinition.ps1'
        'Get-MFFolderItems.ps1'
        'Get-MFNameDefinition.ps1'
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function from its file, not from an installed module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Resolve-MFNameDefinition' {
    BeforeAll{
        $root = Join-Path -Path $TestDrive -ChildPath 'project'
        $files = @{
            'functions/Get-Thing.ps1'          = "function Get-Thing { [Alias('gt')] param() }"
            'functions/Get-ABCReport.ps1'      = 'function Get-ABCReport { }'
            'private/Get-Twice.ps1'            = 'function Get-Twice { }'
            'private/Helpers.ps1'              = 'function Get-Twice { }'
            'validationClasses/ValidateNameAttribute.ps1' = 'class ValidateNameAttribute { }'
        }
        foreach($name in $files.Keys){ $null = New-Item -Path (Join-Path -Path $root -ChildPath 'source' -AdditionalChildPath $name) -Value $files[$name] -Force }
    }

    It 'Should find <Name> as <Expected>' -ForEach @(
        @{ Name = 'get-thing'; Expected = 'Get-Thing' }
        @{ Name = 'Get-Report'; Expected = 'Get-ABCReport' }
        @{ Name = 'ValidateName'; Expected = 'ValidateNameAttribute' }
    ){
        (Resolve-MFNameDefinition -Root $root -Name $Name -Prefix 'ABC').Name | Should -BeExactly $Expected
    }

    It 'Should say which function an alias is of' {
        { Resolve-MFNameDefinition -Root $root -Name 'gt' } | Should -Throw 'gt is an alias of Get-Thing*'
    }

    It 'Should stop when it is defined twice, naming both files' {
        { Resolve-MFNameDefinition -Root $root -Name 'Get-Twice' } | Should -Throw '*Get-Twice.ps1:1*Helpers.ps1:1*'
    }

    It 'Should stop when nothing defines it' {
        { Resolve-MFNameDefinition -Root $root -Name 'Get-Nothing' } | Should -Throw 'Nothing under source defines Get-Nothing'
    }
}
