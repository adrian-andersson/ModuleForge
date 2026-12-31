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
    $functionName = 'Confirm-MFApprovedVerb'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFEditDistance.ps1'
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function from its file, not from an installed module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Confirm-MFApprovedVerb' {
    It 'Should say nothing about an approved verb' {
        Confirm-MFApprovedVerb -Name 'Get-Thing' -WarningVariable warnings | Should -BeNullOrEmpty
        $warnings | Should -BeNullOrEmpty
    }

    It 'Should stop at a name that is not Verb-Noun: <_>' -ForEach 'printTree', 'Get-', 'Get-The-Thing', 'Get Thing' {
        { Confirm-MFApprovedVerb -Name $_ -Force } | Should -Throw '*Verb-Noun*'
    }

    It 'Should stop at an unapproved verb, naming the nearest ones' {
        { Confirm-MFApprovedVerb -Name 'Gets-Thing' } | Should -Throw "*'Gets' isn't an approved PowerShell verb*Get*-Force*"
    }

    It 'Should only warn with -Force' {
        Confirm-MFApprovedVerb -Name 'Gets-Thing' -Force -WarningVariable warnings -WarningAction SilentlyContinue
        $warnings | Should -HaveCount 1
    }
}
