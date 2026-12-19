# NOTE: This lives in the dedicated /tests folder as what it checks is the Pester pipeline templates
# (source/resource), and ModuleForge's own copy, which are not discovered alongside functions.
#The Pester comment is posted as the run starts, and each runner's job fills in its own section as it finishes. These
#tests run the pipelines' own blocks, with the REST calls replaced

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $pipelines = @(
        @{ Name = 'GitHub template'; Path = Join-Path $projectRoot 'source/resource/github/workflows/pesterTest.yml'; Platform = 'GitHub' }
        @{ Name = 'Azure DevOps template'; Path = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines/pesterTest.yml'; Platform = 'AzureDevOps' }
        @{ Name = 'ModuleForge''s own workflow'; Path = Join-Path $projectRoot '.github/workflows/pesterTest.yml'; Platform = 'GitHub' }
    )
    $allPaths = @($pipelines.Path)
    foreach($pipeline in $pipelines){ $pipeline.AllPaths = $allPaths }
    $shared = @('test settings', 'pester plan', 'pester outputs', 'pester section', 'pester comment body', 'pester comment start', 'pester comment update', 'pester comment final')
}

BeforeAll{
    #Every copy of the lines between #BEGIN Name and #END Name in a file, each without its indent
    $getAllMarked = {
        param([string]$Path, [string]$Name)
        $lines = (Get-Content -Path $Path -Raw) -split '\r?\n'
        for($i = 0; $i -lt $lines.Count; $i++)
        {
            if($lines[$i].Trim() -ne "#BEGIN $Name"){ continue }
            $end = [array]::FindIndex($lines, $i, [Predicate[string]]{ param($l) $l.Trim() -eq "#END $Name" })
            $indent = $lines[$i].Length - $lines[$i].TrimStart().Length
            ($lines[$i..$end] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"
        }
    }
    $getMarked = { param([string]$Path, [string]$Name) $all = @(& $getAllMarked $Path $Name); if(!$all){ throw "No #BEGIN $Name in $Path" }; $all[0] }
    #A plan as the plan job gives it, for two runners
    $planMarkdown = "<details><summary>📋 Plan: Linux with coverage, Windows</summary>`n`n</details>"
    $samplePlan = @{
        runners = 'Linux,Windows'; LinuxRole = 'coverage'; WindowsRole = 'other'; macOSRole = 'none'
        coverageTestsMustPass = 'true'; additionalMustPass = 'false'; coverageTarget = 85; coverageMustPass = 'false'
        fileCoverageTarget = 75; fileCoverageMustPass = 'false'; noFilesWithZeroCoverage = 'false'
        plan = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($planMarkdown))
    }
}

Describe 'The shared blocks in the <Name>' -ForEach $pipelines {
    It 'Should have each block the same everywhere it''s used, and the same as the other pipelines' -ForEach @($shared | ForEach-Object { @{ Block = $_ } }) {
        $copies = @(& $getAllMarked $Path $Block)
        $copies.Count | Should -BeGreaterThan 0
        $others = @($AllPaths | ForEach-Object { & $getAllMarked $_ $Block })
        @($copies + $others | Select-Object -Unique) | Should -HaveCount 1 -Because "#BEGIN $Block should be the same in every copy"
    }

    It 'Should send the comment the same way from every job' {
        $copies = @(& $getAllMarked $Path 'pester comment send')
        $copies.Count | Should -Be 3
        @($copies | Select-Object -Unique) | Should -HaveCount 1
    }
}

Describe 'The plan in the <Name>' -ForEach $pipelines {
    BeforeAll{
        $block = [scriptblock]::Create("$(& $getMarked $Path 'test settings')`n$(& $getMarked $Path 'pester plan')`n`$planMarkdown")
        $folder = Join-Path ([IO.Path]::GetTempPath()) "mfPesterPlan-$([guid]::NewGuid().Guid.Substring(0,8))"
        $null = New-Item -ItemType Directory -Path $folder -Force
        $planFor = {
            param($Config)
            $Config | Export-Clixml -LiteralPath (Join-Path $folder 'moduleForgeConfig.xml')
            Push-Location -LiteralPath $folder
            try{ & $block }finally{ Pop-Location }
        }
    }
    AfterAll{
        Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'Should fold the plan away, naming the runners in its summary' {
        $text = & $planFor ([PSCustomObject]@{ moduleName = 'Plan'; pesterAdditionalRunners = [string[]]@('Windows', 'macOS') })
        $text.StartsWith('<details><summary>📋 Plan: Linux with coverage, Windows, macOS</summary>') | Should -BeTrue
        $text.Contains('| Other runners | Windows, macOS | pesterAdditionalRunners: Windows, macOS |') | Should -BeTrue
        $text.TrimEnd().EndsWith('</details>') | Should -BeTrue
    }

    It 'Should say what each setting means, and give it as it''s set' {
        $text = & $planFor ([PSCustomObject]@{ moduleName = 'Plan'; pesterAdditionalMustPass = $false; coverageTarget = 90; coverageMustPass = $true; noFilesWithZeroCoverage = $true })
        $text.Contains('| Check | Means | Setting |') | Should -BeTrue
        $text.Contains('| Coverage runner | Linux | pesterCoverageRunner: Linux |') | Should -BeTrue
        $text.Contains('| Other runners | None | pesterAdditionalRunners: None |') | Should -BeTrue
        $text.Contains('| Coverage run''s tests must pass | Yes | pesterCoverageTestsMustPass: true |') | Should -BeTrue
        $text.Contains('| Other runners'' tests must pass | No, failures warn | pesterAdditionalMustPass: false |') | Should -BeTrue
        $text.Contains('| Coverage target | 90%, fails the check below it | coverageTarget: 90, coverageMustPass: true |') | Should -BeTrue
        $text.Contains('| Target for each file | 75%, warns for any file below it | fileCoverageTarget: 75, fileCoverageMustPass: false |') | Should -BeTrue
        $text.Contains('| Files at 0% | Fail the check | noFilesWithZeroCoverage: true |') | Should -BeTrue
    }

    It 'Should say plainly that files at 0% don''t fail the check when the setting is off' {
        $text = & $planFor ([PSCustomObject]@{ moduleName = 'Plan'; coverageMustPass = $false })
        $text.Contains('| Files at 0% | Listed, but don''t fail the check | noFilesWithZeroCoverage: false |') | Should -BeTrue
        $text.Contains('| Coverage target | 75%, warns below it | coverageTarget: 75, coverageMustPass: false |') | Should -BeTrue
    }

    It 'Should say a pull request''s own change to the settings applies once it merges' {
        (& $planFor ([PSCustomObject]@{ moduleName = 'Plan' })).Contains('so a change to it here applies once it merges') | Should -BeTrue
    }
}

Describe 'The comment body in the <Name>' -ForEach $pipelines {
    BeforeAll{
        $plan = $samplePlan
        . ([scriptblock]::Create((& $getMarked $Path 'pester comment body')))
        $body = & $newComment 52 $planMarkdown $runners @{ Linux = 'L'; Windows = 'W' } '_footer_'
    }

    It 'Should start with the run it''s for, then the plan, then each runner between its markers, then the footer' {
        $body | Should -BeExactly "<!-- moduleforge:pester run=52 -->`n$planMarkdown`n`n<!-- moduleforge:pester:Linux -->`nL`n<!-- /moduleforge:pester:Linux -->`n`n<!-- moduleforge:pester:Windows -->`nW`n<!-- /moduleforge:pester:Windows -->`n`n_footer_"
        & $runOf $body | Should -Be 52
    }

    It 'Should read the plan and the runners from the plan job''s settings' {
        $planMarkdown | Should -BeExactly "<details><summary>📋 Plan: Linux with coverage, Windows</summary>`n`n</details>"
        $runners | Should -Be @('Linux', 'Windows')
    }

    It 'Should replace one runner''s section and leave the rest as they were' {
        $updated = & $setSection $body 'Windows' "### New`nlines"
        & $getSection $updated 'Windows' | Should -BeExactly "### New`nlines"
        & $getSection $updated 'Linux' | Should -BeExactly 'L'
        $updated.Replace("### New`nlines", 'W') | Should -BeExactly $body
    }

    It 'Should keep run numbers past the range of an int, as GitHub''s are' {
        & $runOf (& $newComment 50467289921 '' @('Linux') @{ Linux = 'x' } '') | Should -Be 50467289921
    }

    It 'Should find no section, and no run, in a comment without their markers' {
        & $getSection 'Some other comment' 'Linux' | Should -BeNullOrEmpty
        & $setSection 'Some other comment' 'Linux' 'x' | Should -BeNullOrEmpty
        & $runOf "<!-- Sticky Pull Request CommentpesterResult -->`nold" | Should -Be 0
    }

    It 'Should show a runner that hasn''t finished as running' {
        & $pendingSection 'Linux' 'coverage' | Should -BeExactly "### 🧪 Pester on Linux, with coverage`n⏳ Running"
        & $pendingSection 'macOS' 'other' | Should -BeExactly "### 🧪 Pester on macOS`n⏳ Running"
    }
}

Describe 'A runner''s section in the <Name>' -ForEach $pipelines {
    BeforeAll{
        . ([scriptblock]::Create((& $getMarked $Path 'pester section').Replace('$section = & $renderSection $os $role "$env:JOB_RESULT" $results $plan', '')))
        $passed = @{ result = 'Passed'; passedCount = 10; failedCount = 0; skippedCount = 0; duration = '00:00:12.5'; pesterVersion = '6.3.0'; psVersion = '7.6.0 Core'; osDescription = 'Ubuntu <b>24.04</b> @someone'; details = @{ failed = @(); containers = @(); containerCount = 0; skipped = @() } }
    }

    It 'Should say a runner was cancelled before Pester finished' {
        & $renderSection 'macOS' 'other' 'cancelled' @{} $samplePlan | Should -BeExactly "### 🧪 Pester on macOS`n⚪ Cancelled before Pester finished"
        & $renderSection 'macOS' 'other' 'Canceled' @{} $samplePlan | Should -BeLike '*Cancelled before Pester finished'
    }

    It 'Should say Pester couldn''t finish when there are no results' {
        & $renderSection 'Windows' 'other' 'failure' @{} $samplePlan | Should -BeExactly "### 🧪 Pester on Windows`n❌ Pester couldn't finish the run. Its log says why"
        & $renderSection 'Windows' 'other' 'failure' @{ result = 'not a <result>' } $samplePlan | Should -BeLike '*couldn''t finish the run*'
    }

    It 'Should show coverage only for the coverage runner, against its target' {
        $results = $passed.Clone()
        $results.coverage = 80
        $text = & $renderSection 'Linux' 'coverage' 'success' $results $samplePlan
        $text.StartsWith("### 🧪 Pester on Linux, with coverage`n**Result:** Passed ✅") | Should -BeTrue
        $text.Contains('**Coverage:** 80% 🟡 Below the target, which doesn''t fail the check') | Should -BeTrue
        $text.Contains('**Target:** 85%') | Should -BeTrue
        (& $renderSection 'Windows' 'other' 'success' $results $samplePlan).Contains('Code Coverage') | Should -BeFalse
    }

    It 'Should show failing tests in yellow when that runner''s must-pass setting is off' {
        $failed = $passed.Clone()
        $failed.result = 'Failed'
        (& $renderSection 'Windows' 'other' 'success' $failed $samplePlan).Contains('**Result:** Failed 🟡 Not failing the check, as pesterAdditionalMustPass is off') | Should -BeTrue
        (& $renderSection 'Linux' 'coverage' 'failure' $failed $samplePlan).Contains('**Result:** Failed ❌') | Should -BeTrue
    }

    It 'Should escape the runtime the test job gives, as pull request code wrote it' {
        $text = & $renderSection 'Linux' 'other' 'success' $passed $samplePlan
        $text.Contains("**OS:** Ubuntu &lt;b&gt;24.04&lt;/b&gt; @$([char]0x200B)someone") | Should -BeTrue
        $text.Contains('**PSVersion:** 7.6.0 Core') | Should -BeTrue
    }

    It 'Should never let a value add a section marker of its own' {
        $sneaky = $passed.Clone()
        $sneaky.osDescription = '<!-- /moduleforge:pester:Linux -->'
        (& $renderSection 'Linux' 'other' 'success' $sneaky $samplePlan).Contains('<!--') | Should -BeFalse
    }
}

Describe 'Updating a runner''s section in the <Name>' -ForEach $pipelines {
    BeforeAll{
        $plan = $samplePlan
        . ([scriptblock]::Create((& $getMarked $Path 'pester comment body')))
        $update = [scriptblock]::Create((& $getMarked $Path 'pester comment update'))
        $os = 'Windows'
        $section = "### 🧪 Pester on Windows`n**Result:** Passed ✅"
        $runId = 52
        #The comment as the REST API would keep it, and what was done to it
        $store = @{}
        $findComment = { if($store.Body){ [pscustomobject]@{ id = 7; body = $store.Body } } }
        $readComment = { param($Id) [pscustomobject]@{ id = $Id; body = $store.Body } }
        $writeComment = { param($Id, $Body) $store.Writes++; $store.Body = $Body; if($store.AfterWrite){ $after = $store.AfterWrite; $store.AfterWrite = $null; & $after } }
        $note = { param($Message) $store.Notes += $Message }
        $pending = { param($Run) & $newComment $Run '' @('Linux', 'Windows') @{ Linux = & $pendingSection 'Linux' 'coverage'; Windows = & $pendingSection 'Windows' 'other' } '' }
    }
    BeforeEach{
        $store.Clear()
        $store.Writes = 0
        $store.Notes = @()
        Mock Start-Sleep {}
    }

    It 'Should write its own section once, and leave the others running' {
        $store.Body = & $pending 52
        . $update
        $store.Writes | Should -Be 1
        & $getSection $store.Body 'Windows' | Should -BeExactly $section
        & $getSection $store.Body 'Linux' | Should -BeLike '*⏳ Running'
    }

    It 'Should write it again when another job''s update wrote over it' {
        $store.Body = & $pending 52
        $before = $store.Body
        $store.AfterWrite = { $store.Body = $before }
        . $update
        $store.Writes | Should -Be 2
        & $getSection $store.Body 'Windows' | Should -BeExactly $section
        $store.Notes | Should -Contain 'Another job''s update replaced the Windows results, so they''re written again'
    }

    It 'Should keep the other job''s section when it writes its own again' {
        $store.Body = & $pending 52
        #Linux finished between this job reading the comment and writing it, and its write landed last
        $store.AfterWrite = { $store.Body = & $setSection (& $pending 52) 'Linux' 'Linux done' }
        . $update
        & $getSection $store.Body 'Linux' | Should -BeExactly 'Linux done'
        & $getSection $store.Body 'Windows' | Should -BeExactly $section
    }

    It 'Should leave a newer run''s comment alone' {
        $store.Body = & $pending 53
        . $update
        $store.Writes | Should -Be 0
        $store.Notes | Should -Contain 'A newer run has started, so these results aren''t shown'
    }

    It 'Should leave an earlier run''s comment for this run''s last job' {
        $store.Body = & $pending 51
        . $update
        $store.Writes | Should -Be 0
        $store.Notes | Should -Contain 'The Pester comment is from an earlier run, so the last job writes this one'
    }

    It 'Should leave it to the last job when there''s no comment, or no section for its runner' {
        . $update
        $store.Notes | Should -Contain 'There''s no Pester comment yet, so the last job writes it'
        $store.Body = & $newComment 52 '' @('Linux') @{ Linux = 'x' } ''
        . $update
        $store.Writes | Should -Be 0
        $store.Notes | Should -Contain 'The Pester comment has no section for Windows, so the last job writes it'
    }

    It 'Should stop after a few tries, so two jobs can''t go on writing over each other' {
        $store.Body = & $pending 52
        $before = $store.Body
        $writeComment = { param($Id, $Body) $store.Writes++; $store.Body = $before }
        . $update
        $store.Writes | Should -Be 4
    }
}

Describe 'Starting and finishing the comment in the <Name>' -ForEach $pipelines {
    BeforeAll{
        $plan = $samplePlan
        . ([scriptblock]::Create((& $getMarked $Path 'pester comment body')))
        $start = [scriptblock]::Create((& $getMarked $Path 'pester comment start'))
        $final = [scriptblock]::Create((& $getMarked $Path 'pester comment final'))
        $runId = 52
        $store = @{}
        $findComment = { if($store.Body){ [pscustomobject]@{ id = 7; body = $store.Body } } }
        $writeComment = { param($Id, $Body) $store.Writes++; $store.Body = $Body }
        $postComment = { param($Body) $store.Posts++; $store.Body = $Body }
        $note = { param($Message) $store.Notes += $Message }
        $footer = { param($When) "_$($When)_" }
    }
    BeforeEach{
        $store.Clear()
        $store.Writes = 0
        $store.Posts = 0
        $store.Notes = @()
    }
    AfterAll{
        'SECTION_LINUX', 'SECTION_WINDOWS' | ForEach-Object { Remove-Item -Path "env:$_" -ErrorAction SilentlyContinue }
    }

    It 'Should post the comment with every runner running, when the pull request has none' {
        . $start
        $store.Posts | Should -Be 1
        & $runOf $store.Body | Should -Be 52
        & $getSection $store.Body 'Linux' | Should -BeExactly "### 🧪 Pester on Linux, with coverage`n⏳ Running"
        & $getSection $store.Body 'Windows' | Should -BeExactly "### 🧪 Pester on Windows`n⏳ Running"
        $store.Body.Contains($planMarkdown) | Should -BeTrue
        $store.Body.EndsWith('_Started_') | Should -BeTrue
    }

    It 'Should take over the comment from before, or an earlier run''s' {
        $store.Body = "### 🧪 Pester Test Results on Linux`n<!-- Sticky Pull Request CommentpesterResult -->"
        . $start
        $store.Writes | Should -Be 1
        $store.Posts | Should -Be 0
        & $runOf $store.Body | Should -Be 52
    }

    It 'Should leave a newer run''s comment alone' {
        $store.Body = & $newComment 60 '' @('Linux') @{ Linux = 'newer' } ''
        . $start
        . $final
        $store.Writes | Should -Be 0
        & $runOf $store.Body | Should -Be 60
    }

    It 'Should finish with every section the runners'' jobs made, and say which made none' {
        $store.Body = & $newComment 52 '' @('Linux', 'Windows') @{ Linux = 'running'; Windows = 'running' } ''
        $env:SECTION_LINUX = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("### 🧪 Pester on Linux, with coverage`n**Result:** Passed ✅"))
        $env:SECTION_WINDOWS = ''
        . $final
        $store.Writes | Should -Be 1
        & $getSection $store.Body 'Linux' | Should -BeExactly "### 🧪 Pester on Linux, with coverage`n**Result:** Passed ✅"
        & $getSection $store.Body 'Windows' | Should -BeExactly "### 🧪 Pester on Windows`n⚠️ No results, as the job that shows them didn't finish. The run's log says why"
        $store.Body.EndsWith('_Finished_') | Should -BeTrue
    }

    It 'Should post the whole comment at the end when the first job couldn''t' {
        $env:SECTION_LINUX = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('Linux results'))
        . $final
        $store.Posts | Should -Be 1
        & $getSection $store.Body 'Linux' | Should -BeExactly 'Linux results'
    }
}

Describe 'Sending the comment in the <Name>' -ForEach $pipelines {
    BeforeAll{
        #The pipeline's own values, put back afterwards, as these tests run in the pipelines they test
        $values = @{
            GITHUB_API_URL = 'https://api.github.com'; GITHUB_REPOSITORY = 'example/repo'; PR_NUMBER = '7'
            SYSTEM_TEAMFOUNDATIONCOLLECTIONURI = 'https://dev.azure.com/example/'; SYSTEM_TEAMPROJECTID = 'project-id'
            BUILD_REPOSITORY_NAME = 'Example.Repo'; SYSTEM_PULLREQUEST_PULLREQUESTID = '7'
        }
        $saved = @{}
        foreach($key in $values.Keys){ $saved[$key] = [Environment]::GetEnvironmentVariable($key); [Environment]::SetEnvironmentVariable($key, $values[$key]) }
        . ([scriptblock]::Create((& $getMarked $Path 'pester comment send')))
    }
    AfterAll{
        foreach($key in $saved.Keys){ [Environment]::SetEnvironmentVariable($key, $saved[$key]) }
    }
    BeforeEach{
        $script:calls = [Collections.Generic.List[object]]::new()
        $script:pages = @()
        Mock Invoke-RestMethod {
            $script:calls.Add([pscustomobject]@{ Uri = $Uri; Method = "$Method"; Body = $Body })
            #A page of comments as one array, not one comment at a time, as Invoke-RestMethod gives it
            if("$Method" -eq 'Get' -and $Uri -match '[?&]page=(\d+)'){ Write-Output -NoEnumerate $script:pages[[int]$Matches[1] - 1] }
            elseif("$Method" -eq 'Get' -and $Uri -match '/threads\?'){ [pscustomobject]@{ value = $script:pages } }
            elseif("$Method" -eq 'Get'){ [pscustomobject]@{ id = 7; body = "a`r`nb"; content = "a`r`nb" } }
        }
    }

    It 'Should find its own comment, before the one it takes over from before, and only one it can write to' {
        if($Platform -eq 'GitHub')
        {
            $script:pages = @(
                ,@(
                    [pscustomobject]@{ id = 1; user = @{ type = 'User' }; body = '<!-- moduleforge:pester run=1 --> quoted by someone' }
                    [pscustomobject]@{ id = 2; user = @{ type = 'Bot' }; body = "old`n<!-- Sticky Pull Request CommentpesterResult -->" }
                    [pscustomobject]@{ id = 3; user = @{ type = 'Bot' }; body = "<!-- moduleforge:pester run=5 -->`r`nnew" }
                )
            )
            $found = & $findComment
            $found.id | Should -Be 3
            $found.body | Should -BeExactly "<!-- moduleforge:pester run=5 -->`nnew"
        }else{
            #The thread found by its property, or by the marker the Pester thread started with before
            $script:pages = @(
                [pscustomobject]@{ id = 3; isDeleted = $false; properties = [pscustomobject]@{ 'ModuleForge.lint' = @{ '$value' = 'true' } }; comments = @([pscustomobject]@{ id = 1; content = 'lint' }) }
                [pscustomobject]@{ id = 5; isDeleted = $false; properties = $null; comments = @([pscustomobject]@{ id = 1; content = "<!-- moduleforge:pester -->`r`nold" }, [pscustomobject]@{ id = 2; content = 'a reply' }) }
            )
            $found = & $findComment
            $found.id | Should -Be '5/comments/1'
            $found.body | Should -BeExactly "<!-- moduleforge:pester -->`nold"
        }
    }

    It 'Should take over the comment from before wherever it is, and never one that was deleted' {
        if($Platform -eq 'GitHub')
        {
            $script:pages = @(
                ,@(1..100 | ForEach-Object { [pscustomobject]@{ id = $_; user = @{ type = 'Bot' }; body = 'another report' } })
                ,@([pscustomobject]@{ id = 200; user = @{ type = 'Bot' }; body = "old`n<!-- Sticky Pull Request CommentpesterResult -->" })
            )
            (& $findComment).id | Should -Be 200
            @($script:calls | Where-Object Uri -like '*page=*').Count | Should -Be 2
        }else{
            $script:pages = @([pscustomobject]@{ id = 5; isDeleted = $true; properties = [pscustomobject]@{ 'ModuleForge.pester' = @{ '$value' = 'true' } }; comments = @([pscustomobject]@{ id = 1; content = 'old' }) })
            & $findComment | Should -BeNullOrEmpty
        }
    }

    It 'Should read, edit and post the comment through the platform''s API' {
        & $writeComment $(if($Platform -eq 'GitHub'){ 9 }else{ '5/comments/1' }) 'text'
        & $postComment 'new'
        $script:calls[0].Method | Should -Be 'Patch'
        if($Platform -eq 'GitHub')
        {
            $script:calls[0].Uri | Should -Be 'https://api.github.com/repos/example/repo/issues/comments/9'
            ($script:calls[0].Body | ConvertFrom-Json).body | Should -Be 'text'
            $script:calls[1].Uri | Should -Be 'https://api.github.com/repos/example/repo/issues/7/comments'
            (& $readComment 9).body | Should -BeExactly "a`nb"
        }else{
            $script:calls[0].Uri | Should -Be 'https://dev.azure.com/example/project-id/_apis/git/repositories/Example.Repo/pullRequests/7/threads/5/comments/1?api-version=7.1'
            ($script:calls[0].Body | ConvertFrom-Json).content | Should -Be 'text'
            $sent = $script:calls[1].Body | ConvertFrom-Json
            $sent.properties.'ModuleForge.pester' | Should -Be 'true'
            $sent.status | Should -Be 'active'
            $sent.comments[0].content | Should -Be 'new'
            (& $readComment '5/comments/1').body | Should -BeExactly "a`nb"
        }
    }
}

Describe 'Who can do what in the <Name>' -ForEach $pipelines {
    BeforeAll{
        $lines = (Get-Content -Path $Path -Raw) -split '\r?\n'
        #Each job's lines, by its name
        $jobs = [ordered]@{}
        $pattern = if($Platform -eq 'GitHub'){ '^  ([A-Za-z]+):\s*$' }else{ '^\s+- job: (\S+)' }
        $name = $null
        foreach($line in $lines)
        {
            if($line -match $pattern){ $name = $Matches[1]; $jobs[$name] = [Collections.Generic.List[string]]::new() }
            if($name){ $jobs[$name].Add($line) }
        }
        $text = @{}
        foreach($key in $jobs.Keys){ $text[$key] = $jobs[$key] -join "`n" }
    }

    It 'Should give the jobs that run the pull request''s code nothing to write with' {
        $testJobs = @($text.Keys | Where-Object { $_ -like 'pesterLinux' -or $_ -like 'pesterWindows' -or $_ -like 'pesterMacOS' -or $_ -like 'Pester_*' })
        $testJobs.Count | Should -Be $(if($Platform -eq 'GitHub'){ 3 }else{ 1 })
        foreach($job in $testJobs)
        {
            $text[$job] | Should -Not -Match 'pull-requests: write|AccessToken' -Because "$job runs the pull request's code"
            if($Platform -eq 'GitHub'){ $text[$job] | Should -Match 'permissions:\s*\n\s*contents: read' }
        }
    }

    It 'Should never check out code in a job that can write to the pull request' {
        $writers = @($text.Keys | Where-Object { $text[$_] -match 'pull-requests: write|System\.AccessToken' -and $_ -ne 'Plan' })
        $writers.Count | Should -BeGreaterThan 2
        foreach($job in $writers){ $text[$job] | Should -Not -Match 'actions/checkout|checkout: self' -Because "$job can write to the pull request" }
    }

    It 'Should read the test jobs'' results from the environment, never in script text' {
        @($lines | Where-Object { $_ -match 'outputs\.results|RunPester\.results' }) | ForEach-Object { $_.Trim() | Should -Match '^(RESULTS|results):' }
    }

    It 'Should make every runner''s jobs from one set of steps' {
        if($Platform -eq 'GitHub')
        {
            $text.pesterWindows | Should -Match 'steps: \*pesterSteps'
            $text.pesterMacOS | Should -Match 'outputs: \*pesterOutputs'
            $text.pesterCommentWindows | Should -Match 'steps: \*pesterCommentSteps'
            $text.pesterCommentMacOS | Should -Match 'steps: \*pesterCommentSteps'
        }else{
            (Get-Content -Path $Path -Raw) | Should -Match '- \$\{\{ each agent in parameters\.pesterAgents \}\}:\s*\n\s*- job: Pester_\$\{\{ agent\.name \}\}'
        }
    }

    It 'Should keep the comment jobs from failing the run' {
        foreach($job in @($text.Keys | Where-Object { $_ -like '*omment*' -and $_ -notlike '*Coverage*' }))
        {
            $text[$job] | Should -Match '(continue-on-error|continueOnError): true' -Because "$job only posts the comment"
        }
    }
}