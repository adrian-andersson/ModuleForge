# NOTE: This lives in the dedicated /tests folder as what it checks is the workflow and pipeline templates
# (source/resource), which are not discovered alongside functions.
# Under the Strict policy only the build tools come from PSGallery. These are the parts of it the workflows do themselves.
# What the scripts do is in Get-MFBuildRepository, Install-MFBuildDependencies, Get-MFRunnerModule and Invoke-MFBuildTest's tests.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $github = Join-Path $projectRoot 'source/resource/github/workflows'
    $azure = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines'
    $pesterRuns = @(
        @{ Name = 'GitHub'; Path = "$github/pesterTest.yml" }
        @{ Name = 'Azure DevOps'; Path = "$azure/pesterTest.yml" }
    )
    $buildTests = @(
        @{ Name = 'GitHub'; Path = "$github/buildTest.yml.example" }
        @{ Name = 'Azure DevOps'; Path = "$azure/buildTest.yml.example" }
    )
}

Describe 'The dependencies a Pester run loads, on <Name>' -ForEach $pesterRuns {
    BeforeAll{
        $text = (Get-Content -LiteralPath $Path -Raw) -replace '\r\n', "`n"
    }

    It 'saves and checks them, rather than install them' {
        [regex]::Matches($text, 'Install-MFBuildDependencies\.ps1 -ForTests -SavePath \$savePath').Count | Should -Be 1
        [regex]::Matches($text, 'Install-MFBuildDependencies\.ps1').Count | Should -Be 1
    }

    It 'imports from what was saved, ahead of anything else on the machine' {
        $first = $text.IndexOf('if($env:MF_DEPENDENCY_PATH){ $env:PSModulePath = "$($env:MF_DEPENDENCY_PATH)$([IO.Path]::PathSeparator)$($env:PSModulePath)" }')
        $first | Should -BeGreaterThan 0
        $text.IndexOf('Import-Module -Name $moduleName -RequiredVersion $moduleVersion') | Should -BeGreaterThan $first
    }
}

Describe 'A module that arrives during the Build Test workflow, on <Name>' -ForEach $buildTests {
    BeforeAll{
        $text = (Get-Content -LiteralPath $Path -Raw) -replace '\r\n', "`n"
        #From the list before the tests to the end of the step's checks, run with the scripts and Pester stood in for
        $match = [regex]::Match($text, '(?ms)^(?<indent> +)\$modulesBefore = if.*?^\k<indent>if\(\$arrived\)[^\n]*')
        $code = [scriptblock]::Create(($match.Value -replace '(?m)^ {6,10}'))
        $folder = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path (Join-Path $folder 'scripts') -Force
        Set-Content -LiteralPath (Join-Path $folder 'scripts/Get-MFBuildRepository.ps1') -Value '[PSCustomObject]@{ Policy = $env:MFTestPolicy }'
        Set-Content -LiteralPath (Join-Path $folder 'scripts/Get-MFRunnerModule.ps1') -Value 'param($Since) if($Since){ [PSCustomObject]@{ Problem = $env:MFTestProblem } }else{ [PSCustomObject]@{ Modules = @() } }'
        function New-PesterConfiguration { [PSCustomObject]@{ Run = @{}; Output = @{} } }
        function Invoke-Pester { param($Configuration) $null = $Configuration; [PSCustomObject]@{ FailedCount = 0; PassedCount = 1; TotalCount = 1; FailedContainersCount = 0; Result = 'Passed' } }
        $run = {
            param([string]$Policy, [string]$Problem)
            $env:MFTestPolicy = $Policy
            $env:MFTestProblem = $Problem
            Set-Content -LiteralPath $env:GITHUB_OUTPUT -Value ''
            Push-Location -LiteralPath $folder
            try{ @(& $code) + @(Get-Content -LiteralPath $env:GITHUB_OUTPUT) -join "`n" }finally{ Pop-Location }
        }
        $savedOutput = $env:GITHUB_OUTPUT
        $env:GITHUB_OUTPUT = Join-Path $folder 'output.txt'
        Mock Import-Module {}
    }
    AfterAll{
        $env:GITHUB_OUTPUT = $savedOutput
        $env:MFTestPolicy = $env:MFTestProblem = $null
    }

    It 'fails it under Strict, though every test passed, and reports it as failed' {
        { & $run 'Strict' 'Sneaky arrived' } | Should -Throw '*buildTest: Sneaky arrived'
        if($Name -eq 'GitHub'){ Get-Content -LiteralPath $env:GITHUB_OUTPUT | Should -Contain 'result=Failed' }
    }

    It 'passes under Strict when none did, and is not looked for under Default' {
        & $run 'Strict' '' | Should -Match '(result=|BUILDTEST_RESULT\])Passed'
        & $run 'Default' 'Sneaky arrived' | Should -Match '(result=|BUILDTEST_RESULT\])Passed'
    }
}
