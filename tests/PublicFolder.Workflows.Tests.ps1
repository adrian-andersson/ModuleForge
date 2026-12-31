# NOTE: This lives in the dedicated /tests folder as what it checks is the workflow templates and project scripts
# (source/resource), and ModuleForge's own workflows, which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $pester = @(
        @{ Name = 'GitHub Pester template'; Path = Join-Path $projectRoot 'source/resource/github/workflows/pesterTest.yml' }
        @{ Name = 'Azure DevOps Pester template'; Path = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines/pesterTest.yml' }
        @{ Name = 'ModuleForge''s own Pester workflow'; Path = Join-Path $projectRoot '.github/workflows/pesterTest.yml' }
    )
    $lint = @(
        @{ Name = 'GitHub lint template'; Path = Join-Path $projectRoot 'source/resource/github/workflows/scriptAnalyzerLintReport.yml' }
        @{ Name = 'Azure DevOps lint template'; Path = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines/scriptAnalyzerLintReport.yml' }
        @{ Name = 'ModuleForge''s own lint workflow'; Path = Join-Path $projectRoot '.github/workflows/scriptAnalyzerLintReport.yml' }
    )
}

BeforeAll{
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent }
}

Describe 'The <Name>' -ForEach $pester {
    BeforeAll{ $text = Get-Content -Path $Path -Raw }

    It 'Should find tests and measure coverage in source/functions and source/public' {
        $text | Should -Match "'functions','public'"
        $text | Should -Match 'Run = @\{[\s\S]*Path = \$runPaths'
        $text | Should -Match '@\(\$functionsPaths\) \+ \$privatePath'
    }

    It 'Should only use the folders that exist, as a missing one would fail the step' {
        $text | Should -Match "'functions','public' \| ForEach-Object \{[^}]+\} \| Where-Object \{ test-path \`$_ \}"
    }

    It 'Should find tests beside classes, enums and validation attributes, only in the folders that exist' {
        $text.Contains("Where-Object { `$_.Name -in 'classes','enums','validationClasses' } | ForEach-Object { `$runPaths += `$_.FullName }") | Should -BeTrue
    }
}

Describe 'The <Name>' -ForEach $lint {
    BeforeAll{ $text = Get-Content -Path $Path -Raw }

    It 'Should lint source/functions, source/public and source/private, where they exist' {
        $text | Should -Match "'functions','public','private' \| ForEach-Object \{[^}]+\} \| Where-Object \{ test-path \`$_ \}"
    }

    It 'Should not list the current folder when none of them exist' {
        $text | Should -Match '\$sourceFiles = if\(\$sourcePath\)\{'
    }
}

Describe 'Invoke-MFPester.ps1 with exported functions in source/public' {
    BeforeAll{
        $script = Join-Path $projectRoot 'source/resource/scripts/Invoke-MFPester.ps1'
        $project = Join-Path $TestDrive 'project'
        $null = New-Item -ItemType Directory -Path (Join-Path $project 'source/public') -Force
        $null = New-Item -ItemType File -Path (Join-Path $project 'moduleForgeConfig.xml')
        'function Get-Thing { 1 }' | Set-Content (Join-Path $project 'source/public/Get-Thing.ps1')
        "Describe 'Get-Thing' { It 'Should run' { 1 | Should -Be 1 } }" | Set-Content (Join-Path $project 'source/public/Get-Thing.Tests.ps1')
        $null = New-Item -ItemType Directory -Path (Join-Path $project 'scripts') -Force
        Copy-Item $script (Join-Path $project 'scripts/Invoke-MFPester.ps1')
    }

    It 'Should find and run the tests there, with no source/functions folder' {
        $run = "`$r = & '$(Join-Path $project 'scripts/Invoke-MFPester.ps1')' -SkipCodeCoverage 6>`$null; '{0}|{1}' -f `$r.PassedCount, `$r.FailedCount"
        $result = (pwsh -NoProfile -Command $run | Select-Object -Last 1) -split '\|'
        [int]$result[0] | Should -Be 1
        [int]$result[1] | Should -Be 0
    }
}

Describe 'Invoke-MFPester.ps1 -AsJson' {
    BeforeAll{
        $script = Join-Path $projectRoot 'source/resource/scripts/Invoke-MFPester.ps1'
        $project = Join-Path $TestDrive 'jsonProject'
        $null = New-Item -ItemType Directory -Path (Join-Path $project 'source/public') -Force
        $null = New-Item -ItemType File -Path (Join-Path $project 'moduleForgeConfig.xml')
        'function Get-Thing { 1 }' | Set-Content (Join-Path $project 'source/public/Get-Thing.ps1')
        @(
            "Describe 'Get-Thing' {"
            "    It 'Should pass' { 1 | Should -Be 1 }"
            "    It 'Should fail' { 1 | Should -Be 2 }"
            "    It 'Should skip' -Skip { 1 | Should -Be 1 }"
            "}"
        ) | Set-Content (Join-Path $project 'source/public/Get-Thing.Tests.ps1')
        $null = New-Item -ItemType Directory -Path (Join-Path $project 'scripts') -Force
        Copy-Item $script (Join-Path $project 'scripts/Invoke-MFPester.ps1')
        $run = "& '$(Join-Path $project 'scripts/Invoke-MFPester.ps1')' -SkipCodeCoverage -AsJson"
        $output = pwsh -NoProfile -Command $run 6>$null
        $json = $output -join "`n"
    }

    It 'Should write only JSON, which reads back' {
        $json.Trim().StartsWith('{') | Should -BeTrue
        { $json | ConvertFrom-Json } | Should -Not -Throw
    }

    It 'Should escape characters outside ASCII, so any console code page carries them' {
        $json.Contains("$([char]92)u203a") | Should -BeTrue
    }

    It 'Should give the counts and the result' {
        $summary = $json | ConvertFrom-Json
        $summary.Result | Should -Be 'Failed'
        $summary.Passed | Should -Be 1
        $summary.Failed | Should -Be 1
        $summary.Skipped | Should -Be 1
        $summary.FailedContainers | Should -Be 0
    }

    It 'Should name each failed test, its file from the project root, and the first line of its error' {
        $summary = $json | ConvertFrom-Json
        @($summary.FailedTests).Count | Should -Be 1
        $summary.FailedTests[0].Name | Should -Be "Get-Thing $([char]0x203A) Should fail"
        $summary.FailedTests[0].File | Should -Be 'source/public/Get-Thing.Tests.ps1'
        $summary.FailedTests[0].Error | Should -BeLike '*Expected 2*'
        $summary.SkippedTests[0].Name | Should -Be "Get-Thing $([char]0x203A) Should skip"
    }
}

Describe 'Invoke-MFPester.ps1 coverage for each file' {
    BeforeAll{
        $script = Join-Path $projectRoot 'source/resource/scripts/Invoke-MFPester.ps1'
        #Get-Thing fully covered, Get-Half half, Get-Unused never run, and Data with no commands at all
        $newCoverageProject = {
            param([string]$Name, [hashtable]$Config)
            $project = Join-Path $TestDrive $Name
            $null = New-Item -ItemType Directory -Path (Join-Path $project 'source/public'), (Join-Path $project 'source/private'), (Join-Path $project 'scripts') -Force
            if($Config){ [PSCustomObject]$Config | Export-Clixml (Join-Path $project 'moduleForgeConfig.xml') }else{ $null = New-Item -ItemType File -Path (Join-Path $project 'moduleForgeConfig.xml') }
            'function Get-Thing { 1 }' | Set-Content (Join-Path $project 'source/public/Get-Thing.ps1')
            'function Get-Half { param($Two) if($Two){ 2 }else{ 1 } }' | Set-Content (Join-Path $project 'source/public/Get-Half.ps1')
            'function Get-Unused { 3 }' | Set-Content (Join-Path $project 'source/private/Get-Unused.ps1')
            '#Only a comment, so nothing to measure' | Set-Content (Join-Path $project 'source/private/Data.ps1')
            @(
                "BeforeAll{ . (Join-Path `$PSScriptRoot 'Get-Thing.ps1'); . (Join-Path `$PSScriptRoot 'Get-Half.ps1') }"
                "Describe 'Things' { It 'Should run' { Get-Thing | Should -Be 1; Get-Half | Should -Be 1 } }"
            ) | Set-Content (Join-Path $project 'source/public/Get-Thing.Tests.ps1')
            Copy-Item $script (Join-Path $project 'scripts/Invoke-MFPester.ps1')
            (pwsh -NoProfile -Command "& '$(Join-Path $project 'scripts/Invoke-MFPester.ps1')' -AsJson" 6>$null) -join "`n" | ConvertFrom-Json
        }
        $defaults = & $newCoverageProject 'coverageDefaults'
    }

    It 'Should give each file''s coverage, least covered first, and the three least covered' {
        $defaults.FileCoverage.Files.File | Should -Be @('source/private/Get-Unused.ps1', 'source/public/Get-Half.ps1', 'source/public/Get-Thing.ps1')
        $defaults.FileCoverage.Files.Percent | Should -Be @(0, 66.7, 100)
        $defaults.FileCoverage.LeastCovered.File | Should -Be @('source/private/Get-Unused.ps1', 'source/public/Get-Half.ps1', 'source/public/Get-Thing.ps1')
    }

    It 'Should never round coverage up to 100%, in total, for a file or on average' {
        $line = [regex]::Match((Get-Content -LiteralPath $script -Raw), '(?m)^\s*\$roundPercent = .*$').Value
        . ([scriptblock]::Create($line))
        & $roundPercent 99.96 | Should -Be 99.9
        & $roundPercent 100 | Should -Be 100
        & $roundPercent 84.64 | Should -Be 84.6
        [regex]::Matches((Get-Content -LiteralPath $script -Raw), '\[math\]::Round\([^)]*(Percent|\.Hit)').Count | Should -Be 1 -Because 'only that line rounds a percentage'
    }

    It 'Should give the average, the files below the target, and those at 0%' {
        $defaults.FileCoverage.Average | Should -Be 55.6
        $defaults.FileCoverage.BelowTarget | Should -Be 2
        $defaults.FileCoverage.ZeroCoverage | Should -Be 'source/private/Get-Unused.ps1'
    }

    It 'Should list a file with nothing to measure apart, and leave it out of every figure' {
        $defaults.FileCoverage.NothingToMeasure | Should -Be 'source/private/Data.ps1'
        $defaults.FileCoverage.Files.File | Should -Not -Contain 'source/private/Data.ps1'
    }

    It 'Should use 75 for both targets when the config doesn''t set them, or can''t be read' {
        $defaults.CoverageTarget | Should -Be 75
        $defaults.FileCoverage.Target | Should -Be 75
    }

    It 'Should use the targets the project sets' {
        $set = & $newCoverageProject 'coverageSet' @{ moduleName = 'Coverage'; coverageTarget = 85; fileCoverageTarget = 50 }
        $set.CoverageTarget | Should -Be 85
        $set.FileCoverage.Target | Should -Be 50
        $set.FileCoverage.BelowTarget | Should -Be 1
    }
}

Describe 'Invoke-MFPester.ps1 with tests beside classes, enums and validation attributes' {
    BeforeAll{
        $script = Join-Path $projectRoot 'source/resource/scripts/Invoke-MFPester.ps1'
        $project = Join-Path $TestDrive 'typesProject'
        $null = New-Item -ItemType File -Path (Join-Path $project 'moduleForgeConfig.xml') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $project 'source/functions') -Force
        'function Get-Thing { 1 }' | Set-Content (Join-Path $project 'source/functions/Get-Thing.ps1')
        #Enums named in another case, as a folder can be on Linux
        foreach($folder in 'classes','Enums','validationClasses')
        {
            $null = New-Item -ItemType Directory -Path (Join-Path $project "source/$folder") -Force
            "Describe '$folder' { It 'Should run' { 1 | Should -Be 1 } }" | Set-Content (Join-Path $project "source/$folder/Thing.Tests.ps1")
        }
        $null = New-Item -ItemType Directory -Path (Join-Path $project 'scripts') -Force
        Copy-Item $script (Join-Path $project 'scripts/Invoke-MFPester.ps1')
    }

    It 'Should find and run the tests in each of them' {
        $run = "`$r = & '$(Join-Path $project 'scripts/Invoke-MFPester.ps1')' -SkipCodeCoverage 6>`$null; '{0}|{1}' -f `$r.PassedCount, `$r.FailedCount"
        $result = (pwsh -NoProfile -Command $run | Select-Object -Last 1) -split '\|'
        [int]$result[0] | Should -Be 3
        [int]$result[1] | Should -Be 0
    }
}
