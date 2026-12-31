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
    $functionName = 'Confirm-MFNameIsFree'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFFolderItems.ps1'
        'Get-MFFileDefinition.ps1'
        'Get-MFNameDefinition.ps1'
        'Test-MFBuiltInCommand.ps1'
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function from its file, not from an installed module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Confirm-MFNameIsFree' {
    BeforeAll{
        $root = (New-Item -ItemType Directory -Path (Join-Path $TestDrive 'project/source/private') -Force).Parent.Parent.FullName
        Set-Content -LiteralPath (Join-Path $root 'source/private/Things.ps1') -Value "function Get-Thing { [Alias('gth')]PARAM() }`nenum Kind { One }"
    }

    It 'Should stop for <Name>, saying what and where it is' -ForEach @(
        @{ Name = 'get-thing'; Type = $false; Message = 'get-thing is already defined, as a function, at source/private/Things.ps1:1*' }
        @{ Name = 'gth'; Type = $false; Message = 'gth is already defined, as an alias of Get-Thing, at source/private/Things.ps1:1*' }
        @{ Name = 'Kind'; Type = $true; Message = 'Kind is already defined, as an enum, at source/private/Things.ps1:2*' }
    ) {
        { Confirm-MFNameIsFree -Root $root -Name $Name -Type:$Type } | Should -Throw $Message
    }

    It 'Should say nothing for a name that''s free, and only a function''s name can clash with a function' {
        Confirm-MFNameIsFree -Root $root -Name Get-Other 3>&1 | Should -BeNullOrEmpty
        Confirm-MFNameIsFree -Root $root -Name Kind 3>&1 | Should -BeNullOrEmpty
    }

    It 'Should warn, and carry on, for the name of one of PowerShell''s own commands' {
        Confirm-MFNameIsFree -Root $root -Name Get-Content -WarningAction Continue 3>&1 | Should -BeLike 'PowerShell has a command called Get-Content*'
        Confirm-MFNameIsFree -Root $root -Name Get-Content -Type 3>&1 | Should -BeNullOrEmpty
    }
}
