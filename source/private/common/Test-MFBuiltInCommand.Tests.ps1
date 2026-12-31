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
    $functionName = 'Test-MFBuiltInCommand'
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

Describe 'Test-MFBuiltInCommand' {
    It 'Should be true for <Case>' -ForEach @(
        @{ Case = 'a cmdlet'; Name = 'Get-Content' }
        @{ Case = 'a cmdlet of PowerShell''s core, in another case'; Name = 'where-object' }
        @{ Case = 'an alias'; Name = 'gci' }
        @{ Case = 'a function in a module it comes with'; Name = 'Compress-Archive' }
    ) {
        Test-MFBuiltInCommand -Name $Name | Should -BeTrue
    }

    It 'Should be false for a name PowerShell hasn''t got, a program, and one from another module or this session' {
        function Get-MadeUpHere {}
        foreach($name in 'Get-NothingAtAll', 'git', 'Invoke-Pester', 'Get-MadeUpHere')
        {
            Test-MFBuiltInCommand -Name $name | Should -BeFalse -Because "$name isn't PowerShell's own"
        }
    }
}
