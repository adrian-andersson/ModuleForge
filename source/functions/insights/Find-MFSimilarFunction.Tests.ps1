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
        'Get-MFSourceFunction.ps1'
        'Select-MFSourceFunction.ps1'
        'Get-MFCodeNumber.ps1'
        'Add-MFDefaultProperty.ps1'
        'Get-MFFunctionTerm.ps1'
        'Get-MFSearchWord.ps1'
        'Get-MFFunctionParameter.ps1'
        'Get-MFFunctionPiece.ps1'
        'Measure-MFFunctionOverlap.ps1'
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
    It 'Should give a table with the function, source, similarity and how much is covered' {
        $text = Find-MFSimilarFunction -Name Read-ExcelRow -ModulePath $project | Out-String -Width 120
        $text | Should -Match 'Function\s+Source\s+Similarity\s+Covered'
        $text | Should -Match 'Import-Workbook\s+Public\s+\d+'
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
        "$($problem[0])" | Should -BeLike 'There''s no function named Get-Gone *'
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
        @{ Use = '-Text'; Index = 2; Search = @{ Text = 'read a workbook' }; List = 'Found' }
    ) {
        $properties = (Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath 'resource/schemas/Find-MFSimilarFunction.psd1')).Schema.items.anyOf[$Index].properties
        $read = @(Find-MFSimilarFunction @Search -ModulePath $project -AsJson | ConvertFrom-Json)[0]
        @($read.PSObject.Properties.Name | Sort-Object) | Should -Be @($properties.Keys | Sort-Object) -Because 'a change to the output''s fields needs its schema updated, and its Version raised'
        @($read.$List[0].PSObject.Properties.Name | Sort-Object) | Should -Be @($properties.$List.items.properties.Keys | Sort-Object)
    }
}

Describe 'Find-MFSimilarFunction''s comparison of code' {
    BeforeAll{
        #The same lines of code, enough to compare, with what's named as given
        $lines = {
            param([string]$A, [string]$B, [string]$Value)
            "`$$A = @(Get-ChildItem -LiteralPath `$Path -Filter '$Value' -File -Recurse | Where-Object { `$_.Length -gt 10 -and `$_.Name -notlike '$Value*' })"
            "if(`$$A.Count -lt 1){ throw 'No $Value in the folder' }"
            "`$$B = foreach(`$item in `$$A){ [PSCustomObject]@{ Name = `$item.BaseName; Size = [Math]::Round(`$item.Length / 1kb, 1); Hash = (Get-FileHash -LiteralPath `$item.FullName).Hash } }"
            "`$$B | Sort-Object -Property Size -Descending | Select-Object -First 10"
        }
        #More code, that isn't like it, to make a function bigger
        $more = 1..6 | ForEach-Object { "Write-Report$_ -Title (`$Name.Trim().ToUpper() + '$_') -Width (`$Width * $_) | Out-File -FilePath `$Log -Append -Encoding utf8" }
        $codeProject = Join-Path $TestDrive 'code'
        $code = @{
            'functions/Get-LargeFile' = (& $lines 'files' 'found' '*.log')
            'private/Read-Renamed' = (& $lines 'logs' 'rows' '*.txt')
            'functions/Publish-Everything' = $more[0..2] + (& $lines 'all' 'list' '*.csv') + $more[3..5]
            'private/Send-Unrelated' = @(
                '$body = @{ text = $Message; at = [datetime]::UtcNow.ToString(''o'') } | ConvertTo-Json -Depth 3'
                'do{ $tries += 1; try{ $answer = Invoke-RestMethod -Uri $Address -Method Post -Body $body -TimeoutSec 5; break }catch{ Start-Sleep -Seconds ($tries * 2) } }while($tries -le 3)'
                'switch($answer.status){ ''queued'' { Write-Information -MessageData $answer.id -InformationAction Continue } default { Write-Warning ''Not sent'' } }'
                '[Environment]::SetEnvironmentVariable(''LastSent'', $answer.id, ''User'')'
                'while($queue.Count){ $next = $queue.Dequeue(); Send-MailMessage -To $next.Address -Subject $Message -SmtpServer $server }'
            )
            'private/Test-Tiny' = 'Test-Path -LiteralPath $Path'
            'private/Invoke-Caller' = (& $lines 'x' 'y' '*.md') + 'Get-LargeFile -Path $Path; Read-Renamed -Path $Path; Publish-Everything -Path $Path'
        }
        foreach($item in $code.Keys)
        {
            $path = Join-Path $codeProject "source/$item.ps1"
            $null = New-Item -ItemType Directory -Path (Split-Path -Path $path -Parent) -Force
            Set-Content -LiteralPath $path -Value "function $(Split-Path -Path $item -Leaf) {", 'param($Path)', $code[$item], '}'
        }
        @{ moduleName = 'Code' } | Export-Clixml -LiteralPath (Join-Path $codeProject 'moduleForgeConfig.xml')
    }
    It 'Should give a renamed copy as all alike, and a function inside a bigger one as mostly covered' {
        $found = @(Find-MFSimilarFunction -Name Get-LargeFile -ModulePath $codeProject)
        $found.Function | Should -Be @('Read-Renamed', 'Publish-Everything') -Because 'the one that calls it already shares its code'
        $found[0].Alike | Should -Be 100
        $found[0].Covered | Should -Be 100
        $found[1].Covered | Should -BeGreaterThan 80
        $found[1].Alike | Should -BeLessThan $found[1].Covered
    }
    It 'Should return a function for what it covers when what they call and say isn''t alike enough' {
        $found = Find-MFSimilarFunction -Name Get-LargeFile -Threshold 100 -ModulePath $codeProject | Where-Object Function -EQ 'Publish-Everything'
        $found.Similarity | Should -BeLessThan 100
        Find-MFSimilarFunction -Name Get-LargeFile -Threshold 100 -CoveredThreshold 100 -ModulePath $codeProject | Where-Object Function -EQ 'Publish-Everything' | Should -BeNullOrEmpty
    }
    It 'Should leave how alike the code is empty when one is too small' {
        $all = Find-MFSimilarFunction -Name Read-Renamed -Threshold 1 -First 100 -ModulePath $codeProject -AsJson | ConvertFrom-Json
        ($all.Similar | Where-Object Function -EQ 'Test-Tiny').Covered | Should -BeNullOrEmpty
        $all.CoveredThreshold | Should -Be 50
    }
    It 'Should not return two unrelated functions, each big enough to compare' {
        Find-MFSimilarFunction -Name Send-Unrelated -ModulePath $codeProject | Should -BeNullOrEmpty
        $pairs = @(Find-MFSimilarFunction -All -CoveredThreshold 1 -ModulePath $codeProject | Where-Object { 'Send-Unrelated' -in $_.Function, $_.Other })
        $pairs | Where-Object Covered -GT 25 | Should -BeNullOrEmpty
    }
    It 'Should list each pair in the module once with -All, the smaller first, without callers' {
        $pairs = @(Find-MFSimilarFunction -All -ModulePath $codeProject)
        $pairs.Count | Should -Be 3 -Because 'Send-Unrelated is big enough to compare, and is like none of them'
        $pairs[0].Covered | Should -Be 100
        @($pairs[0].Function, $pairs[0].Other) | Sort-Object | Should -Be @('Get-LargeFile', 'Read-Renamed')
        $pairs[1..2].Other | Should -Be @('Publish-Everything', 'Publish-Everything')
        $pairs[1].OtherSource | Should -Be 'Public'
        $pairs[1].OtherPath | Should -Be 'source/functions/Publish-Everything.ps1'
        $pairs[1].Line | Should -Be 1
        @(Find-MFSimilarFunction -All -First 1 -ModulePath $codeProject).Count | Should -Be 1
        $pairs | Out-String -Width 120 | Should -Match 'Function\s+Other\s+Alike\s+Covered'
    }
    It 'Should give one JSON result with -All, with how many were compared, and no pairs as an empty list' {
        $read = @(Find-MFSimilarFunction -All -ModulePath $codeProject -AsJson | ConvertFrom-Json)
        $read.Count | Should -Be 1
        $read[0].Compared | Should -Be 5
        $read[0].TooSmall | Should -Be 1
        $read[0].Pairs.Count | Should -Be 3
        $none = @(Find-MFSimilarFunction -All -ModulePath $project -AsJson | ConvertFrom-Json)
        $none[0].Pairs.Count | Should -Be 0
        $properties = (Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath 'resource/schemas/Find-MFSimilarFunction.psd1')).Schema.items.anyOf[1].properties
        @($read[0].PSObject.Properties.Name | Sort-Object) | Should -Be @($properties.Keys | Sort-Object)
        @($read[0].Pairs[0].PSObject.Properties.Name | Sort-Object) | Should -Be @($properties.Pairs.items.properties.Keys | Sort-Object)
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