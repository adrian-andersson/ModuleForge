# NOTE: This lives in the dedicated /tests folder as what it checks is the Azure DevOps pipeline templates
# (source/resource), which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $pipelineFolder = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines'
    $comments = @(
        @{ Report = 'Pester results'; Path = Join-Path $pipelineFolder 'pesterTest.yml'; Copy = 0; Call = "& `$sendThread `$comment 'pester' 'active'" }
        @{ Report = 'lint'; Path = Join-Path $pipelineFolder 'scriptAnalyzerLintReport.yml'; Copy = 0; Call = "& `$sendThread `$lintResultMarkdown 'lint' 'active'" }
        @{ Report = 'Commit Summary'; Path = Join-Path $pipelineFolder 'scriptAnalyzerLintReport.yml'; Copy = 1; Call = "& `$sendThread `$summaryMarkdown 'commit-summary' `$threadStatus" }
    )
}

BeforeAll{
    #Each $sendThread block in a file, without its indent, from its opening line to the brace that closes it
    function Get-SendThreadBlock
    {
        param([string]$Path)
        $lines = (Get-Content -Path $Path -Raw) -split '\r?\n'
        for($i = 0; $i -lt $lines.Count; $i++)
        {
            if($lines[$i].Trim() -ne '$sendThread = {'){ continue }
            $indent = $lines[$i].Length - $lines[$i].TrimStart().Length
            $end = [array]::FindIndex($lines, $i + 1, [Predicate[string]]{ param($l) $l -eq "$(' ' * $indent)}" })
            ($lines[$i..$end] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"
        }
    }
}

Describe 'Azure DevOps <Report> comment' -ForEach $comments {
    BeforeAll{
        $blocks = @(Get-SendThreadBlock -Path $Path)
        $code = $blocks[$Copy]
        #Defines $sendThread in this scope, exactly as the step does
        . ([scriptblock]::Create($code))

        $env:SYSTEM_TEAMFOUNDATIONCOLLECTIONURI = 'https://dev.azure.com/example/'
        $env:SYSTEM_TEAMPROJECT = 'Example Project'
        $env:SYSTEM_TEAMPROJECTID = 'project-id'
        $env:BUILD_REPOSITORY_NAME = 'Example.Repo'
        $env:SYSTEM_PULLREQUEST_PULLREQUESTID = '7'
        $env:SYSTEM_PULLREQUEST_SOURCECOMMITID = 'abcdef0123456789abcdef0123456789abcdef01'
        $env:SYSTEM_ACCESSTOKEN = 'not-a-token'
        $env:BUILD_BUILDID = '42'
        $env:BUILD_BUILDNUMBER = '20261210.1'
        $env:SYSTEM_JOBATTEMPT = '1'
    }

    AfterAll{
        'SYSTEM_TEAMFOUNDATIONCOLLECTIONURI','SYSTEM_TEAMPROJECT','SYSTEM_TEAMPROJECTID','BUILD_REPOSITORY_NAME','SYSTEM_PULLREQUEST_PULLREQUESTID',
        'SYSTEM_PULLREQUEST_SOURCECOMMITID','SYSTEM_ACCESSTOKEN','BUILD_BUILDID','BUILD_BUILDNUMBER','SYSTEM_JOBATTEMPT' | ForEach-Object { Remove-Item -Path "env:$_" -ErrorAction SilentlyContinue }
    }

    BeforeEach{
        $script:calls = [Collections.Generic.List[object]]::new()
        $script:existing = @()
        Mock Invoke-RestMethod {
            $script:calls.Add([pscustomobject]@{ Uri = $Uri; Method = "$Method"; Body = $Body })
            if("$Method" -eq 'Get'){ [pscustomobject]@{ value = $script:existing } }
        }
        Mock Write-Host {}
    }

    It 'has the same $sendThread as every other comment' {
        $folder = Split-Path -Path $Path -Parent
        $all = @('pesterTest.yml', 'scriptAnalyzerLintReport.yml' | ForEach-Object { Get-SendThreadBlock -Path (Join-Path $folder $_) })
        $all.Count | Should -Be 3
        @($all | Select-Object -Unique).Count | Should -Be 1
    }

    It 'sends the report through $sendThread' {
        (Get-Content -Path $Path -Raw).Contains($Call) | Should -BeTrue
    }

    It 'creates a thread with its property and marker the first time' {
        & $sendThread 'The report' 'example' 'active'
        $script:calls.Count | Should -Be 2
        $script:calls[0].Method | Should -Be 'Get'
        $script:calls[1].Method | Should -Be 'Post'
        $script:calls[1].Uri | Should -Be 'https://dev.azure.com/example/project-id/_apis/git/repositories/Example.Repo/pullRequests/7/threads?api-version=7.1'
        $sent = $script:calls[1].Body | ConvertFrom-Json
        $sent.status | Should -Be 'active'
        $sent.properties.'ModuleForge.example' | Should -Be 'true'
        $sent.comments[0].content.StartsWith("<!-- moduleforge:example -->`nThe report`n") | Should -BeTrue
    }

    It 'says which commit and build the comment is from' {
        & $sendThread 'The report' 'example' 'active'
        $content = ($script:calls[1].Body | ConvertFrom-Json).comments[0].content
        $content.Contains('for commit `abcdef0`') | Should -BeTrue
        $content.Contains('[build 20261210.1](https://dev.azure.com/example/Example%20Project/_build/results?buildId=42)') | Should -BeTrue
    }

    It 'edits the first comment of its thread, found by its property, and leaves an unchanged status alone' {
        $script:existing = @(
            [pscustomobject]@{ id = 3; isDeleted = $false; status = 'active'; properties = [pscustomobject]@{ 'ModuleForge.other' = @{ '$value' = 'true' } }; comments = @([pscustomobject]@{ id = 1; content = 'other' }) }
            [pscustomobject]@{ id = 5; isDeleted = $false; status = 'active'; properties = [pscustomobject]@{ 'ModuleForge.example' = @{ '$value' = 'true' } }; comments = @([pscustomobject]@{ id = 1; content = 'old' }, [pscustomobject]@{ id = 2; content = 'a reply' }) }
        )
        & $sendThread 'The new report' 'example' 'active'
        $script:calls.Count | Should -Be 2
        $script:calls[1].Method | Should -Be 'Patch'
        $script:calls[1].Uri | Should -Be 'https://dev.azure.com/example/project-id/_apis/git/repositories/Example.Repo/pullRequests/7/threads/5/comments/1?api-version=7.1'
        ($script:calls[1].Body | ConvertFrom-Json).content.Contains('The new report') | Should -BeTrue
    }

    It 'finds a thread by its marker, and changes its status when it differs' {
        $script:existing = @(
            [pscustomobject]@{ id = 9; isDeleted = $false; status = 'active'; properties = $null; comments = @([pscustomobject]@{ id = 4; content = "<!-- moduleforge:example -->`nold" }) }
        )
        & $sendThread 'The report' 'example' 'closed'
        $script:calls.Count | Should -Be 3
        $script:calls[1].Uri | Should -BeLike '*/threads/9/comments/4?api-version=7.1'
        $script:calls[2].Method | Should -Be 'Patch'
        $script:calls[2].Uri | Should -BeLike '*/threads/9?api-version=7.1'
        ($script:calls[2].Body | ConvertFrom-Json).status | Should -Be 'closed'
    }

    It 'makes a new thread when its old one was deleted' {
        $script:existing = @(
            [pscustomobject]@{ id = 9; isDeleted = $true; status = 'active'; properties = [pscustomobject]@{ 'ModuleForge.example' = @{ '$value' = 'true' } }; comments = @([pscustomobject]@{ id = 4; content = 'old' }) }
        )
        & $sendThread 'The report' 'example' 'active'
        $script:calls[1].Method | Should -Be 'Post'
    }
}

Describe 'Azure DevOps Check Code Coverage step' {
    BeforeAll{
        $projectRoot = $PSScriptRoot
        while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent }
        $lines = (Get-Content -Path (Join-Path $projectRoot 'source/resource/azureDevOps/pipelines/pesterTest.yml') -Raw) -split '\r?\n'
        $display = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq "displayName: 'Check Code Coverage'" })
        $first = [array]::FindLastIndex($lines, $display, [Predicate[string]]{ param($l) $l.Trim() -eq '- pwsh: |' }) + 1
        $indent = $lines[$first].Length - $lines[$first].TrimStart().Length
        $code = ($lines[$first..($display - 1)] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"
        $check = [scriptblock]::Create($code)
        $stepEnv = ($lines[$display..($display + 5)] -join "`n")
    }

    BeforeEach{
        Mock Invoke-RestMethod {}
        Mock Write-Host {}
        $env:BUILD_REASON = 'PullRequest'
    }

    AfterAll{
        'BUILD_REASON', 'ACTUAL_COVERAGE', 'TARGET_COVERAGE' | ForEach-Object { Remove-Item -Path "env:$_" -ErrorAction SilentlyContinue }
    }

    It 'fails below the target, without commenting, as the Pester comment shows coverage' {
        $env:ACTUAL_COVERAGE = '40'
        $env:TARGET_COVERAGE = '75'
        { & $check } | Should -Throw '*40% is below the required threshold of 75%*'
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }

    It 'passes at the target, without commenting' {
        $env:ACTUAL_COVERAGE = '75'
        $env:TARGET_COVERAGE = '75'
        { & $check } | Should -Not -Throw
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }

    It 'is given no access token, as it posts nothing' {
        $stepEnv.Contains('SYSTEM_ACCESSTOKEN') | Should -BeFalse
    }
}
