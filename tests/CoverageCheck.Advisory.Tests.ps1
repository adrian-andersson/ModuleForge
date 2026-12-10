# NOTE: This lives in the dedicated /tests folder as what it checks is the Pester pipeline templates
# (source/resource), and ModuleForge's own copy, which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $pipelines = @(
        @{ Name = 'GitHub template'; Path = Join-Path $projectRoot 'source/resource/github/workflows/pesterTest.yml'; Job = 'codeCoverageCheck:'; Setting = 'continue-on-error: true' }
        @{ Name = 'ModuleForge''s own workflow'; Path = Join-Path $projectRoot '.github/workflows/pesterTest.yml'; Job = 'codeCoverageCheck:'; Setting = 'continue-on-error: true' }
        @{ Name = 'Azure DevOps template'; Path = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines/pesterTest.yml'; Job = '- job: CheckCodeCoverage'; Setting = 'continueOnError: true' }
    )
}

#Coverage is advisory on purpose: the check stays, so a project can make it a hard gate by deleting one line
Describe 'The coverage check in the <Name>' -ForEach $pipelines {
    BeforeAll{
        $lines = (Get-Content -Path $Path -Raw) -split '\r?\n'
        $job = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq $Job })
        $setting = [array]::FindIndex($lines, $job, [Predicate[string]]{ param($l) $l.Trim() -eq $Setting })
        $nextJob = [array]::FindIndex($lines, $job + 1, [Predicate[string]]{ param($l) $l -match '^  [-\w]' -and !$l.StartsWith('   ') })
    }

    It 'is advisory, continuing on error' {
        $job | Should -BeGreaterThan -1
        $setting | Should -BeGreaterThan $job
        if($nextJob -gt -1){ $setting | Should -BeLessThan $nextJob }
    }

    It 'says how to make coverage block a merge, just above that setting' {
        ($lines[($setting - 2)..($setting - 1)] -join ' ').Contains('To make coverage block a merge') | Should -BeTrue
    }
}
