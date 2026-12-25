# NOTE: This lives in the dedicated /tests folder as what it checks is the Azure DevOps Build and Release template
# (source/resource), which is not discovered alongside functions. BuildAndRelease.RequiredWorkflows.Tests.ps1 does the
# same for GitHub. The step is read out of the pipeline and run as it is, with a stand-in for the Azure DevOps API.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $text = (Get-Content -Path (Join-Path $projectRoot 'source/resource/azureDevOps/pipelines/buildAndRelease.yml') -Raw) -replace '\r\n', "`n"
    $lines = $text -split '\n'
    $last = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq "displayName: 'Check the required pipelines passed'" })
    $first = [array]::FindLastIndex($lines, $last, [Predicate[string]]{ param($l) $l.Trim() -eq '- pwsh: |' }) + 1
    $indent = $lines[$first].Length - $lines[$first].TrimStart().Length
    $code = ($lines[$first..($last - 1)] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"
    $gate = [scriptblock]::Create($code)

    $repo = Join-Path ([IO.Path]::GetTempPath()) "mfAzdGate-$([guid]::NewGuid().Guid.Substring(0,8))"
    $null = New-Item -ItemType Directory -Path $repo
    Push-Location $repo
    git -c init.defaultBranch=main init -q
    git config user.email 'test@example.invalid'
    git config user.name 'Test'
    git commit -q --allow-empty -m 'feat: the pull request, completed'
    $head = git rev-parse HEAD
    Pop-Location
    $prHead = 'a' * 40
    $testMerge = 'b' * 40

    #What the stand-in for the API answers with
    $api = @{ PullRequest = $null; Definitions = @(); Runs = @(); Parents = @(); Uris = [Collections.Generic.List[string]]::new() }
    $newRun = {
        param([string]$Result = 'succeeded', [int]$Definition = 1, [string]$When = '2026-12-01T00:00:00Z', [string]$Status = 'completed', [hashtable]$With = @{})
        $run = @{ id = 1; definition = $Definition; status = $Status; result = $Result; queueTime = $When; sourceBranch = 'refs/pull/7/merge'; sourceVersion = $testMerge
            parameters = "{`"system.pullRequest.pullRequestId`":`"7`",`"system.pullRequest.sourceCommitId`":`"$prHead`"}"
            _links = @{ web = @{ href = "https://example.invalid/run/$Result" } } }
        foreach($key in $With.Keys){ $run[$key] = $With[$key] }
        [PSCustomObject]$run
    }
    $invokeGate = {
        param($Runs, [hashtable]$Setting = @{}, [switch]$NoPullRequest, [string[]]$Pipelines = @('pesterTest.yml','scriptAnalyzerLintReport.yml','projectRules.yml'))
        $api.Uris.Clear()
        $api.Runs = @($Runs)
        $id = 0
        $api.Definitions = @(foreach($file in $Pipelines){ $id++; [PSCustomObject]@{ id = $id; process = [PSCustomObject]@{ yamlFilename = "/.azuredevops/pipelines/$file" } } })
        $api.PullRequest = if(!$NoPullRequest){ [PSCustomObject]@{ pullRequestId = 7; sourceRefName = 'refs/heads/feature'; lastMergeSourceCommit = [PSCustomObject]@{ commitId = $prHead } } }
        function Invoke-RestMethod {
            [CmdletBinding()]
            param($Uri, $Method, $Headers, $Body, $ContentType)
            $api.Uris.Add($Uri)
            switch -Wildcard ($Uri)
            {
                '*/pullrequestquery*' { return [PSCustomObject]@{ results = @([PSCustomObject]$(if($api.PullRequest){ @{ $head = @($api.PullRequest) } }else{ @{} })) } }
                '*/pullRequests/7*' { return $api.PullRequest }
                '*/build/definitions*' { return [PSCustomObject]@{ value = $api.Definitions } }
                '*/commits/*' { return [PSCustomObject]@{ parents = $api.Parents } }
                '*/build/builds*' {
                    $ids = [regex]::Match($Uri, 'definitions=([\d,]+)').Groups[1].Value -split ','
                    $branch = [uri]::UnescapeDataString([regex]::Match($Uri, 'branchName=([^&]+)').Groups[1].Value)
                    return [PSCustomObject]@{ value = @($api.Runs | Where-Object { $_ -and "$($_.definition)" -in $ids -and $_.sourceBranch -eq $branch }) }
                }
            }
            throw "The stand-in doesn't know $Uri"
        }
        $names = 'SYSTEM_ACCESSTOKEN','COLLECTION_URI','PROJECT_ID','REPO_ID','SOURCE_BRANCH'
        $before = @{}
        foreach($name in $names){ $before[$name] = [Environment]::GetEnvironmentVariable($name) }
        $env:SYSTEM_ACCESSTOKEN = 'not-a-token'
        $env:COLLECTION_URI = 'https://dev.azure.invalid/org/'
        $env:PROJECT_ID = 'project'
        $env:REPO_ID = 'repo'
        $env:SOURCE_BRANCH = 'refs/heads/main'
        Push-Location $repo
        [PSCustomObject]$Setting | Export-Clixml -Path ./moduleForgeConfig.xml
        try{
            & $gate 6>&1 4>$null
        }finally{
            Pop-Location
            foreach($name in $names){ [Environment]::SetEnvironmentVariable($name, $before[$name]) }
        }
    }
}

AfterAll{
    Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction Ignore
}

Describe 'Azure DevOps Build and Release: the required pipelines' {
    BeforeEach{ $api.Parents = @() }

    It 'runs before anything installs, and is left out of a dry run' {
        $text.IndexOf('Check the required pipelines passed') | Should -BeLessThan $text.IndexOf("displayName: 'Install the build tools'")
        $text | Should -Match ([regex]::Escape("  - `${{ if eq(parameters.dry_run, false) }}:`n    - pwsh: |`n        `$VerbosePreference = 'Continue'`n        #A Required build validation"))
    }

    It 'passes on a run for the pull request''s last commit, from what the run was started with' {
        "$(& $invokeGate (& $newRun))" | Should -BeLike '*Pester passed for pull request 7*'
    }

    It 'passes on a run whose commit comes from its trigger instead' {
        "$(& $invokeGate (& $newRun -With @{ parameters = $null; triggerInfo = [PSCustomObject]@{ 'pr.sourceSha' = $prHead } }))" | Should -BeLike '*Pester passed*'
    }

    It 'works a run''s commit out from the merge it tested, when the run doesn''t say' {
        $api.Parents = @(('c' * 40), $prHead)
        "$(& $invokeGate (& $newRun -With @{ parameters = $null }))" | Should -BeLike '*Pester passed*'
        @($api.Uris | Where-Object { $_ -like "*/commits/$testMerge*" }).Count | Should -Be 1
    }

    It 'doesn''t count a run on an earlier commit of the pull request' {
        $earlier = & $newRun -With @{ parameters = "{`"system.pullRequest.sourceCommitId`":`"$('d' * 40)`"}" }
        { & $invokeGate $earlier } | Should -Throw '*No finished Pester run*last commit of pull request 7*'
    }

    It 'uses the latest run on the commit, as a rerun can pass after a failure, or fail after a pass' {
        "$(& $invokeGate @((& $newRun 'failed'), (& $newRun 'succeeded' -When '2026-12-02T00:00:00Z')))" | Should -BeLike '*Pester passed*'
        { & $invokeGate @((& $newRun 'succeeded'), (& $newRun 'failed' -When '2026-12-02T00:00:00Z')) } | Should -Throw '*didn''t pass*'
    }

    It 'counts a run that only has warnings, as the settings leave those findings as advice' {
        "$(& $invokeGate (& $newRun 'partiallySucceeded'))" | Should -BeLike '*Pester passed*'
    }

    It 'fails on a <_> run' -ForEach 'failed','canceled' {
        { & $invokeGate (& $newRun $_) } | Should -Throw '*didn''t pass*'
    }

    It 'doesn''t count a run that hasn''t finished' {
        { & $invokeGate (& $newRun '' -Status 'inProgress') } | Should -Throw '*No finished Pester run*'
    }

    It 'passes a commit that completed no pull request, on a run of its own' {
        $own = & $newRun -With @{ sourceBranch = 'refs/heads/main'; sourceVersion = $head; parameters = $null }
        "$(& $invokeGate $own -NoPullRequest)" | Should -BeLike '*Pester passed*'
        { & $invokeGate @() -NoPullRequest } | Should -Throw '*No finished Pester run*'
    }

    It 'requires Lint and Project Rules only where the settings say so' {
        "$(& $invokeGate (& $newRun))" | Should -Not -Match 'Lint|Project Rules'
        { & $invokeGate (& $newRun) -Setting @{ lintMustPass = $true; projectRulesMustPass = @('SecretsScan') } } | Should -Throw '*No finished Lint run*No finished Project Rules run*'
        $all = @((& $newRun), (& $newRun -Definition 2), (& $newRun -Definition 3))
        "$(& $invokeGate $all -Setting @{ lintMustPass = $true; projectRulesMustPass = @('SecretsScan') })" | Should -BeLike '*Pester passed*Lint passed*Project Rules passed*'
    }

    It 'says when no pipeline runs a required file' {
        { & $invokeGate (& $newRun) -Setting @{ lintMustPass = $true } -Pipelines 'pesterTest.yml' } | Should -Throw '*Lint has to pass, but no pipeline*scriptAnalyzerLintReport.yml*'
    }
}
