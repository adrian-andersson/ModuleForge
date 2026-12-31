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
    $functionName = 'Set-MFFunctionAlias'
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

Describe 'Set-MFFunctionAlias' {
    Context 'Adding one' {
        It 'Should put it on a line of its own, below the other attributes' {
            $text = "function Get-Widget`r`n{`r`n    [CmdletBinding()]`r`n    PARAM()`r`n}"
            Set-MFFunctionAlias -Text $text -Function 'Get-Widget' -Add 'Get-Thing' | Should -BeExactly "function Get-Widget`r`n{`r`n    [CmdletBinding()]`r`n    [Alias('Get-Thing')]`r`n    PARAM()`r`n}"
        }

        It 'Should add it to the ones that are there: <Text>' -ForEach @(
            @{ Text = "[Alias('gt')]"; Expected = "[Alias('gt', 'Get-Thing')]" }
            @{ Text = "[alias('gt','gth')]"; Expected = "[alias('gt','gth', 'Get-Thing')]" }
        ){
            Set-MFFunctionAlias -Text "function Get-Widget { $Text param() }" -Function 'Get-Widget' -Add 'Get-Thing' | Should -BeExactly "function Get-Widget { $Expected param() }"
        }

        It 'Should leave a parameter''s alias alone' {
            $new = Set-MFFunctionAlias -Text "function Get-Widget { param([Alias('p')]`$Path) }" -Function 'Get-Widget' -Add 'Get-Thing'
            $new | Should -BeExactly "function Get-Widget { [Alias('Get-Thing')]param([Alias('p')]`$Path) }"
        }

        It 'Should make code that gives the function that alias' {
            $new = Set-MFFunctionAlias -Text "function Get-Widget {`n    param()`n    'widget'`n}" -Function 'Get-Widget' -Add 'Get-MFTestOldThing'
            & { . ([scriptblock]::Create($new)); Get-MFTestOldThing } | Should -Be 'widget'
        }

        It 'Should give nothing for a function with no param block' {
            Set-MFFunctionAlias -Text 'function Get-Widget { 1 }' -Function 'Get-Widget' -Add 'Get-Thing' | Should -BeNullOrEmpty
        }
    }

    Context 'Taking one away' {
        It 'Should keep the others' {
            Set-MFFunctionAlias -Text "function Get-Thing { [Alias('gt', 'Get-Widget', 'g')] param() }" -Function 'Get-Thing' -Remove 'Get-Widget' | Should -BeExactly "function Get-Thing { [Alias('gt', 'g')] param() }"
        }

        It 'Should take the attribute and its line when it was the only one' {
            Set-MFFunctionAlias -Text "function Get-Thing {`n    [Alias('Get-Widget')]`n    param()`n}" -Function 'Get-Thing' -Remove 'Get-Widget' | Should -BeExactly "function Get-Thing {`n    param()`n}"
        }

        It 'Should change nothing when it is not there' {
            $text = "function Get-Thing { [Alias('gt')] param() }"
            Set-MFFunctionAlias -Text $text -Function 'Get-Thing' -Remove 'Get-Widget' | Should -BeExactly $text
        }
    }
}
