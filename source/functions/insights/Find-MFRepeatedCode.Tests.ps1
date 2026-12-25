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
        'Get-MFStatementList.ps1'
        'Measure-MFRepeatedBlock.ps1'
        'Get-MFAssignedVariable.ps1'
        'Get-MFBlockVariable.ps1'
        'Add-MFDefaultProperty.ps1'
        'ConvertTo-MFJson.ps1'
    )
    $dependencies.ForEach{ . $_ }
    $project = Join-Path $TestDrive 'project'
    $find = { param($A, $B) "`$$A = Get-ChildItem -LiteralPath `$$B -Filter '*.log' -File -Recurse |", "    Where-Object { `$_.Length -gt `$Limit -and `$_.Name -notlike 'a*' } | Sort-Object -Property Length" }
    $files = @{
        'functions/Get-Log' = @('function Get-Log {', 'param($Path, $Limit)') + (& $find 'logs' 'Path') + '$logs.Count', '}'
        'private/Read-Other' = @('function Read-Other {', 'param($Folder, $Limit)', 'if($Folder) {') + (& $find 'found' 'Folder') + '}', '$found', '}'
        'private/Get-Tiny' = 'function Get-Tiny { Get-Date }'
    }
    foreach($name in $files.Keys)
    {
        $full = Join-Path $project "source/$name.ps1"
        $null = New-Item -ItemType Directory -Path (Split-Path -Path $full -Parent) -Force
        Set-Content -LiteralPath $full -Value $files[$name]
    }
    @{ moduleName = 'Thing' } | Export-Clixml -LiteralPath (Join-Path $project 'moduleForgeConfig.xml')
}

Describe 'Find-MFRepeatedCode' {
    It 'Should give a block that''s in another function too, and what moving it out would need' {
        $found = @(Find-MFRepeatedCode -Name Get-Log -ModulePath $project)
        $found.Count | Should -Be 1
        $found[0].Function | Should -Be 'Get-Log'
        $found[0].Line | Should -Be 3
        $found[0].EndLine | Should -Be 4
        $found[0].Times | Should -Be 2
        $found[0].Also | Should -Be 'Read-Other'
        $found[0].Needs | Should -Be @('Limit', 'Path')
        $found[0].Gives | Should -Be 'logs'
        $found[0].Code | Should -Be '$logs = Get-ChildItem -LiteralPath $Path -Filter ''*.log'' -File -Recurse |' -Because 'it''s the first line'
    }
    It 'Should give every place it is, the function named first' {
        $places = (Find-MFRepeatedCode -Name Read-Other -ModulePath $project).Places
        $places.Function | Should -Be @('Read-Other', 'Get-Log')
        $places.Source | Should -Be @('Private', 'Public')
        $places.Path | Should -Be @('source/private/Read-Other.ps1', 'source/functions/Get-Log.ps1')
        $places.Line | Should -Be @(4, 3)
        $places.EndLine | Should -Be @(5, 4)
    }
    It 'Should give a table with the line, times, other functions and code' {
        Find-MFRepeatedCode -Name Get-Log -ModulePath $project | Out-String -Width 150 | Should -Match 'Line\s+Times\s+Also\s+Code'
    }
    It 'Should give one JSON array with a result for each function named, empty when it has none' {
        $json = 'Get-Log', 'Get-Tiny' | Find-MFRepeatedCode -ModulePath $project -AsJson
        @($json).Count | Should -Be 1
        $read = $json | ConvertFrom-Json
        $read.Function | Should -Be @('Get-Log', 'Get-Tiny')
        $read[0].Searched | Should -Be 3
        $read[0].Found | Should -Be 1
        $read[1].Repeats.Count | Should -Be 0
        $json | Should -Not -Match '"Repeats": null'
    }
    It 'Should write an error for a function that isn''t there, and still look in the rest' {
        $found = @(Find-MFRepeatedCode -Name Get-Gone, Get-Log -ModulePath $project -ErrorAction SilentlyContinue -ErrorVariable problem)
        $found.Function | Should -Be 'Get-Log'
        "$($problem[0])" | Should -BeLike 'There''s no function named Get-Gone *'
    }
    It 'Should give the fields its schema gives, which Get-MFVersion -Schema reports' {
        $properties = (Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath 'resource/schemas/Find-MFRepeatedCode.psd1')).Schema.items.properties
        $read = @(Find-MFRepeatedCode -Name Get-Log -ModulePath $project -AsJson | ConvertFrom-Json)[0]
        @($read.PSObject.Properties.Name | Sort-Object) | Should -Be @($properties.Keys | Sort-Object) -Because 'a change to the output''s fields needs its schema updated, and its Version raised'
        $repeat = $properties.Repeats.items.properties
        @($read.Repeats[0].PSObject.Properties.Name | Sort-Object) | Should -Be @($repeat.Keys | Sort-Object)
        @($read.Repeats[0].Places[0].PSObject.Properties.Name | Sort-Object) | Should -Be @($repeat.Places.items.properties.Keys | Sort-Object)
    }
}