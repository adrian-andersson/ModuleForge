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
        'Get-MFSearchWord.ps1'
        'Get-MFFunctionParameter.ps1'
        'Measure-MFFunctionSimilarity.ps1'
        'Measure-MFFunctionMatch.ps1'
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
    $files['source/private/Find-PageById.ps1'] = '#Reads the index
        function Find-PageById { <# .SYNOPSIS
            Gives the page with an id #> param([Parameter(Mandatory)][string]$Id, [int]$First) if($First){ Find-PageById -Id $First } }'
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
        $read[0].Compared | Should -Be 4 -Because 'the build leaves out Read-Old.skip.ps1, and the function itself isn''t one'
        $read[1].Similar.Count | Should -Be 0
        $json | Should -Not -Match '"Similar": null'
    }
    It 'Should write an error for a function that isn''t there, and still compare the rest' {
        $found = @(Find-MFSimilarFunction -Name Get-Gone, Read-ExcelRow -ModulePath $project -ErrorAction SilentlyContinue -ErrorVariable problem)
        $found.Function | Should -Be 'Import-Workbook'
        "$($problem[0])" | Should -BeLike 'There''s no function named Get-Gone in *'
        { Find-MFSimilarFunction -Name Read-Old -ModulePath $project -ErrorAction Stop } | Should -Throw '*.skip.ps1 file*left out'
    }
    It 'Should give what helps decide whether to call it: its parameters, how many call it, and its line' {
        $found = Find-MFSimilarFunction -Name Read-ExcelRow -ModulePath $project
        $found.Parameters | Should -Be '-File'
        $found.CalledBy | Should -Be 0
        $found.Line | Should -Be 1
    }
    It 'Should give the fields its schema gives, which Get-MFVersion -Schema reports, for <Use>' -ForEach @(
        @{ Use = '-Name'; Index = 0; Search = @{ Name = 'Read-ExcelRow' }; List = 'Similar' }
        @{ Use = '-Text'; Index = 1; Search = @{ Text = 'read a workbook' }; List = 'Found' }
    ) {
        $properties = (Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath 'resource/schemas/Find-MFSimilarFunction.psd1')).Schema.items.anyOf[$Index].properties
        $read = @(Find-MFSimilarFunction @Search -ModulePath $project -AsJson | ConvertFrom-Json)[0]
        @($read.PSObject.Properties.Name | Sort-Object) | Should -Be @($properties.Keys | Sort-Object) -Because 'a change to the output''s fields needs its schema updated, and its Version raised'
        @($read.$List[0].PSObject.Properties.Name | Sort-Object) | Should -Be @($properties.$List.items.properties.Keys | Sort-Object)
    }
}

Describe 'Find-MFSimilarFunction -Text' {
    It 'Should find public and private functions by what they do, the best match first' {
        $found = @(Find-MFSimilarFunction -Text 'read the rows of a workbook' -ModulePath $project)
        $found.Function | Should -Be @('Read-ExcelRow', 'Import-Workbook', 'Read-Sheet') -Because 'the build leaves out Read-Old.skip.ps1'
        $found.Source | Should -Be @('Private', 'Public', 'Private')
        $found[0].Text | Should -Be 'read the rows of a workbook'
        $found[0].Summary | Should -Be 'Reads a workbook''s rows'
        $found[0].Matched | Should -Be @('read', 'rows', 'workbook')
        $found[0].Path | Should -Be 'source/private/Read-ExcelRow.ps1'
    }
    It 'Should match a short word, and give the line, the parameters and no call it makes to itself' {
        $found = @(Find-MFSimilarFunction -Text 'by its id' -ModulePath $project)
        $found.Function | Should -Be 'Find-PageById'
        $found[0].Line | Should -Be 2
        $found[0].Parameters | Should -Be @('-Id <string> (mandatory)', '-First <int>')
        $found[0].CalledBy | Should -Be 0
    }
    It 'Should count the functions that call it' {
        (Find-MFSimilarFunction -Text 'sheet' -ModulePath $project).CalledBy | Should -Be 2
    }
    It 'Should give a table with the function, source, callers and summary, and no more than -First' {
        $text = Find-MFSimilarFunction -Text 'read a workbook' -First 1 -ModulePath $project | Out-String -Width 120
        $text | Should -Match 'Function\s+Source\s+CalledBy\s+Summary'
        @($text.Trim() -split '\r?\n').Count | Should -Be 3
    }
    It 'Should warn when nothing matches, and suggest other words' {
        Find-MFSimilarFunction -Text 'mask credentials' -ModulePath $project -WarningVariable warned -WarningAction SilentlyContinue | Should -BeNullOrEmpty
        "$warned" | Should -BeLike 'Nothing found for ''mask credentials''*Try other words*'
        Find-MFSimilarFunction -Text 'the of it' -ModulePath $project -WarningVariable common -WarningAction SilentlyContinue | Should -BeNullOrEmpty
        "$common" | Should -BeLike '*too common to search for*'
    }
    It 'Should give one JSON array with a result for each wording, the hint in it rather than as a warning' {
        $json = Find-MFSimilarFunction -Text 'mask credentials', 'mask a workbook' -ModulePath $project -AsJson -WarningVariable warned
        $warned | Should -BeNullOrEmpty -Because 'a warning would mix with the JSON when another process reads it'
        $read = $json | ConvertFrom-Json
        $read.Text | Should -Be @('mask credentials', 'mask a workbook')
        $read[0].Searched | Should -Be 5
        $read[0].Found.Count | Should -Be 0
        $read[0].Unmatched | Should -Be @('mask', 'credentials')
        $read[0].Hint | Should -BeLike '*Try other words*'
        $read[1].Found.Count | Should -Be 2
        $read[1].Unmatched | Should -Be 'mask'
        $read[1].Hint | Should -Be ''
    }
    It 'Should not be used with -Name or -Threshold' {
        { Find-MFSimilarFunction -Text 'read' -Name Read-Sheet -ModulePath $project } | Should -Throw '*Parameter set*'
        { Find-MFSimilarFunction -Text 'read' -Threshold 10 -ModulePath $project } | Should -Throw '*Parameter set*'
    }
}