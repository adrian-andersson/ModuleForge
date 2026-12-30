# NOTE: This lives in the dedicated /tests folder as what it checks is three workflow templates for each platform in
# source/resource, and how they fit together, which are not discovered alongside functions. The steps are read out of them,
# so these tests run exactly what ships. SimpleSign.Workflow.Tests.ps1 and AzureDevOps.SimpleSign.Tests.ps1 test the
# releaseModule.yml that signs.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $workflows = Join-Path $projectRoot 'source/resource/github/workflows'
    $text = @{}
    foreach($name in 'buildandrelease', 'releaseModule', 'finaliseRelease'){ $text[$name] = (Get-Content -Path (Join-Path $workflows "$name.yml") -Raw) -replace '\r\n', "`n" }
    #What a file runs, without its comments
    $codeOf = { param([string]$Name) ($text[$Name] -split '\n').Where({ $_ -notmatch '^\s*#' }) -join "`n" }

    $jobOf = {
        param([string]$Name, [string]$Job)
        $found = [regex]::Match($text[$Name].Substring($text[$Name].IndexOf("`njobs:`n")), "(?ms)^  $($Job):`$.*?(?=^  [a-z][a-z-]*:`$|\z)").Value
        if(!$found){ throw "$Name.yml has no $Job job" }
        $found
    }
    $permissionsOf = {
        param([string]$Job)
        $block = [regex]::Match($Job, '(?m)^    permissions:.*\n((?:      .*\n)+)').Groups[1].Value
        @([regex]::Matches($block, '(?m)^      ([a-z-]+: [a-z]+)').ForEach{ $_.Groups[1].Value } | Sort-Object)
    }
    $getStep = {
        param([string]$Source, [string]$Step)
        $lines = $Source -split '\n'
        $start = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.TrimStart().StartsWith("- name: $Step") })
        if($start -lt 0){ throw "There is no step named $Step" }
        $first = [array]::FindIndex($lines, $start, [Predicate[string]]{ param($l) $l.Trim() -eq 'run: |' }) + 1
        $next = [array]::FindIndex($lines, $first, [Predicate[string]]{ param($l) $l.TrimStart().StartsWith('- name: ') })
        if($next -lt 0){ $next = $lines.Count }
        $indent = $lines[$first].Length - $lines[$first].TrimStart().Length
        [scriptblock]::Create((($lines[$first..($next - 1)] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"))
    }

    $folder = Join-Path ([IO.Path]::GetTempPath()) "mfReleaseSplit-$([guid]::NewGuid().Guid.Substring(0,8))"
    $null = New-Item -ItemType Directory -Path (Join-Path $folder '.github/workflows')
    $summaryPath = Join-Path $folder 'summary.md'
    #Runs a step from a folder of its own, and puts back the environment variables after. In CI these tests run inside a
    #workflow step, whose own GITHUB_STEP_SUMMARY must survive them
    $runStep = {
        param([scriptblock]$Code, [hashtable]$Environment)
        Remove-Item -Path $summaryPath -ErrorAction SilentlyContinue
        $stepEnv = @{ GITHUB_STEP_SUMMARY = $summaryPath } + $Environment
        $saved = @{}
        foreach($name in $stepEnv.Keys){ $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $stepEnv[$name]) }
        Push-Location $folder
        try{ $log = & $Code *>&1 | Out-String }finally{
            Pop-Location
            foreach($name in $saved.Keys){ [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
        }
        [PSCustomObject]@{ Log = $log; Summary = $(if(Test-Path $summaryPath){ Get-Content -Path $summaryPath -Raw }else{ '' }) }
    }
}

AfterAll{
    Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'How Build and Release releases' {
    It 'calls <Called> from <Caller>, by a name that''s always there' -ForEach @(
        @{ Caller = 'buildandrelease'; Job = 'release'; Called = 'releaseModule.yml' }
        @{ Caller = 'releaseModule'; Job = 'finalise'; Called = 'finaliseRelease.yml' }
    ) {
        #A run doesn't start at all when a workflow it names is missing, even in a job that's skipped. So neither is optional
        & $jobOf $Caller $Job | Should -Match "(?m)^    uses: \./\.github/workflows/$([regex]::Escape($Called))( |$)"
        Join-Path $workflows $Called | Should -Exist
        [regex]::Matches((& $codeOf $Caller), '(?m)^\s+uses: \./') | Should -HaveCount 1
    }

    It 'lets nothing but another workflow start <Name>' -ForEach @(@{ Name = 'releaseModule' }, @{ Name = 'finaliseRelease' }) {
        $triggers = [regex]::Match((& $codeOf $Name), '(?ms)^on:\n(.*?)^\S').Groups[1].Value
        @([regex]::Matches($triggers, '(?m)^  ([a-z_]+):').ForEach{ $_.Groups[1].Value }) | Should -Be 'workflow_call'
    }

    It 'gives each called workflow no more than its caller has, as GitHub refuses the run otherwise' {
        $needed = @(foreach($job in 'release', 'follow'){ & $permissionsOf (& $jobOf 'finaliseRelease' $job) }) | Sort-Object -Unique
        $needed | Should -Be 'actions: write', 'contents: write', 'packages: write'
        & $permissionsOf (& $jobOf 'releaseModule' 'finalise') | Should -Be $needed
        & $permissionsOf (& $jobOf 'buildandrelease' 'release') | Should -Be $needed
    }

    It 'hands over what the build job reported, and who asked' {
        $release = & $jobOf 'buildandrelease' 'release'
        $release | Should -Match ([regex]::Escape('release: ${{ toJSON(needs.build.outputs) }}'))
        $release | Should -Match ([regex]::Escape('handover: ${{ inputs.handover }}'))
        $finalise = & $jobOf 'releaseModule' 'finalise'
        $finalise | Should -Match ([regex]::Escape('release: ${{ inputs.release }}'))
        $finalise | Should -Match ([regex]::Escape('handover: ${{ inputs.handover }}'))
    }

    It 'reads only what the build job gives, as a name it doesn''t give is empty, with no error' {
        $given = [regex]::Matches([regex]::Match((& $jobOf 'buildandrelease' 'build'), '(?ms)^    outputs:\n(.*?)\n\n').Groups[1].Value, '(?m)^      (\w+):').ForEach{ $_.Groups[1].Value }
        $read = [regex]::Matches((& $codeOf 'finaliseRelease'), 'fromJSON\(inputs\.release\)\.(\w+)').ForEach{ $_.Groups[1].Value } | Sort-Object -Unique
        $read.Count | Should -BeGreaterThan 10
        #Who signed it is the sign job's to say, so it's empty here, and the Release summary says No
        $read | Where-Object { $_ -notin $given } | Should -Be 'signed_by'
    }

    It 'has the token that can release in finaliseRelease.yml alone, in a job that runs none of the repository''s code' {
        & $codeOf 'buildandrelease' | Should -Not -Match 'gh release create|dotnet nuget push|git/refs"'
        & $codeOf 'releaseModule' | Should -Not -Match 'steps:'
        $release = & $jobOf 'finaliseRelease' 'release'
        foreach($wanted in 'gh release create', 'dotnet nuget push', 'git/refs"'){ $release | Should -Match ([regex]::Escape($wanted)) }
        $release | Should -Not -Match 'actions/checkout|\./scripts/|import-module|Install-PSResource'
    }

    It 'starts what follows only once the release is made' {
        & $jobOf 'finaliseRelease' 'follow' | Should -Match '(?m)^    needs: release$'
    }
}

Describe 'BuildPlan' {
    BeforeAll{
        $plan = & $getStep (& $jobOf 'buildandrelease' 'build') 'BuildPlan'
        $planned = @{
            RELEASE = 'Next Prerelease (x.y.z-prevN -> prevN+1, or starts a patch series from stable)'
            DRY_RUN = 'false'
            HANDOVER = ''
            NEXT_VERSION = '1.2.0-prev003'
            MODULE_NAME = 'PlanModule'
            COMMIT = 'ab' * 20
            PACKAGE_NAME = 'PlanModule.1.2.0-prev003.nupkg'
            PACKAGE_SHA256 = 'c1' * 32
            PSGALLERY = 'false'
            SIGN = 'false'
            NOT_SIGNED = 'without signing'
        }
        $follow = { param([string[]]$Name) foreach($file in 'buildTest', 'docsUpdate'){ $path = Join-Path $folder ".github/workflows/$file.yml"; if($file -in $Name){ Set-Content -Path $path -Value 'on: push' }else{ Remove-Item -Path $path -ErrorAction SilentlyContinue } } }
    }

    It 'says what was built, why, and what happens next' {
        & $follow
        $summary = (& $runStep $plan $planned).Summary
        $summary | Should -Match '## 📋 BuildPlan'
        $summary | Should -Match '\| Version \| PlanModule v1\.2\.0-prev003 \|'
        $summary | Should -Match '\| Why \| Next Prerelease \|'
        $summary | Should -Match "\| Commit \| ``$('ab' * 20)`` \|"
        $summary | Should -Match "\| SHA-256 \| ``$('c1' * 32)`` \|"
        $summary | Should -Match 'tagged, released and published as it is, without signing'
        $summary | Should -Match '\| After that \| Nothing, as this project has turned on no workflow'
    }

    It 'names who asked, when a Release Handover started it, without breaking the table' {
        (& $runStep $plan ($planned + @{} | ForEach-Object { $_.HANDOVER = 'pull request #7, asked for by a|b'; $_ })).Summary | Should -Match '\| Why \| Next Prerelease, for pull request #7, asked for by a\\\|b \|'
        $planned.HANDOVER = ''
    }

    It 'lists what follows, from what the project has' {
        & $follow 'buildTest', 'docsUpdate'
        $all = $planned.Clone()
        $all.PSGALLERY = 'true'
        (& $runStep $plan $all).Summary | Should -Match '\| After that \| Build Test, Docs Update, PSGallery \|'
        (& $runStep $plan $planned).Summary | Should -Match '\| After that \| Build Test, Docs Update \|'
    }

    It 'says it''s signed, or why it isn''t' {
        $signed = $planned.Clone()
        $signed.SIGN = 'true'
        (& $runStep $plan $signed).Summary | Should -Match 'signed, tested again on Windows, then tagged, released and published'
        $signed.DRY_RUN = 'true'
        (& $runStep $plan $signed).Summary | Should -Match 'This is a dry run, so it''s tested, signed, and tested again, and nothing is released'
        $not = $planned.Clone()
        $not.NOT_SIGNED = 'without signing, as it''s a prerelease and signPrereleases is off'
        (& $runStep $plan $not).Summary | Should -Match 'published as it is, without signing, as it''s a prerelease and signPrereleases is off \|'
    }

    It 'says nothing is released, and nothing follows, in a dry run' {
        & $follow 'buildTest'
        $dry = $planned.Clone()
        $dry.DRY_RUN = 'true'
        $summary = (& $runStep $plan $dry).Summary
        $summary | Should -Match 'This is a dry run, so it''s tested and nothing is released'
        $summary | Should -Not -Match 'After that'
    }

    It 'is written last in the build job, once the package is uploaded' {
        $build = & $jobOf 'buildandrelease' 'build'
        @([regex]::Matches($build, '(?m)^      - name: (.*?)(?: #.*)?$'))[-1].Groups[1].Value | Should -Be 'BuildPlan'
    }
}

Describe 'Release summary and what follows' {
    BeforeAll{
        $followJob = & $jobOf 'finaliseRelease' 'follow'
        $calls = [Collections.Generic.List[string]]::new()
        #Stands in for gh, which may not be installed, and refuses any start $refuse matches
        $refuse = $null
        function gh
        {
            $line = $args -join ' '
            $calls.Add($line)
            $global:LASTEXITCODE = [int]($refuse -and $line -like $refuse)
        }
    }

    BeforeEach{
        $calls.Clear()
    }

    It 'says what was released and where, before anything else is started' {
        [regex]::Match($followJob, '(?m)^      - name: (.*?)(?: #.*)?$').Groups[1].Value | Should -Be 'Release summary'
        $summary = (& $runStep (& $getStep $followJob 'Release summary') @{
            NEXT_VERSION = '1.2.0'; MODULE_NAME = 'PlanModule'; COMMIT = 'ab' * 20; PACKAGE_NAME = 'PlanModule.1.2.0.nupkg'; PACKAGE_SHA256 = 'c1' * 32
            OWNER = 'owner'; SERVER_URL = 'https://github.com'; GH_REPO = 'owner/repo'
        }).Summary
        $summary | Should -Match '## 🚀 Release summary'
        $summary | Should -Match ([regex]::Escape('| Released | PlanModule [v1.2.0](https://github.com/owner/repo/releases/tag/v1.2.0) |'))
        $summary | Should -Match "\| SHA-256 \| ``$('c1' * 32)`` \|"
        $summary | Should -Match '\| Signed \| No \|'
    }

    It 'starts the PSGallery publish with the tag and this run' {
        $result = & $runStep (& $getStep $followJob 'Start the PSGallery publish') @{ NEXT_VERSION = '1.2.0'; PSGALLERY_WORKFLOW = 'psgalleryRelease.yml'; REF = 'main'; GITHUB_RUN_ID = '42' }
        $calls | Should -Be 'workflow run psgalleryRelease.yml --ref main -f tag=v1.2.0 -f run_id=42'
        $result.Summary | Should -Match 'Started psgalleryRelease\.yml'
    }

    It 'warns, and doesn''t fail the run, when the PSGallery publish doesn''t start, as the release is made' {
        $refuse = '*workflow run*'
        $result = & $runStep (& $getStep $followJob 'Start the PSGallery publish') @{ NEXT_VERSION = '1.2.0'; PSGALLERY_WORKFLOW = 'psgalleryRelease.yml'; REF = 'main'; GITHUB_RUN_ID = '42' }
        $result.Summary | Should -Match 'v1\.2\.0 is released, but psgalleryRelease\.yml didn''t start\. Run it by hand, with tag v1\.2\.0'
        $result.Summary | Should -Not -Match 'Started'
        #GitHub ends a step with the last program's exit code
        $global:LASTEXITCODE | Should -Be 0
    }
}

Describe 'How Azure DevOps'' Build and Release releases' {
    BeforeAll{
        $pipelines = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines'
        $azure = @{}
        foreach($name in 'buildAndRelease', 'releaseModule', 'finaliseRelease'){ $azure[$name] = (((Get-Content -Path (Join-Path $pipelines "$name.yml") -Raw) -split '\r?\n').Where({ $_ -notmatch '^\s*#' })) -join "`n" }
        $azureStep = {
            param([string]$Name, [string]$DisplayName)
            $lines = $azure[$Name] -split '\n'
            $last = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq "displayName: '$DisplayName'" })
            if($last -lt 0){ throw "$Name.yml has no step named $DisplayName" }
            $first = [array]::FindLastIndex($lines, $last, [Predicate[string]]{ param($l) $l.Trim() -eq '- pwsh: |' }) + 1
            $indent = $lines[$first].Length - $lines[$first].TrimStart().Length
            [scriptblock]::Create((($lines[$first..($last - 1)] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"))
        }
        $null = New-Item -ItemType Directory -Path (Join-Path $folder '.azuredevops/pipelines'), (Join-Path $folder 'release-package') -Force
        #Azure DevOps takes a summary by the file's path, written to the log
        $runAzure = {
            param([scriptblock]$Code, [hashtable]$Environment)
            $log = (& $runStep $Code (@{ AGENT_TEMPDIRECTORY = $folder; PIPELINE_WORKSPACE = $folder } + $Environment)).Log
            $path = [regex]::Match(($log -replace '\r?\n', ''), '##vso\[task\.uploadsummary\](.*?\.md)').Groups[1].Value
            if(!$path){ throw "It uploaded no summary: $log" }
            Get-Content -LiteralPath $path -Raw
        }
    }

    It 'includes releaseModule.yml last, and that includes finaliseRelease.yml, each told whether it''s a dry run' {
        #A run doesn't start at all when a template it names is missing, so neither is optional
        $azure.buildAndRelease.TrimEnd() | Should -Match "\n- template: releaseModule\.yml[^\n]*\n  parameters:\n    feed_name: \`$\{\{ parameters\.feed_name \}\}\n    dry_run: \`$\{\{ parameters\.dry_run \}\}$"
        $azure.releaseModule.TrimEnd() | Should -Match "\njobs:\n- template: finaliseRelease\.yml\n  parameters:\n    feed_name: \`$\{\{ parameters\.feed_name \}\}\n    dry_run: \`$\{\{ parameters\.dry_run \}\}$"
        foreach($name in 'releaseModule', 'finaliseRelease'){ Join-Path $pipelines "$name.yml" | Should -Exist }
    }

    It 'can''t be run as a pipeline of its own: <_>.yml needs a feed it''s given, and has no trigger' -ForEach 'releaseModule', 'finaliseRelease' {
        $azure[$_] | Should -Match '(?m)^  - name: feed_name[^\n]*\n    type: string\n(?!    default:)'
        $azure[$_] | Should -Not -Match '(?m)^(trigger|pr|schedules|resources|pool|steps):'
    }

    It 'has only finaliseRelease.yml tag and publish, in one job' {
        foreach($name in 'buildAndRelease', 'releaseModule'){ $azure[$name] | Should -Not -Match "command: 'push'|_apis/git/repositories/[^\n]*/refs\?" }
        $azure.finaliseRelease | Should -Match "command: 'push'"
        [regex]::Matches($azure.finaliseRelease, '(?m)^\s*- job: ') | Should -HaveCount 1
    }

    It 'reads only what the build job gives, as a name it doesn''t give is empty, with no error' {
        $read = [regex]::Matches($azure.finaliseRelease, 'dependencies\.build\.outputs\[''(\w+)\.(\w+)''\]')
        $read.Count | Should -BeGreaterThan 5
        foreach($output in $read)
        {
            $azure.buildAndRelease | Should -Match "(?m)^\s+name: $($output.Groups[1].Value)$"
            $azure.buildAndRelease | Should -Match "task\.setvariable variable=$($output.Groups[2].Value);isOutput=true"
        }
    }

    Context 'Its summaries' {
        BeforeAll{
            $plan = & $azureStep buildAndRelease 'BuildPlan'
            $planned = @{ RELEASE = 'Next Prerelease (x.y.z-prevN -> prevN+1)'; DRY_RUN = 'False'; HANDOVER = 'none'; NEXT_VERSION = '1.2.0-prev003'; COMMIT = 'ab' * 20; PACKAGE_NAME = 'PlanModule.1.2.0-prev003.nupkg'; PACKAGE_SHA256 = 'c1' * 32; SIGN = 'false'; NOT_SIGNED = 'without signing' }
            $with = { param([hashtable]$Change) $copy = $planned.Clone(); foreach($key in $Change.Keys){ $copy[$key] = $Change[$key] }; $copy }
            $buildTestPath = Join-Path $folder '.azuredevops/pipelines/buildTest.yml'
        }
        BeforeEach{ Remove-Item -LiteralPath $buildTestPath -ErrorAction SilentlyContinue }

        It 'BuildPlan says what was built, why, and what happens next' {
            $summary = & $runAzure $plan $planned
            $summary | Should -Match '## .+ BuildPlan'
            $summary | Should -Match '\| Version \| v1\.2\.0-prev003 \|'
            $summary | Should -Match '\| Why \| Next Prerelease \|'
            $summary | Should -Match "\| SHA-256 \| ``$('c1' * 32)`` \|"
            $summary | Should -Match 'tagged and published as it is, without signing'
            $summary | Should -Match '\| After that \| Nothing, as this project has turned on no pipeline'
        }

        It 'BuildPlan names who asked, and lists what follows' {
            Set-Content -LiteralPath $buildTestPath -Value 'trigger: none'
            $summary = & $runAzure $plan (& $with @{ HANDOVER = 'pull request 7, asked for by a|b' })
            $summary | Should -Match '\| Why \| Next Prerelease, for pull request 7, asked for by a\\\|b \|'
            $summary | Should -Match '\| After that \| Build Test \|'
        }

        It 'BuildPlan says it''s signed, or why it isn''t' {
            & $runAzure $plan (& $with @{ SIGN = 'true' }) | Should -Match 'signed, tested again on Windows, then tagged and published'
            & $runAzure $plan (& $with @{ SIGN = 'true'; DRY_RUN = 'True' }) | Should -Match 'tested, signed, and tested again, and nothing is released'
            & $runAzure $plan (& $with @{ NOT_SIGNED = 'without signing, as it''s a prerelease and signPrereleases is off' }) | Should -Match 'published as it is, without signing, as it''s a prerelease'
        }

        It 'BuildPlan says nothing is released, and nothing follows, in a dry run' {
            $summary = & $runAzure $plan (& $with @{ DRY_RUN = 'True' })
            $summary | Should -Match 'This is a dry run, so it''s tested and nothing is released'
            $summary | Should -Not -Match 'After that'
        }

        It 'Release summary says what was released and where, and who signed it' {
            $identityPath = Join-Path $folder 'release-package/release.json'
            @{ ModuleName = 'PlanModule'; Signed = $false } | ConvertTo-Json | Set-Content -LiteralPath $identityPath
            $released = @{ ARTIFACT = 'release-package'; NEXT_VERSION = '1.2.0'; COMMIT = 'ab' * 20; PACKAGE_NAME = 'PlanModule.1.2.0.nupkg'; PACKAGE_SHA256 = 'c1' * 32; FEED_NAME = 'psPackages' }
            $summary = & $runAzure (& $azureStep finaliseRelease 'Release summary') $released
            $summary | Should -Match '\| Released \| PlanModule v1\.2\.0 \|'
            $summary | Should -Match '\| Published to \| The psPackages feed in Azure Artifacts \|'
            $summary | Should -Match '\| Signed \| No \|'
            @{ ModuleName = 'PlanModule'; Signed = $true; Signature = @{ Subject = 'CN=Contoso | Ltd' } } | ConvertTo-Json | Set-Content -LiteralPath $identityPath
            & $runAzure (& $azureStep finaliseRelease 'Release summary') $released | Should -Match '\| Signed \| By CN=Contoso \\\| Ltd \|'
        }
    }
}
