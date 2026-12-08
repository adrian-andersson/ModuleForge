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
