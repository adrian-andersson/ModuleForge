[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFProjectRoot.ps1'
        'Get-MFFolderItems.ps1'
        'Get-MFFunctionTerm.ps1'
        'Measure-MFFunctionSimilarity.ps1'
        'ConvertTo-MFJson.ps1'
    )
    $dependencies.ForEach{ . $_ }
    $project = Join-Path $TestDrive 'project'
    $files = @{
        'source/functions/Import-Workbook.ps1' = 'function Import-Workbook { <# .SYNOPSIS
            Reads a workbook #> param($File) $zip = [IO.Compression.ZipFile]::OpenRead($File); $zip.Entries | Where-Object Name -like "sheet*.xml" | ForEach-Object { Read-Sheet -Entry $_ -AsText } }'
        'source/private/Read-ExcelRow.ps1' = 'function Read-ExcelRow { <# .SYNOPSIS
            Reads a workbook''s rows #> param($Path) $archive = [IO.Compression.ZipFile]::OpenRead($Path); foreach($e in $archive.Entries | Where-Object Name -like "sheet*.xml"){ Read-Sheet -Entry $e -AsText } }'
        'source/private/Read-Sheet.ps1' = 'function Read-Sheet { param($Entry, [switch]$AsText) $Entry.Open() }'
        'source/private/Stop-Service2.ps1' = 'function Stop-Service2 { param($Id) Get-CimInstance -ClassName Win32_Service -Filter "ProcessId=$Id" | Stop-Service -Force }'
        'source/private/Read-Old.skip.ps1' = 'function Read-Old { param($Path) [IO.Compression.ZipFile]::OpenRead($Path).Entries | ForEach-Object { Read-Sheet -Entry $_ -AsText } }'
    }
    foreach($path in $files.Keys)
    {
        $full = Join-Path $project $path
        $null = New-Item -ItemType Directory -Path (Split-Path -Path $full -Parent) -Force
        Set-Content -LiteralPath $full -Value $files[$path]
    }
    @{ moduleName = 'Thing' } | Export-Clixml -LiteralPath (Join-Path $project 'moduleForgeConfig.xml')
}

Describe 'Find-MFSimilarFunction' {
    It 'Should find the function that does the same, with its verb, where it is, and how alike they are' {
        $found = @(Find-MFSimilarFunction -Name Read-ExcelRow -ModulePath $project)
        $found.Count | Should -Be 1
        $found[0].Verb | Should -Be 'Import'
        $found[0].Function | Should -Be 'Import-Workbook'
        $found[0].Source | Should -Be 'Public'
        $found[0].Similarity | Should -BeGreaterThan 50
        $found[0].Similarity | Should -BeOfType [int]
        $found[0].Shares | Should -Contain '-astext'
        $found[0].Summary | Should -Be 'Reads a workbook'
        $found[0].Path | Should -Be 'source/functions/Import-Workbook.ps1'
        $found[0].ComparedTo | Should -Be 'Read-ExcelRow'
    }
    It 'Should give a table with the verb, function, source and similarity' {
        $text = Find-MFSimilarFunction -Name Read-ExcelRow -ModulePath $project | Out-String -Width 120
        $text | Should -Match 'Verb\s+Function\s+Source\s+Similarity'
        $text | Should -Match 'Import\s+Import-Workbook\s+Public\s+\d+'
    }
    It 'Should return only what''s at or over the threshold, and no more than -First' {
        Find-MFSimilarFunction -Name Read-ExcelRow -ModulePath $project -Threshold 99 | Should -BeNullOrEmpty
        @(Find-MFSimilarFunction -Name Read-ExcelRow -ModulePath $project -Threshold 1 -First 1).Function | Should -Be 'Import-Workbook'
    }
    It 'Should compare from a subfolder, and match the name whatever its case' {
        (Find-MFSimilarFunction -Name read-excelrow -ModulePath (Join-Path $project 'source/private')).ComparedTo | Should -Be 'Read-ExcelRow'
    }
    It 'Should give one JSON array with a result for each function named, empty when nothing is alike' {
        $json = 'Read-ExcelRow', 'Stop-Service2' | Find-MFSimilarFunction -ModulePath $project -AsJson
        @($json).Count | Should -Be 1
        $read = $json | ConvertFrom-Json
        $read.Function | Should -Be @('Read-ExcelRow', 'Stop-Service2')
        $read[0].Similar[0].Function | Should -Be 'Import-Workbook'
        $read[0].Compared | Should -Be 3 -Because 'the build leaves out Read-Old.skip.ps1, and the function itself isn''t one'
        $read[1].Similar.Count | Should -Be 0
        $json | Should -Not -Match '"Similar": null'
    }
    It 'Should write an error for a function that isn''t there, and still compare the rest' {
        $found = @(Find-MFSimilarFunction -Name Get-Gone, Read-ExcelRow -ModulePath $project -ErrorAction SilentlyContinue -ErrorVariable problem)
        $found.Function | Should -Be 'Import-Workbook'
        "$($problem[0])" | Should -BeLike 'There''s no function named Get-Gone in *'
        { Find-MFSimilarFunction -Name Read-Old -ModulePath $project -ErrorAction Stop } | Should -Throw '*.skip.ps1 file*left out'
    }
    It 'Should give the fields its schema gives, which Get-MFVersion -Schema reports' {
        $properties = (Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath 'resource/schemas/Find-MFSimilarFunction.psd1')).Schema.items.properties
        $read = @(Find-MFSimilarFunction -Name Read-ExcelRow -ModulePath $project -AsJson | ConvertFrom-Json)[0]
        @($read.PSObject.Properties.Name | Sort-Object) | Should -Be @($properties.Keys | Sort-Object) -Because 'a change to the output''s fields needs its schema updated, and its Version raised'
        @($read.Similar[0].PSObject.Properties.Name | Sort-Object) | Should -Be @($properties.Similar.items.properties.Keys | Sort-Object)
    }
}