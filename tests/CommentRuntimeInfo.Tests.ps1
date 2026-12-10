# NOTE: This lives in the dedicated /tests folder as what it checks is the pull request comment templates
# (source/resource), and ModuleForge's own copies, which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    #Each pipeline that posts a comment with Runtime Info. Project Rules writes its own, tested with Invoke-MFProjectRules.ps1
    $pipelines = @(
        'source/resource/github/workflows/pesterTest.yml'
        'source/resource/github/workflows/scriptAnalyzerLintReport.yml'
        'source/resource/azureDevOps/pipelines/pesterTest.yml'
        'source/resource/azureDevOps/pipelines/scriptAnalyzerLintReport.yml'
        '.github/workflows/pesterTest.yml'
        '.github/workflows/scriptAnalyzerLintReport.yml'
    ) | ForEach-Object { @{ Name = $_; Path = Join-Path $projectRoot $_ } }
}

Describe 'Runtime Info in the <Name> comment' -ForEach $pipelines {
    BeforeAll{
        $lines = (Get-Content -Path $Path -Raw) -split '\r?\n' | ForEach-Object { $_.Trim() }
        $opens = @(for($i = 0; $i -lt $lines.Count; $i++){ if($lines[$i] -eq "'<details><summary>ℹ️ Runtime info</summary>'"){ $i } })
    }

    It 'Should collapse Runtime Info, so the results lead' {
        $opens.Count | Should -BeGreaterThan 0
        $lines -contains '"### ℹ️ Runtime Info"' | Should -BeFalse
    }

    It 'Should leave a blank line after the summary, and close each one after the OS line, so the markdown inside renders' {
        foreach($open in $opens)
        {
            $lines[$open + 1] | Should -Be "''"
            $os = [array]::FindIndex([string[]]$lines, $open, [Predicate[string]]{ param($l) $l.StartsWith('"**OS:** ') })
            $lines[$os + 1] | Should -Be "''"
            $lines[$os + 2] | Should -Be "'</details>'"
        }
    }
}
