# NOTE: This lives in the dedicated /tests folder as what it checks is the Pester workflow templates
# (source/resource), and ModuleForge's own copy, which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $workflows = @(
        @{ Name = 'GitHub template'; Path = Join-Path $projectRoot 'source/resource/github/workflows/pesterTest.yml' }
        @{ Name = 'Azure DevOps template'; Path = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines/pesterTest.yml' }
        @{ Name = 'ModuleForge''s own workflow'; Path = Join-Path $projectRoot '.github/workflows/pesterTest.yml' }
    )
    #Every workflow's path with each, as the first test to need a result runs the lines of all of them at once
    $allPaths = @($workflows.Path)
    foreach($workflow in $workflows){ $workflow.AllPaths = $allPaths }
}

BeforeAll{
    #The lines between #BEGIN Name and #END Name, without their indent
    $getMarked = {
        param([string]$Path, [string]$Name)
        $lines = (Get-Content -Path $Path -Raw) -split '\r?\n'
        $start = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq "#BEGIN $Name" })
        $end = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq "#END $Name" })
        if($start -lt 0 -or $end -lt $start){ throw "No #BEGIN $Name and #END $Name in $Path" }
        $indent = $lines[$start].Length - $lines[$start].TrimStart().Length
        ($lines[$start..$end] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"
    }

    #A project whose tests pass, fail, skip, and can't load, with a name that would break a table or mention someone
    $fixture = Join-Path ([IO.Path]::GetTempPath()) "mfPesterComment-$([guid]::NewGuid().Guid.Substring(0,8))"
    $null = New-Item -ItemType Directory -Path (Join-Path $fixture 'source/functions') -Force
    Set-Content (Join-Path $fixture 'source/functions/Get-A.ps1') 'function Get-A { 1 }'
    Set-Content (Join-Path $fixture 'source/functions/Get-A.Tests.ps1') @'
BeforeAll{ . $PSCommandPath.Replace('.Tests.ps1','.ps1') }
Describe 'Get-A' {
    It 'passes' { Get-A | Should -Be 1 }
    It 'fails with | a pipe and @someone' { Get-A | Should -Be 2 }
    It 'compares strings' { 'a<b>c' | Should -Be 'a<b>longer' }
    It 'is skipped' -Skip { }
}
'@
    Set-Content (Join-Path $fixture 'source/functions/Get-B.Tests.ps1') "BeforeAll{ throw 'cannot load <b>this</b>' }`nDescribe 'B' { It 'x' { } }"
    $settings = @{ coverageTestsMustPass = 'true'; additionalMustPass = 'true'; coverageTarget = 75; coverageMustPass = 'false'; fileCoverageTarget = 75; fileCoverageMustPass = 'false'; noFilesWithZeroCoverage = 'false' }

    . (Join-Path $PSScriptRoot 'fixtures/CaseBatchFixture.ps1')
    $shared = @{}
}

AfterAll{
    Remove-Item -LiteralPath $fixture -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Pester comment in the <Name>' -ForEach $workflows {
    BeforeAll{
        . ([scriptblock]::Create((& $getMarked $Path 'pester section').Replace('$section = & $renderSection $os $role "$env:JOB_RESULT" $results $plan', '')))

        if(!$shared.outputs)
        {
            #One real Pester run, in another process, so this one isn't disturbed, as the other runners do, without
            #coverage. Each workflow's test job lines then read it, in that process, as starting one costs more than they do
            $pesterRun = @(
                "Set-Location -LiteralPath '$($fixture.Replace("'", "''"))'"
                '$pesterCapture = Invoke-Pester -Path ./source -PassThru -Output None'
                '$withCoverage = $false'
                '$toolSources = ''Pester|6.3.0|PSGallery'''
            ) -join "`n"
            $shared.outputs = Invoke-MFTestCaseBatch -Folder $fixture -Name 'outputs' -Before $pesterRun -AsHashtable -Case @(foreach($at in 0..($AllPaths.Count - 1))
            {
                @{ Key = "$at"; Location = $fixture; Script = "$(& $getMarked $AllPaths[$at] 'pester outputs')`n`$outputs" }
            })
        }
        $results = $shared.outputs["$([array]::IndexOf($AllPaths, $Path))"].value
        $comment = & $renderSection 'Windows' 'other' 'success' $results $settings
    }

    It 'Should head the section with its runner' {
        $comment.StartsWith("### 🧪 Pester on Windows`n**Result:** Failed ❌") | Should -BeTrue
        $comment.Contains('**Tests:** 🟢 1 passed | 🔴 3 failed | ⚪ 1 skipped') | Should -BeTrue
    }
    It 'Should list each failed test, by its blocks and name, with its file and error' {
        $comment.Contains('| Get-A › fails with \| a pipe and @') | Should -BeTrue
        $comment.Contains('| source/functions/Get-A.Tests.ps1 | Expected 2, but got 1. |') | Should -BeTrue
    }
    It 'Should add the Expected and But was lines under an error, a line each, escaped, for strings of different lengths too' {
        $comment.Contains("| Get-A › compares strings | source/functions/Get-A.Tests.ps1 | Expected strings to be the same, but they were different.<br>Expected: 'a&lt;b&gt;longer'<br>But was:  'a&lt;b&gt;c' |") | Should -BeTrue
    }
    It 'Should leave out the lines between, such as the lengths and where the strings differ' {
        $comment.Contains('Expected length') | Should -BeFalse
        $comment.Contains('Strings differ at index') | Should -BeFalse
        $comment.Contains('--^') | Should -BeFalse
    }
    It 'Should give a test with no error of its own the error of the setup that failed' {
        $comment.Contains('| B › x | source/functions/Get-B.Tests.ps1 | cannot load &lt;b&gt;this&lt;/b&gt; |') | Should -BeTrue
    }
    It 'Should list the test files that didn''t run' {
        $comment.Contains('#### ⚠️ Test files that didn''t run') | Should -BeTrue
        $comment.Contains('| source/functions/Get-B.Tests.ps1 | cannot load') | Should -BeTrue
    }
    It 'Should list skipped tests in a collapsed section' {
        $comment.Contains('<details><summary>⚪ 1 skipped</summary>') | Should -BeTrue
        $comment.Contains('- Get-A › is skipped · source/functions/Get-A.Tests.ps1') | Should -BeTrue
    }
    It 'Should never mention anyone, or leave HTML or a table break in a test''s name' {
        $comment.Contains('@someone') | Should -BeFalse
        $comment.Contains('<b>') | Should -BeFalse
    }
    It 'Should show no coverage for a runner without it' {
        $results.Contains('coverage') | Should -BeFalse
        $comment.Contains('Code Coverage') | Should -BeFalse
    }
    It 'Should give the runtime of the runner the tests ran on, from the test job' {
        $comment.Contains('**Pester:** 6.3.0 · PSGallery') | Should -BeTrue
        $comment.Contains("**PSVersion:** $($PSVersionTable.PSVersion) $($PSVersionTable.PSEdition)") | Should -BeTrue
        $comment.Contains("**OS:** $([Runtime.InteropServices.RuntimeInformation]::OSDescription)") | Should -BeTrue
    }
    It 'Should show nothing more when the details are missing or not valid' {
        $plain = & $renderSection 'Linux' 'other' 'success' @{ result = 'Passed'; passedCount = 1; details = 'not details' } $settings
        $plain.Contains('Failed tests') | Should -BeFalse
        $plain.Contains('skipped</summary>') | Should -BeFalse
    }
    It 'Should call <Coverage>% <Badge>' -ForEach @(
        @{ Coverage = 98; Badge = '🟢 Good coverage' }
        @{ Coverage = 99; Badge = '🟢 Good coverage' }
        @{ Coverage = 100; Badge = '🟢 Perfect coverage 🏅' }
    ) {
        $text = & $renderSection 'Linux' 'coverage' 'success' @{ result = 'Passed'; passedCount = 1; coverage = $Coverage } $settings
        $text.Contains("**Coverage:** $Coverage% $Badge`n") | Should -BeTrue
    }
    It 'Should say the badge is about coverage' {
        $text = Get-Content -Path $Path -Raw
        $text.Contains('"🟢 Good coverage"') | Should -BeTrue
        $text.Contains('"🟢 Good"') | Should -BeFalse
    }
}
