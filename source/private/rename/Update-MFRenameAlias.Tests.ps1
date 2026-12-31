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
    $functionName = 'Update-MFRenameAlias'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Set-MFFunctionAlias.ps1'
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function from its file, not from an installed module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Update-MFRenameAlias' {
    BeforeAll{
        $newEdit = { param([string]$Text, [int[]]$Changed, [int[]]$Checked)
            $lines = $Text -split "`n"
            [PSCustomObject]@{ Text = $Text; Changes = @($Changed.ForEach({ [PSCustomObject]@{ Line = $_; Text = $lines[$_ - 1].Trim() } })); Checks = @($Checked.ForEach({ [PSCustomObject]@{ Line = $_; Text = $lines[$_ - 1].Trim(); Reason = 'Why' } })) }
        }
    }

    It 'Should list the alias''s line, and move the lines below it down' {
        $edit = & $newEdit "function Get-Widget {`n    param()`n    Get-Widget`n    check`n}" (1, 3) (, 4)
        $new = Update-MFRenameAlias -Edit $edit -Function 'Get-Widget' -Add 'Get-Thing'
        $new.Changes.Line | Should -Be 1, 2, 4
        $new.Changes[1].Text | Should -BeExactly "[Alias('Get-Thing')]"
        $new.Checks.Line | Should -Be 5
        $new.Checks.Reason | Should -Be 'Why'
    }

    It 'Should not list a line twice when it was changed already' {
        $edit = & $newEdit "function Get-Widget { [Alias('gt')] param() }" (, 1) @()
        $new = Update-MFRenameAlias -Edit $edit -Function 'Get-Widget' -Add 'Get-Thing'
        $new.Changes | Should -HaveCount 1
        $new.Changes[0].Text | Should -BeLike "*'gt', 'Get-Thing'*"
    }

    It 'Should move the lines up when an alias goes with its line' {
        $edit = & $newEdit "function Get-Thing {`n    [Alias('Get-Thing')]`n    param()`n    Get-Thing`n}" (1, 2, 4) @()
        $new = Update-MFRenameAlias -Edit $edit -Function 'Get-Thing' -Remove 'Get-Thing'
        $new.Text | Should -Not -BeLike '*Alias*'
        $new.Changes.Line | Should -Be 1, 3
    }

    It 'Should ask for the alias to be added by hand when there is no param block' {
        $new = Update-MFRenameAlias -Edit (& $newEdit 'function Get-Widget { 1 }' (, 1) @()) -Function 'Get-Widget' -Add 'Get-Thing'
        $new.Text | Should -BeExactly 'function Get-Widget { 1 }'
        $new.Checks.Reason | Should -BeLike 'No param block*Get-Thing*'
    }
}
