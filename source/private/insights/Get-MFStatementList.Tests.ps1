[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFCodeNumber.ps1')
    $read = {
        param([string]$Code)
        $tokens = $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseInput($Code, [ref]$tokens, [ref]$errors)
        @(Get-MFStatementList -Function ([PSCustomObject]@{ Name = 'Get-A'; Ast = $ast.EndBlock.Statements[0] }) -Id @{})
    }
}

Describe 'Get-MFStatementList' {
    It 'Should give each block''s statements together, in order, from begin, process and end' {
        $lists = & $read 'function Get-A { begin{ $one = 1 } process{ $two = 2; if($two){ Get-Three; Get-Four } } end{ Get-Five } }'
        $texts = @($lists | ForEach-Object { $_.Statements.Node.Extent.Text -join ' + ' })
        $texts | Should -Contain '$one = 1'
        $texts | Should -Contain '$two = 2 + if($two){ Get-Three; Get-Four }'
        $texts | Should -Contain 'Get-Three + Get-Four'
        $texts | Should -Contain 'Get-Five'
        $lists[0].Function.Name | Should -Be 'Get-A'
    }
    It 'Should leave out messages, so they don''t come between statements' {
        $lists = & $read 'function Get-A { Get-One; Write-Verbose "Here"; write-debug "There"; Get-Two }'
        $lists.Count | Should -Be 1
        $lists[0].Statements.Node.Extent.Text | Should -Be @('Get-One', 'Get-Two')
    }
    It 'Should give the size and names of each statement' {
        $statement = (& $read 'function Get-A { Get-Thing -Name $a }')[0].Statements[0]
        $statement.Size | Should -Be 5
        $statement.Names | Should -Be 2
        $statement.Number | Should -BeGreaterThan 0
    }
}