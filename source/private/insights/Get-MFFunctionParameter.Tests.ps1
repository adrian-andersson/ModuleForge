[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $read = {
        param([string]$Code)
        $tokens = $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseInput($Code, [ref]$tokens, [ref]$errors)
        Get-MFFunctionParameter -Function $ast.EndBlock.Statements[0]
    }
}

Describe 'Get-MFFunctionParameter' {
    It 'Should give each parameter with its type, and whether it''s mandatory' {
        & $read 'function Get-A { param([Parameter(Mandatory)][string]$Text, [ValidateRange(1, 9)][int]$MaxLength = 5, [string[]]$Name, [switch]$Force, $Any) }' |
            Should -Be @('-Text <string> (mandatory)', '-MaxLength <int>', '-Name <string[]>', '-Force <switch>', '-Any')
    }
    It 'Should read Mandatory given a value' {
        & $read 'function Get-A { param([Parameter(Mandatory = $true)]$Yes, [Parameter(Mandatory = $false)]$No) }' | Should -Be @('-Yes (mandatory)', '-No')
    }
    It 'Should name the set a parameter is only mandatory in' {
        & $read 'function Get-A { param([Parameter(Mandatory, ParameterSetName = ''Path'')][string]$Path, [Parameter(Mandatory, ParameterSetName = "A")][Parameter(Mandatory, ParameterSetName = "B")]$Both) }' |
            Should -Be @('-Path <string> (mandatory in the Path set)', '-Both (mandatory in the A and B sets)')
    }
    It 'Should leave out a parameter marked DontShow' {
        & $read 'function Get-A { param($Path, [Parameter(DontShow)]$ConfigFile) }' | Should -Be '-Path'
    }
    It 'Should read parameters after the function''s name, and give nothing when there are none' {
        & $read 'function Get-A([int]$Count) { $Count }' | Should -Be '-Count <int>'
        & $read 'function Get-A { Get-Date }' | Should -BeNullOrEmpty
    }
}