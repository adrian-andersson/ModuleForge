[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @('Get-MFFolderItems.ps1')
    $dependencies.ForEach{ . $_ }
    $root = Join-Path $TestDrive 'project'
    $files = @{
        'functions/reports/Get-Report.ps1' = '#A comment', '', 'function Get-Report { function Get-Inner { 1 }; Get-Inner }'
        'private/Two.ps1' = 'function Get-A { Get-Date }; function Get-B { Get-Process }; class C { [string] Get() { return "x" } }'
        'private/Read-Old.skip.ps1' = 'function Read-Old { }'
        'private/Get-A.Tests.ps1' = 'function Get-Mocked { }'
    }
    foreach($path in $files.Keys)
    {
        $full = Join-Path $root "source/$path"
        $null = New-Item -ItemType Directory -Path (Split-Path -Path $full -Parent) -Force
        Set-Content -LiteralPath $full -Value $files[$path]
    }
    $read = @(Get-MFSourceFunction -Root $root)
}

Describe 'Get-MFSourceFunction' {
    It 'Should read each public and private function the build would, but not a class''s methods or a function in another' {
        $read.Name | Should -Be @('Get-Report', 'Get-A', 'Get-B')
        $read.Source | Should -Be @('Public', 'Private', 'Private')
    }
    It 'Should say where each is, from the project''s root and in full' {
        $read[0].File | Should -Be 'source/functions/reports/Get-Report.ps1'
        $read[0].Path | Should -Exist
        $read[0].Line | Should -Be 3
        $read[0].Ast.Name | Should -Be 'Get-Report'
    }
}