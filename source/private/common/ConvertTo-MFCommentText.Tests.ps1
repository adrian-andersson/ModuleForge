[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory, wherever the test is
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'

    $functionName = 'ConvertTo-MFCommentText'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }

    #What ends a block comment, built from pieces so this file never holds one outside a string
    $close = '#' + '>'
    $open = '<' + '#'
    #A value inside a header comment, as Build-MFProject writes one, parsed the way PowerShell would on import
    $parseHeader = {
        param([string]$Value)
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput("$open`n`tSource Branch: $Value`n$close", [ref]$null, [ref]$errors)
        [PSCustomObject]@{
            Errors     = @($errors).Count
            Statements = @($ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.StatementAst] }, $true)).Count
        }
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function from its file, not from an installed module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'ConvertTo-MFCommentText' {
    It 'Returns an ordinary value as it was' {
        ConvertTo-MFCommentText -Text 'feature/login-2' | Should -BeExactly 'feature/login-2'
    }

    It 'Leaves no comment end in <Name>' -ForEach @(
        @{ Name = 'a branch name that ends the comment'; Pieces = 'a', '#', '>', ';Write-Output(1);', '<', '#' }
        @{ Name = 'two in a row'; Pieces = '#', '>', '#', '>' }
        @{ Name = 'one split over two lines'; Pieces = 'a#', "`n", '>b' }
        @{ Name = 'doubled characters'; Pieces = '##', '>>' }
    ) {
        $result = ConvertTo-MFCommentText -Text ($Pieces -join '')
        $result.Contains($close) | Should -BeFalse
    }

    It 'Keeps a hostile branch name as comment, where the same name unchanged would be code' {
        $hostile = "a$close;Write-Output(1);$open"

        #The reason for the function: unchanged, the header parses cleanly and holds a statement
        $before = & $parseHeader $hostile
        $before.Errors | Should -Be 0
        $before.Statements | Should -BeGreaterThan 0

        $after = & $parseHeader (ConvertTo-MFCommentText -Text $hostile)
        $after.Errors | Should -Be 0
        $after.Statements | Should -Be 0
    }

    It 'Puts a value with line breaks on one line' {
        ConvertTo-MFCommentText -Text "one`r`ntwo`nthree" | Should -BeExactly 'one two three'
    }

    It 'Still reads as the value did' {
        ConvertTo-MFCommentText -Text "release/1.0$close" | Should -BeExactly 'release/1.0# >'
    }

    It 'Gives an empty string for nothing, and text for anything else' {
        ConvertTo-MFCommentText -Text $null | Should -BeExactly ''
        ConvertTo-MFCommentText -Text 42 | Should -BeExactly '42'
    }
}
