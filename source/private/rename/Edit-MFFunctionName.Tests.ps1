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
    $functionName = 'Edit-MFFunctionName'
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

Describe 'Edit-MFFunctionName' {
    Context 'A Verb-Noun name' {
        It 'Should change <Case>' -ForEach @(
            @{ Case = 'its definition'; Text = 'function Get-Thing { 1 }'; Expected = 'function Get-Widget { 1 }' }
            @{ Case = 'a call, whatever its case'; Text = '$x = get-thing -Name a'; Expected = '$x = Get-Widget -Name a' }
            @{ Case = 'a mock'; Text = 'Mock Get-Thing { 1 }'; Expected = 'Mock Get-Widget { 1 }' }
            @{ Case = 'its file name'; Text = "'Get-Thing.ps1', 'Get-Thing.Tests.ps1'"; Expected = "'Get-Widget.ps1', 'Get-Widget.Tests.ps1'" }
            @{ Case = 'a path to its file'; Text = '. .\functions\Get-Thing.ps1; . reports\Get-Thing.ps1'; Expected = '. .\functions\Get-Widget.ps1; . reports\Get-Widget.ps1' }
            @{ Case = 'a comment'; Text = '#Get-Thing, as Get-Thing.'; Expected = '#Get-Widget, as Get-Widget.' }
            @{ Case = 'its own module''s name in front'; Text = 'MyModule\Get-Thing'; Expected = 'MyModule\Get-Widget' }
        ){
            $edit = Edit-MFFunctionName -Text $Text -Name 'Get-Thing' -NewName 'Get-Widget' -ModuleName 'MyModule'
            $edit.Text | Should -BeExactly $Expected
            $edit.Checks | Should -BeNullOrEmpty
        }

        It 'Should leave a longer name that has it in it: <_>' -ForEach 'Get-Things', 'Get-ThingName', 'Forget-Thing', 'Get-Thing-Old' {
            $edit = Edit-MFFunctionName -Text $_ -Name 'Get-Thing' -NewName 'Get-Widget'
            $edit.Text | Should -BeExactly $_
            $edit.Changes | Should -BeNullOrEmpty
        }

        It 'Should leave another module''s command, and say so' {
            $edit = Edit-MFFunctionName -Text 'Other\Get-Thing; Get-Thing' -Name 'Get-Thing' -NewName 'Get-Widget' -ModuleName 'MyModule'
            $edit.Text | Should -BeExactly 'Other\Get-Thing; Get-Widget'
            $edit.Checks.Reason | Should -BeLike 'Another module*'
        }

        It 'Should give each changed line once, with its new text, and keep the line endings' {
            $edit = Edit-MFFunctionName -Text "a`r`n  Get-Thing | Get-Thing`r`nb`r`nGet-Thing`r`n" -Name 'Get-Thing' -NewName 'Get-Widget'
            $edit.Changes.Line | Should -Be 2, 4
            $edit.Changes[0].Text | Should -BeExactly 'Get-Widget | Get-Widget'
            $edit.Text | Should -BeExactly "a`r`n  Get-Widget | Get-Widget`r`nb`r`nGet-Widget`r`n"
        }
    }

    Context 'A name with no hyphen' {
        It 'Should change its definition, its calls and strings that are only the name' {
            $text = "function printTree { }`nprintTree -Depth 2`n'printTree', 'printTree.ps1'"
            $edit = Edit-MFFunctionName -Text $text -Name 'printTree' -NewName 'Show-Tree'
            $edit.Text | Should -BeExactly "function Show-Tree { }`nShow-Tree -Depth 2`n'Show-Tree', 'Show-Tree.ps1'"
            $edit.Checks | Should -BeNullOrEmpty
        }

        It 'Should leave it in text, and say where' {
            $edit = Edit-MFFunctionName -Text "#Runs report`n'the report is ready'`n`$report = report" -Name 'report' -NewName 'Get-Report'
            $edit.Text | Should -BeExactly "#Runs report`n'the report is ready'`n`$report = Get-Report"
            $edit.Checks.Line | Should -Be 1, 2, 3
        }

        It 'Should leave all of it in plain text' {
            $edit = Edit-MFFunctionName -Text 'Run report' -Name 'report' -NewName 'Get-Report' -PlainText
            $edit.Text | Should -BeExactly 'Run report'
            $edit.Checks | Should -HaveCount 1
        }
    }

    Context 'What it cannot be sure of' {
        It 'Should point out a name built at runtime: <_>' -ForEach '& "Get-$kind"', '$name = "Get-$kind"', '& "$verb-Thing" -Name a', '& "$($a.Verb)-Thing"' {
            $edit = Edit-MFFunctionName -Text $_ -Name 'Get-Thing' -NewName 'Get-Widget'
            $edit.Text | Should -BeExactly $_
            $edit.Checks.Reason | Should -BeLike '*built at runtime*'
        }

        It 'Should say nothing about a string that could not be it: <_>' -ForEach '& "Set-$kind"', '"$a-$b"', '"Get-$kind is done"', '& "$command"' {
            (Edit-MFFunctionName -Text $_ -Name 'Get-Thing' -NewName 'Get-Widget').Checks | Should -BeNullOrEmpty
        }

        It 'Should point out a column counted by hand, when the name gets shorter or longer' {
            $edit = Edit-MFFunctionName -Text "TabExpansion2 -inputScript 'Get-Thing -A' -cursorColumn 12" -Name 'Get-Thing' -NewName 'Get-Widget'
            $edit.Checks.Reason | Should -BeLike '*1 longer'
        }
    }
}
