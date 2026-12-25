# NOTE: This lives in the dedicated /tests folder as what it checks is the Build and Release workflow template
# (source/resource), and ModuleForge's own copy, which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    #Azure DevOps' own is checked in AzureDevOps.RequiredPipelines.Tests.ps1
    $workflows = @(
        @{ Name = 'GitHub template'; Path = Join-Path $projectRoot 'source/resource/github/workflows/buildandrelease.yml' }
        @{ Name = 'ModuleForge''s own workflow'; Path = Join-Path $projectRoot '.github/workflows/buildandrelease.yml' }
    )
}

Describe 'Build and Release: the required workflows, in the <Name>' -ForEach $workflows {
    BeforeAll{
        $lines = (Get-Content -Path $Path -Raw) -split '\r?\n'
        #The step's own script, run as it is
        $step = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Contains('- name: Check the required workflows passed') })
        $first = [array]::FindIndex($lines, $step, [Predicate[string]]{ param($l) $l.Trim() -eq 'run: |' }) + 1
        $next = [array]::FindIndex($lines, $first, [Predicate[string]]{ param($l) $l.TrimStart().StartsWith('- name: ') })
        $indent = $lines[$first].Length - $lines[$first].TrimStart().Length
        $code = ($lines[$first..($next - 1)] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"
        $gate = [scriptblock]::Create($code)

        #A real repository: a commit on main, and a pull request's commit merged into it with a merge commit
        $repo = Join-Path ([IO.Path]::GetTempPath()) "mfGate-$([guid]::NewGuid().Guid.Substring(0,8))"
        $null = New-Item -ItemType Directory -Path $repo
        Push-Location $repo
        git -c init.defaultBranch=main init -q
        git config user.email 'test@example.invalid'
        git config user.name 'Test'
        git commit -q --allow-empty -m 'feat: first'
        git switch -q -c feature
        git commit -q --allow-empty -m 'feat: the pull request'
        $prHead = git rev-parse HEAD
        git switch -q main
        git commit -q --allow-empty -m 'fix: on main meanwhile'
        git merge -q --no-ff feature -m 'Merge pull request #1 from feature'
        $mergeCommit = git rev-parse HEAD
        $workflowFolder = New-Item -ItemType Directory -Path '.github/workflows'
        foreach($file in 'pesterTest.yml','scriptAnalyzerLintReport.yml','projectRules.yml'){ $null = New-Item -ItemType File -Path (Join-Path $workflowFolder $file) }
        Pop-Location

        #Runs by commit, as the GitHub API would list them for ?head_sha=, and Pester's unless the key names a workflow file
        $runsBySha = @{}
        #Runs GitHub only lists from a given call on, standing in for a run it's slow to list
        $lateRuns = @{}
        $calls = @{ Count = 0; Sleeps = 0 }
        $invokeGate = {
            param([hashtable]$Runs, [hashtable]$Late = @{}, [int]$LateFromCall = 0, [hashtable]$Setting = @{})
            $runsBySha.Clear()
            foreach($key in $Runs.Keys){ $runsBySha[$key] = $Runs[$key] }
            $lateRuns.Clear()
            foreach($key in $Late.Keys){ $lateRuns[$key] = $Late[$key] }
            $calls.Count = 0
            $calls.Sleeps = 0
            function Invoke-RestMethod {
                param($Uri, $Headers)
                $calls.Count++
                if($Uri.Contains('status=')){ throw 'The gate should pick out finished runs itself, not ask the API to' }
                $sha = [regex]::Match($Uri, 'head_sha=([0-9a-f]+)').Groups[1].Value
                $workflowFile = [regex]::Match($Uri, 'workflows/([^/]+)/runs').Groups[1].Value
                $found = @(if($workflowFile -eq 'pesterTest.yml'){ $runsBySha[$sha] }else{ $runsBySha["$workflowFile $sha"] }) + @(if($LateFromCall -and $calls.Count -ge $LateFromCall){ $lateRuns[$sha] })
                [PSCustomObject]@{ workflow_runs = $found }
            }
            function Start-Sleep { param($Seconds) $calls.Sleeps++ }
            $env:GITHUB_REPOSITORY = 'owner/repo'
            $env:GITHUB_TOKEN = 'not-a-token'
            Push-Location $repo
            [PSCustomObject]$Setting | Export-Clixml -Path ./moduleForgeConfig.xml
            try{
                & $gate 6>&1 4>$null
            }finally{
                Pop-Location
                Remove-Item Env:GITHUB_REPOSITORY, Env:GITHUB_TOKEN -ErrorAction Ignore
            }
        }
        $newRun = { param([string]$Conclusion, [string]$When = '2026-12-01T00:00:00Z', [string]$Status = 'completed') [PSCustomObject]@{ status = $Status; conclusion = $Conclusion; created_at = $When; html_url = "https://example.invalid/run/$Conclusion" } }
    }

    AfterAll{
        Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction Ignore
    }

    It 'Should pass on a passing run on the pull request''s last commit, for a merge' {
        "$(& $invokeGate @{ $prHead = & $newRun 'success' })" | Should -BeLike '*Pester passed on*the last commit of the pull request merged*'
    }

    It 'Should pass on a passing run on the commit itself' {
        "$(& $invokeGate @{ $mergeCommit = & $newRun 'success' })" | Should -BeLike '*Pester passed on*'
    }

    It 'Should use the latest run on the commit, as a rerun can pass after a failure' {
        "$(& $invokeGate @{ $prHead = @((& $newRun 'failure' '2026-12-01T00:00:00Z'), (& $newRun 'success' '2026-12-02T00:00:00Z')) })" | Should -BeLike '*Pester passed on*'
    }

    It 'Should fail when the run on the commit failed' {
        { & $invokeGate @{ $prHead = & $newRun 'failure' } } | Should -Throw '*didn''t pass*'
    }

    It 'Should fail when Pester never ran on it, whatever ran elsewhere' {
        { & $invokeGate @{ ('0' * 40) = & $newRun 'success' } } | Should -Throw '*No finished Pester run*'
    }

    It 'Should look twice more before failing, waiting between, and say a re-run may help' {
        { & $invokeGate @{} } | Should -Throw '*re-run this job*'
        $calls.Sleeps | Should -Be 2
        #Two commits for a merge, three tries each
        $calls.Count | Should -Be 6
    }

    It 'Should pass when GitHub only lists the run on a later look' {
        "$(& $invokeGate -Runs @{} -Late @{ $prHead = & $newRun 'success' } -LateFromCall 3)" | Should -BeLike '*Pester passed on*'
        $calls.Sleeps | Should -Be 1
    }

    It 'Should skip a newer run that hasn''t finished, and use the latest finished one' {
        "$(& $invokeGate @{ $prHead = @((& $newRun 'success' '2026-12-01T00:00:00Z'), (& $newRun '' '2026-12-02T00:00:00Z' 'in_progress')) })" | Should -BeLike '*Pester passed on*'
    }

    It 'Should not count a run that hasn''t finished as a pass' {
        { & $invokeGate @{ $prHead = & $newRun '' '2026-12-02T00:00:00Z' 'in_progress' } } | Should -Throw '*No finished Pester run*'
    }

    It 'Should log how many runs it found on each commit, by status' {
        "$(& $invokeGate @{ $prHead = @((& $newRun 'success'), (& $newRun '' '2026-12-02T00:00:00Z' 'queued')) })" | Should -BeLike '*Pester runs on*1 completed, 1 queued*'
    }

    It 'Should not look at Lint or Project Rules when the settings leave their findings as advice' {
        $output = "$(& $invokeGate @{ $prHead = & $newRun 'success' } -Setting @{ lintMustPass = $false; projectRulesMustPass = @() })"
        $output | Should -BeLike '*Required to pass before a release: Pester*'
        $output | Should -Not -Match 'Lint|Project Rules'
    }

    It 'Should pass when Pester, Lint and Project Rules all passed, where the settings require them' {
        $output = "$(& $invokeGate @{
            $prHead = & $newRun 'success'
            "scriptAnalyzerLintReport.yml $prHead" = & $newRun 'success'
            "projectRules.yml $prHead" = & $newRun 'success'
        } -Setting @{ lintMustPass = $true; projectRulesMustPass = @('SecretsScan') })"
        foreach($name in 'Pester','Lint','Project Rules'){ $output | Should -BeLike "*$name passed on*" }
    }

    It 'Should fail when <Workflow> failed, where the settings require it, though Pester passed' -ForEach @(
        @{ Workflow = 'Lint'; File = 'scriptAnalyzerLintReport.yml'; Setting = @{ lintMustPass = $true } }
        @{ Workflow = 'Project Rules'; File = 'projectRules.yml'; Setting = @{ projectRulesMustPass = @('SecretsScan') } }
    ) {
        { & $invokeGate @{ $prHead = & $newRun 'success'; "$File $prHead" = & $newRun 'failure' } -Setting $Setting } | Should -Throw "*latest $Workflow run*didn't pass*"
    }

    It 'Should fail when a required workflow never ran on it, naming only that one' {
        $message = try{ $null = & $invokeGate @{ $prHead = & $newRun 'success' } -Setting @{ lintMustPass = $true } }catch{ $_.Exception.Message }
        $message | Should -BeLike '*No finished Lint run*'
        $message | Should -Not -Match 'Pester'
    }

    It 'Should name every problem in one go' {
        { & $invokeGate @{ $prHead = & $newRun 'failure' } -Setting @{ lintMustPass = $true } } | Should -Throw '*Pester run*didn''t pass*No finished Lint run*'
    }

    It 'Should say a required workflow isn''t in the repository, rather than look for its runs' {
        Rename-Item -LiteralPath (Join-Path $repo '.github/workflows/projectRules.yml') -NewName 'projectRules.off'
        try{
            { & $invokeGate @{ $prHead = & $newRun 'success' } -Setting @{ projectRulesMustPass = @('SecretsScan') } } | Should -Throw '*no .github/workflows/projectRules.yml*Add-MFProjectRules*'
            $calls.Sleeps | Should -Be 0
        }finally{
            Rename-Item -LiteralPath (Join-Path $repo '.github/workflows/projectRules.off') -NewName 'projectRules.yml'
        }
    }
}
