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
}

BeforeAll{
    #The workflow's own lines, from the line starting with $First to the first line after it starting with $Last, unindented
    $getBlock = {
        param([string[]]$Lines, [string]$First, [scriptblock]$IsLast)
        $start = [array]::FindIndex($Lines, [Predicate[string]]{ param($l) $l.TrimStart().StartsWith($First) })
        if($start -lt 0){ throw "No line starting $First" }
        $indent = $Lines[$start].Length - $Lines[$start].TrimStart().Length
        $end = $start + 1
        while($end -lt $Lines.Count -and !(& $IsLast $Lines[$end] $indent)){ $end++ }
        ($Lines[$start..$end] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"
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
    It 'compares strings' { 'a<b>c' | Should -Be 'a<b>d' }
    It 'is skipped' -Skip { }
}
'@
    Set-Content (Join-Path $fixture 'source/functions/Get-B.Tests.ps1') "BeforeAll{ throw 'cannot load <b>this</b>' }`nDescribe 'B' { It 'x' { } }"
}

AfterAll{
    Remove-Item -LiteralPath $fixture -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Pester comment in the <Name>' -ForEach $workflows {
    BeforeAll{
        $lines = (Get-Content -Path $Path -Raw) -split '\r?\n'
        $collect = & $getBlock $lines '#Failed and skipped tests, and test files that didn''t run, for the comment' { param($l) $l.TrimStart().StartsWith('$detailsEncoded = ') }
        $render = & $getBlock $lines '#Failed and skipped tests, and test files that didn''t run, first' { param($l, $i) $l.Trim() -eq ')' -and ($l.Length - $l.TrimStart().Length) -eq $i }
        $badgeLine = ($lines | Where-Object { $_.TrimStart().StartsWith('$badge = ') } | Select-Object -First 1).Trim()

        #The test job's lines run after a real Pester run, in another process, so this one isn't disturbed
        $script = "Set-Location '$fixture'`n`$pesterCapture = Invoke-Pester -Path ./source -PassThru -Output None`n$collect`n`$detailsEncoded"
        $env:PESTER_DETAILS = pwsh -NoProfile -Command $script | Select-Object -Last 1
        $failedCount = 3
        $skippedCount = 1
        . ([scriptblock]::Create($render))
        $comment = $detailLines -join "`n"
    }
    AfterAll{
        Remove-Item Env:PESTER_DETAILS -ErrorAction SilentlyContinue
    }

    It 'Should list each failed test, by its blocks and name, with its file and error' {
        $comment.Contains('| Get-A › fails with \| a pipe and @') | Should -BeTrue
        $comment.Contains('| source/functions/Get-A.Tests.ps1 | Expected 2, but got 1. |') | Should -BeTrue
    }
    It 'Should add the Expected and But was lines under an error, a line each, escaped' {
        $comment.Contains("| Get-A › compares strings | source/functions/Get-A.Tests.ps1 | Expected strings to be the same, but they were different.<br>Expected: 'a&lt;b&gt;d'<br>But was:  'a&lt;b&gt;c' |") | Should -BeTrue
    }
    It 'Should leave out the lines between, such as where the strings differ' {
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
    It 'Should show nothing more when the details are missing or not valid' {
        $env:PESTER_DETAILS = 'not base64'
        . ([scriptblock]::Create($render))
        $detailLines | Should -BeNullOrEmpty
    }
    It 'Should say the badge is about coverage' {
        $badgeLine.Contains('Good coverage') | Should -BeTrue
        $badgeLine.Contains('"🟢 Good"') | Should -BeFalse
    }
}
