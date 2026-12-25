[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #The features and schemas, read before the tests are made, so each gets a test of its own
    $discoveryRoot = $PSScriptRoot
    while(!(test-path (join-path -path $discoveryRoot -childPath 'moduleForgeConfig.xml'))){ $discoveryRoot = split-path -path $discoveryRoot -parent }
    $resource = Join-Path $discoveryRoot 'source/resource'
    $featureList = Import-PowerShellDataFile -LiteralPath (Join-Path $resource 'features.psd1')
    $featureCases = @($featureList.Keys | Sort-Object | ForEach-Object { @{ Name = $_; Feature = $featureList[$_] } })
    $schemaCases = @(Get-ChildItem -LiteralPath (Join-Path $resource 'schemas') -Filter '*.psd1' | ForEach-Object { @{ Name = $_.BaseName; Path = $_.FullName } })
}

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $mockPsScriptRoot = $sourcePath

    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ConvertTo-MFJson.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Get-MFVersion'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A public function's parameters, and the values each takes from a ValidateSet, read from its file, not loaded
    $readFunction = {
        param([string]$Command)
        $file = @(Get-ChildItem -LiteralPath (Join-Path $sourcePath 'functions') -Recurse -Filter "$Command.ps1")[0]
        if(!$file){ return $null }
        $ast = [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
        $function = $ast.Find({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -and $args[0].Name -eq $Command }, $true)
        $parameters = @{}
        foreach($parameter in @($function.Body.ParamBlock.Parameters))
        {
            $set = $parameter.Attributes.Where({ $_.TypeName.Name -eq 'ValidateSet' }, 'First')[0]
            $parameters[$parameter.Name.VariablePath.UserPath] = @(if($set){ $set.PositionalArguments.Value })
        }
        $parameters
    }

    $version = Get-MFVersion
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFVersion' {
    It 'Should name ModuleForge, with no version when not run from the module' {
        $version.Name | Should -Be 'ModuleForge'
        $version.Version | Should -BeNullOrEmpty
    }
    It 'Should list the features, by name, in order' {
        $listed = (Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath 'resource/features.psd1')).Keys
        $version.Features | Should -Be @($listed | Sort-Object)
        $version.Features | Should -Contain 'TestScope.Affected'
    }
    It 'Should give each -AsJson output''s schema version' {
        $version.OutputSchemas.'Get-MFProject' | Should -BeOfType [int]
        @($version.OutputSchemas.PSObject.Properties.Name) | Should -Be @('Find-MFRepeatedCode', 'Find-MFSimilarFunction', 'Get-MFProject', 'Get-MFProjectTemplate', 'Get-MFVersion', 'Invoke-MFPreFlight', 'Test-MFCommitMessage')
    }
    It 'Should give JSON with -AsJson, in the shape its own schema gives' {
        $read = Get-MFVersion -AsJson | ConvertFrom-Json
        $read.Features | Should -Be $version.Features
        $read.OutputSchemas.'Invoke-MFPreFlight' | Should -Be $version.OutputSchemas.'Invoke-MFPreFlight'
        $own = (Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath 'resource/schemas/Get-MFVersion.psd1')).Schema
        @($read.PSObject.Properties.Name | Sort-Object) | Should -Be @($own.properties.Keys | Sort-Object)
    }
}

Describe 'Get-MFVersion -Schema' {
    It 'Should give a command''s schema in full' {
        $shape = Get-MFVersion -Schema Get-MFProject
        $shape.title | Should -Be 'Get-MFProject -AsJson'
        $shape.properties.Keys | Should -Contain 'Git'
    }
    It 'Should write it as JSON Schema with -AsJson, its own keywords first' {
        $json = Get-MFVersion -Schema Invoke-MFPreFlight -AsJson
        $read = $json | ConvertFrom-Json
        $read.title | Should -Be 'Invoke-MFPreFlight -AsJson'
        $read.items.properties.Status.enum | Should -Contain 'Findings'
        @($read.PSObject.Properties.Name)[0..3] | Should -Be @('$schema', 'title', 'description', 'type')
    }
    It 'Should give the same JSON each time' {
        Get-MFVersion -Schema Get-MFProject -AsJson | Should -Be (Get-MFVersion -Schema Get-MFProject -AsJson)
    }
    It 'Should throw for a command with no schema, naming those with one' {
        { Get-MFVersion -Schema Get-Thing } | Should -Throw '*No -AsJson schema for Get-Thing*Get-MFProject*'
    }
}

Describe 'Get-MFVersion features' {
    It '<Name> should name a command that exists, and what of it provides the feature' -ForEach $featureCases {
        $parameters = & $readFunction $Feature.Command
        $parameters | Should -Not -BeNullOrEmpty -Because "$($Feature.Command) should be a public function in source/functions"
        if($Feature.Parameter){ $parameters.Keys | Should -Contain $Feature.Parameter }
        if($Feature.Value){ $parameters[$Feature.Parameter] | Should -Contain $Feature.Value }
        if($Feature.Output)
        {
            $commandSchema = Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath "resource/schemas/$($Feature.Command).psd1")
            $commandSchema.Schema.properties.Keys | Should -Contain $Feature.Output
        }
    }
}

Describe 'Get-MFVersion schemas' {
    It '<Name> should have a version and a JSON Schema' -ForEach $schemaCases {
        $data = Import-PowerShellDataFile -LiteralPath $Path
        $data.Version | Should -BeOfType [int]
        $data.Version | Should -BeGreaterThan 0
        $data.Schema.'$schema' | Should -Be 'https://json-schema.org/draft/2020-12/schema'
        $data.Schema.title | Should -Be "$Name -AsJson"
    }
    It 'Should have a schema for every public function with -AsJson' {
        $withAsJson = @(Get-ChildItem -LiteralPath (Join-Path $sourcePath 'functions') -Recurse -Filter '*.ps1' |
            Where-Object { $_.Name -notlike '*.Tests.ps1' } |
            Where-Object { (& $readFunction $_.BaseName).Keys -contains 'AsJson' } |
            ForEach-Object { $_.BaseName } | Sort-Object)
        $withAsJson | Should -Be @($version.OutputSchemas.PSObject.Properties.Name | Sort-Object)
    }
}
