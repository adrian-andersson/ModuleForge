[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFSearchWord.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFFunctionParameter.ps1')
    $file = Join-Path $TestDrive 'Get-ReportLine.ps1'
    Set-Content -LiteralPath $file -Value @"
function Get-ReportLine
{
    <#
        .SYNOPSIS
            Reads the lines of a report.
        .DESCRIPTION
            Splitting each report by day.
    #>
    param([string]`$Path)
    `$unlikelyName = Get-Content -LiteralPath `$Path
    `$other = Get-Content -LiteralPath 'Cached reports'
    [Math]::Max(`$unlikelyName.Length, 1)
    `$other.Trim()
    Get-Helper
}
"@
    $read = Get-MFFunctionTerm -Path $file -Source Private
}

Describe 'Get-MFFunctionTerm' {
    It 'Should give the function, where it is, its summary and what it calls' {
        $read.Name | Should -Be 'Get-ReportLine'
        $read.Source | Should -Be 'Private'
        $read.Path | Should -Be $file
        $read.Summary | Should -Be 'Reads the lines of a report.'
        $read.Calls | Sort-Object | Should -Be @('Get-Content', 'Get-Helper')
    }
    It 'Should count its commands, parameters, members and types' {
        $read.Terms['command:get-content'] | Should -Be 2
        $read.Terms['parameter:-literalpath'] | Should -Be 2
        $read.Terms['member:.max'] | Should -Be 1
        $read.Terms['member:.trim'] | Should -Be 1
        $read.Terms['type:[math]'] | Should -Be 1
    }
    It 'Should read the words of its strings, noun and help, without endings or common words' {
        $read.Terms['text:cach'] | Should -Be 1
        $read.Terms['text:report'] | Should -Be 1
        $read.Terms['help:report'] | Should -Be 3 -Because 'the noun, the synopsis and the description each have it'
        $read.Terms.Keys | Should -Not -Contain 'help:the'
    }
    It 'Should give the line it starts on, and its parameters' {
        $read.Line | Should -Be 1
        $read.Parameters | Should -Be '-Path <string>'
        $second = Join-Path $TestDrive 'Second.ps1'
        Set-Content -LiteralPath $second -Value '#A comment', '', 'function Get-Second { Get-Date }'
        (Get-MFFunctionTerm -Path $second -Source Public).Line | Should -Be 3
    }
    It 'Should weigh words in the name and synopsis over the description, for searching' {
        $read.Words['get'] | Should -Be 3 -Because 'the verb is searched, though it isn''t compared'
        $read.Words['lin'] | Should -Be 6 -Because 'the name and synopsis both have it'
        $read.Words['day'] | Should -Be 1 -Because 'only the description has it'
        $read.Words.Keys | Should -Not -Contain 'cach' -Because 'the words of its strings aren''t searched'
    }
    It 'Should read the structure of the code only with -PieceId, numbering it across files' {
        $read.Pieces.Count | Should -Be 0
        . (Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFFunctionPiece.ps1')
        $ids = @{}
        $first = Get-MFFunctionTerm -Path $file -Source Private -PieceId $ids
        $first.Pieces.Count | Should -BeGreaterThan 0
        $count = $ids.Count
        $again = Get-MFFunctionTerm -Path $file -Source Private -PieceId $ids
        $again.Pieces.SetEquals($first.Pieces) | Should -BeTrue
        $ids.Count | Should -Be $count
    }
    It 'Should leave out variable names' {
        $read.Terms.Keys | Where-Object { $_ -match 'unlikely' } | Should -BeNullOrEmpty
    }
    It 'Should read every function in a file, and none from a class' {
        $many = Join-Path $TestDrive 'Many.ps1'
        Set-Content -LiteralPath $many -Value 'function Get-A { Get-Date }; function Get-B { Get-Process }; class C { [string] Get() { return "x" } }'
        (Get-MFFunctionTerm -Path $many -Source Public).Name | Should -Be @('Get-A', 'Get-B')
    }
}