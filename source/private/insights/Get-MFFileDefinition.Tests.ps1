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
    $functionName = 'Get-MFFileDefinition'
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

Describe 'Get-MFFileDefinition' {
    It 'Should list each function with its aliases, and each class and enum, with their lines' {
        $path = Join-Path $TestDrive 'many.ps1'
        Set-Content -LiteralPath $path -Value "enum Kind { One }`nclass Ticket { [void]Close(){} }`nfunction script:Get-Thing`n{`n    [Alias('Get-OldThing', 'gth')]`n    PARAM()`n    function Get-Inner {}`n}`nif(`$IsWindows){ function Get-Path {} }"
        $found = Get-MFFileDefinition -Path $path
        $found | ForEach-Object { "$($_.Name)|$($_.Kind)|$($_.Function)|$($_.Line)" } | Should -Be @('Kind|Enum||1', 'Ticket|Class||2', 'Get-Thing|Function|Get-Thing|3', 'Get-OldThing|Alias|Get-Thing|5', 'gth|Alias|Get-Thing|5')
    }

    It 'Should give nothing for a file that defines nothing' {
        $path = Join-Path $TestDrive 'none.ps1'
        Set-Content -LiteralPath $path -Value '#notes'
        Get-MFFileDefinition -Path $path | Should -BeNullOrEmpty
    }
}
