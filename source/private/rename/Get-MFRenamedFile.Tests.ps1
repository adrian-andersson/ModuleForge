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
    $functionName = 'Get-MFRenamedFile'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function from its file, not from an installed module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFRenamedFile' {
    BeforeAll{
        $root = Join-Path -Path $TestDrive -ChildPath 'project'
        foreach($name in 'source/functions/Get-Thing.ps1', 'source/functions/Get-ThingName.ps1', 'source/functions/Get-Taken.ps1', 'source/private/Helpers.ps1', 'tests/Get-Thing.Tests.ps1', 'tests/Get-Thing.Slow.Tests.ps1', 'tests/Get-ThingName.Tests.ps1', 'buildTest/Get-Thing.Tests.ps1')
        {
            $null = New-Item -Path (Join-Path -Path $root -ChildPath $name) -Value '#' -Force
        }
    }

    It 'Should rename the function''s file and its tests, wherever they are' {
        $moves = Get-MFRenamedFile -Root $root -File 'source/functions/Get-Thing.ps1' -Name 'Get-Thing' -NewName 'Get-Widget' | Sort-Object -Property To
        $moves.To | Should -Be 'buildTest/Get-Widget.Tests.ps1', 'source/functions/Get-Widget.ps1', 'tests/Get-Widget.Slow.Tests.ps1', 'tests/Get-Widget.Tests.ps1'
    }

    It 'Should leave a file that is not named for the function' {
        Get-MFRenamedFile -Root $root -File 'source/private/Helpers.ps1' -Name 'Get-Other' -NewName 'Get-Widget' | Should -BeNullOrEmpty
    }

    It 'Should stop when a file with the new name is there' {
        { Get-MFRenamedFile -Root $root -File 'source/functions/Get-Thing.ps1' -Name 'Get-Thing' -NewName 'Get-Taken' } | Should -Throw "There's a Get-Taken.ps1 already*"
    }

    It 'Should allow a change of case' {
        (Get-MFRenamedFile -Root $root -File 'source/functions/Get-Taken.ps1' -Name 'Get-Taken' -NewName 'Get-TAKEN').To | Should -BeExactly 'source/functions/Get-TAKEN.ps1'
    }
}
