# NOTE: This lives in the dedicated /tests folder as what it tests is inline script in the Build Test templates
# (source/resource), which are not discovered alongside functions. The scripts are read out of the templates,
# so these tests run exactly what ships.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $githubTemplate = join-path -path $projectRoot -childPath 'source/resource/github/workflows/buildTest.yml.example'
    $azdTemplate = join-path -path $projectRoot -childPath 'source/resource/azureDevOps/pipelines/buildTest.yml.example'

    #Reads a block scalar (key: |) out of a template, starting at the first line matching BlockPattern after
    #the line matching AnchorPattern (or before it, with -Before), and writes it to a script file
    function Get-TemplateScript
    {
        PARAM([string]$Path,[string]$AnchorPattern,[string]$BlockPattern,[switch]$Before)
        $lines = Get-Content -Path $Path
        $anchor = 0..($lines.Count - 1) | Where-Object { $lines[$_] -match $AnchorPattern } | Select-Object -First 1
        if($null -eq $anchor){ throw "No line matching $AnchorPattern in $Path" }
        $range = if($Before){ $anchor..0 }else{ $anchor..($lines.Count - 1) }
        $blockStart = $range | Where-Object { $lines[$_] -match $BlockPattern } | Select-Object -First 1
        if($null -eq $blockStart){ throw "No block matching $BlockPattern near $AnchorPattern in $Path" }
        #The key's own column: in '- pwsh: |' that's after the dash, where the step's other keys (displayName:) start
        $keyLine = $lines[$blockStart]
        $keyIndent = $keyLine.Length - ($keyLine.TrimStart() -replace '^-\s+','').Length
        $body = [System.Collections.Generic.List[string]]::new()
        for($i = $blockStart + 1; $i -lt $lines.Count; $i++)
        {
            $line = $lines[$i]
            if($line.Trim() -and ($line.Length - $line.TrimStart().Length) -le $keyIndent){ break }
            $body.Add($line)
        }
        $indent = ($body | Where-Object { $_.Trim() } | ForEach-Object { $_.Length - $_.TrimStart().Length } | Measure-Object -Minimum).Minimum
        $scriptPath = Join-Path $TestDrive "$([guid]::NewGuid().Guid).ps1"
        ($body | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ '' } }) -join "`n" | Set-Content -Path $scriptPath -Encoding utf8
        $scriptPath
    }

    $releaseNotesScript = Get-TemplateScript -Path $githubTemplate -AnchorPattern 'name: Write the Build Test section in the release notes' -BlockPattern '^\s*run: \|\s*$'
    $azdSummaryScript = Get-TemplateScript -Path $azdTemplate -AnchorPattern "displayName: 'Add the Build Test summary to the run'" -BlockPattern '^\s*- pwsh: \|\s*$' -Before

    $githubEnv = 'GH_TOKEN','JOB_RESULT','MODULE_VERSION','MF_VERSION','TEST_RESULT','PASSED','FAILED','TOTAL','FAILED_FILES','GITHUB_SERVER_URL','GITHUB_REPOSITORY','GITHUB_RUN_ID','GITHUB_RUN_ATTEMPT','GITHUB_API_URL'
    $azdEnv = 'BUILDTEST_MODULE_VERSION','BUILDTEST_MF_VERSION','BUILDTEST_RESULT','BUILDTEST_PASSED','BUILDTEST_FAILED','BUILDTEST_TOTAL','BUILDTEST_FAILED_FILES','AGENT_JOBSTATUS','AGENT_TEMPDIRECTORY'

    function Add-TestEnvironment
    {
        PARAM([hashtable]$Values)
        foreach($name in $Values.Keys){ Set-Item -Path "env:$name" -Value $Values[$name] }
    }
    function Clear-TestEnvironment
    {
        PARAM([string[]]$Name)
        foreach($item in $Name){ Remove-Item -Path "env:$item" -ErrorAction Ignore }
    }

    #The body the Patch call sent, read from the call Pester recorded. Empty for the call that reads the release
    $patchedBody = { param($Body) if($Body){ ($Body | ConvertFrom-Json).body } }
}

Describe 'Build Test templates - wiring' {
    It 'Should declare every output the releaseNotes job reads, and set each one in the test step' {
        $template = Get-Content -Path $githubTemplate -Raw
        $read = [regex]::Matches($template, 'needs\.buildTest\.outputs\.([a-z_]+)').ForEach{ $_.Groups[1].Value } | Sort-Object -Unique
        $read | Should -Not -BeNullOrEmpty
        foreach($output in $read)
        {
            $template | Should -Match "(?m)^\s+$($output): \`$\{\{ steps\.tests\.outputs\.$output \}\}"
            $template | Should -Match "`"$output="
        }
    }

    It 'Should give only the releaseNotes job write access, and run none of the module code in it' {
        $template = (Get-Content -Path $githubTemplate -Raw) -replace "`r",''
        #The YAML only, as the header comment describes the permissions too
        $jobs = $template.Substring($template.IndexOf("`njobs:"))
        $releaseNotesStart = $jobs.IndexOf("`n  releaseNotes:")
        $releaseNotesJob = $jobs.Substring($releaseNotesStart)
        $releaseNotesJob | Should -Match 'contents: write'
        #Its only checkout is the settings file
        ([regex]::Matches($releaseNotesJob, 'actions/checkout')).Count | Should -Be 1
        $releaseNotesJob | Should -Match 'sparse-checkout: moduleForgeConfig\.xml'
        $releaseNotesJob | Should -Match 'sparse-checkout-cone-mode: false'
        $releaseNotesJob | Should -Match 'persist-credentials: false'
        $releaseNotesJob | Should -Not -Match 'Install-PSResource|Import-Module|Invoke-Pester'
        $jobs.Substring(0, $releaseNotesStart) | Should -Not -Match 'contents: write'
    }

    It 'Should set every variable the Azure DevOps summary step reads' {
        $template = Get-Content -Path $azdTemplate -Raw
        foreach($variable in ($azdEnv | Where-Object { $_ -like 'BUILDTEST_*' }))
        {
            $template | Should -Match "task\.setvariable variable=$variable\]"
        }
    }
}

Describe 'Build Test release notes (GitHub)' {
    BeforeEach {
        Add-TestEnvironment @{
            GH_TOKEN = 'token'; JOB_RESULT = 'success'; MODULE_VERSION = '1.2.3-prev004'; MF_VERSION = '1.5.0-prev006'
            TEST_RESULT = 'Passed'; PASSED = '5'; FAILED = '0'; TOTAL = '5'; FAILED_FILES = '0'
            GITHUB_SERVER_URL = 'https://github.com'; GITHUB_REPOSITORY = 'owner/repo'; GITHUB_RUN_ID = '42'; GITHUB_RUN_ATTEMPT = '1'; GITHUB_API_URL = 'https://api.github.com'
        }
        $releaseBody = 'My release notes'
        Mock Invoke-RestMethod -ParameterFilter { $Method -ne 'Patch' } -MockWith { [PSCustomObject]@{ id = 7; body = $releaseBody } }
        Mock Invoke-RestMethod -ParameterFilter { $Method -eq 'Patch' } -MockWith { }
        #The job reads ./moduleForgeConfig.xml from its sparse checkout, so each test runs in its own folder
        $projectFolder = Join-Path $TestDrive ([guid]::NewGuid().Guid)
        $null = New-Item -ItemType Directory -Path $projectFolder
        Push-Location $projectFolder
    }
    AfterEach {
        Pop-Location
        Clear-TestEnvironment $githubEnv
    }

    It 'Should leave the release notes alone when buildTestReleaseNotes is off' {
        [PSCustomObject]@{ moduleName = 'TestModule'; buildTestReleaseNotes = $false } | Export-Clixml -Path ./moduleForgeConfig.xml
        & $releaseNotesScript 6>$null
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }

    It 'Should write the section when buildTestReleaseNotes is on' {
        [PSCustomObject]@{ moduleName = 'TestModule'; buildTestReleaseNotes = $true } | Export-Clixml -Path ./moduleForgeConfig.xml
        & $releaseNotesScript 6>$null
        Should -Invoke Invoke-RestMethod -ParameterFilter { $Method -eq 'Patch' } -Times 1 -Exactly
    }

    It 'Should write the section for a config made before the setting existed' {
        [PSCustomObject]@{ moduleName = 'TestModule' } | Export-Clixml -Path ./moduleForgeConfig.xml
        & $releaseNotesScript 6>$null
        Should -Invoke Invoke-RestMethod -ParameterFilter { $Method -eq 'Patch' } -Times 1 -Exactly
    }

    It 'Should add a passing section to the end of the tested version''s notes' {
        & $releaseNotesScript 6>$null
        Should -Invoke Invoke-RestMethod -ParameterFilter { $Uri -like '*/releases/tags/v1.2.3-prev004' } -Times 1 -Exactly
        Should -Invoke Invoke-RestMethod -ParameterFilter { $Method -eq 'Patch' -and $Uri -like '*/releases/7' } -Times 1 -Exactly
        Should -Invoke Invoke-RestMethod -ParameterFilter {
            $body = & $patchedBody $Body
            $body -like "My release notes`n`n<!-- buildtest:start -->*" -and
            $body -like '*Passed**: 5 of 5 tests passed*' -and
            $body -like '*Built with ModuleForge 1.5.0-prev006*' -and
            $body.Contains('[run 42](https://github.com/owner/repo/actions/runs/42/attempts/1)') -and
            $body -like '*<!-- buildtest:end -->'
        } -Times 1 -Exactly
    }

    It 'Should replace only its own section, keeping the notes around it' {
        $releaseBody = "Before`n<!-- buildtest:start -->`nold result`n<!-- buildtest:end -->`nAfter"
        $env:GITHUB_RUN_ATTEMPT = '2'
        & $releaseNotesScript 6>$null
        Should -Invoke Invoke-RestMethod -ParameterFilter {
            $body = & $patchedBody $Body
            $body -like "Before`n<!-- buildtest:start -->*<!-- buildtest:end -->`nAfter" -and
            $body -notlike '*old result*' -and
            ([regex]::Matches($body, 'buildtest:start')).Count -eq 1 -and
            $body -like '*run 42, attempt 2*'
        } -Times 1 -Exactly
    }

    It 'Should leave a commit''s line that quotes both markers as it is, and add its section at the end' {
        $quoting = '- fix(Build Test): reads `<!-- buildtest:start -->` and `<!-- buildtest:end -->` only on their own lines'
        $releaseBody = "## Bug Fixes`n`n$quoting`n- fix: something else"
        & $releaseNotesScript 6>$null
        Should -Invoke Invoke-RestMethod -ParameterFilter {
            #As text, as the request that reads the release has no body, and these are method calls
            $body = "$(& $patchedBody $Body)"
            $body.StartsWith("## Bug Fixes`n`n$quoting`n- fix: something else`n`n<!-- buildtest:start -->`n## Build Test") -and
            $body -like '*Passed**: 5 of 5 tests passed*' -and
            $body.EndsWith('<!-- buildtest:end -->')
        } -Times 1 -Exactly
    }

    It 'Should replace its own section, not the text between a quoted marker and it, with <name> line endings' -ForEach @(
        @{ name = 'LF'; newLine = "`n" }
        @{ name = 'CRLF'; newLine = "`r`n" }
    ) {
        $quoting = '- fix: `<!-- buildtest:start -->` quoted in a subject'
        $releaseBody = @('## Bug Fixes', '', $quoting, '- fix: kept', '', '<!-- buildtest:start -->', 'old result', '<!-- buildtest:end -->', 'After') -join $newLine
        & $releaseNotesScript 6>$null
        Should -Invoke Invoke-RestMethod -ParameterFilter {
            $body = "$(& $patchedBody $Body)"
            $body.StartsWith((@('## Bug Fixes', '', $quoting, '- fix: kept', '', '<!-- buildtest:start -->') -join $newLine)) -and
            $body -notlike '*old result*' -and
            $body -like '*Passed**: 5 of 5 tests passed*' -and
            $body.TrimEnd().EndsWith('After')
        } -Times 1 -Exactly
    }

    It 'Should report a failure, with its counts and test files that failed to load' {
        Add-TestEnvironment @{ JOB_RESULT = 'failure'; TEST_RESULT = 'Failed'; PASSED = '5'; FAILED = '2'; TOTAL = '7'; FAILED_FILES = '1' }
        & $releaseNotesScript 6>$null
        Should -Invoke Invoke-RestMethod -ParameterFilter {
            (& $patchedBody $Body) -like '*Failed**: 2 of 7 tests failed against the published module, and 1 test files failed to load.*'
        } -Times 1 -Exactly
    }

    It 'Should say the tests did not finish when there is no result' {
        Add-TestEnvironment @{ JOB_RESULT = 'failure' }
        Clear-TestEnvironment 'TEST_RESULT','PASSED','FAILED','TOTAL','FAILED_FILES','MF_VERSION'
        & $releaseNotesScript 6>$null
        Should -Invoke Invoke-RestMethod -ParameterFilter {
            $body = & $patchedBody $Body
            $body -like '*Did not finish*' -and $body -like '*Built with ModuleForge unknown*'
        } -Times 1 -Exactly
    }

    It 'Should not report a pass when the job failed' {
        Add-TestEnvironment @{ JOB_RESULT = 'failure' }
        & $releaseNotesScript 6>$null
        Should -Invoke Invoke-RestMethod -ParameterFilter { (& $patchedBody $Body) -like '*Did not finish*' } -Times 1 -Exactly
    }

    It 'Should use only values of the expected shape, as they come from the tested module' {
        Add-TestEnvironment @{ MF_VERSION = '1.0.0 [click](https://example.com) @someone'; PASSED = '5<script>'; TOTAL = '-3'; TEST_RESULT = 'Passed' }
        & $releaseNotesScript 6>$null
        Should -Invoke Invoke-RestMethod -ParameterFilter {
            $body = & $patchedBody $Body
            $body -like '*Built with ModuleForge unknown*' -and
            $body -like '*Passed**: 0 of 0 tests passed*' -and
            $body -notlike '*example.com*' -and $body -notlike '*someone*' -and $body -notlike '*<script>*'
        } -Times 1 -Exactly
    }

    It 'Should not touch any release when the tested version does not look like a version' {
        $env:MODULE_VERSION = '1.0.0/../../evil'
        & $releaseNotesScript 6>$null
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }

    It 'Should not fail when the version has no release' {
        Mock Invoke-RestMethod -ParameterFilter { $Method -ne 'Patch' } -MockWith { throw 'Not Found' }
        { & $releaseNotesScript 6>$null } | Should -Not -Throw
        Should -Invoke Invoke-RestMethod -ParameterFilter { $Method -eq 'Patch' } -Times 0 -Exactly
    }
}

Describe 'Build Test summary (Azure DevOps)' {
    BeforeEach {
        $summaryFolder = Join-Path $TestDrive ([guid]::NewGuid().Guid)
        $null = New-Item -ItemType Directory -Path $summaryFolder
        Add-TestEnvironment @{
            BUILDTEST_MODULE_VERSION = '1.2.3'; BUILDTEST_MF_VERSION = '1.5.0-prev006'; BUILDTEST_RESULT = 'Passed'
            BUILDTEST_PASSED = '5'; BUILDTEST_FAILED = '0'; BUILDTEST_TOTAL = '5'; BUILDTEST_FAILED_FILES = '0'
            AGENT_JOBSTATUS = 'Succeeded'; AGENT_TEMPDIRECTORY = $summaryFolder
        }
        $summaryPath = Join-Path $summaryFolder 'buildTest-summary.md'
    }
    AfterEach {
        Clear-TestEnvironment $azdEnv
    }

    It 'Should upload a passing summary' {
        $output = & $azdSummaryScript
        $output | Should -Be "##vso[task.uploadsummary]$summaryPath"
        $summary = Get-Content -Path $summaryPath -Raw
        $summary | Should -BeLike '*Passed**: 5 of 5 tests passed*'
        $summary | Should -BeLike '*Module version 1.2.3*'
        $summary | Should -BeLike '*Built with ModuleForge 1.5.0-prev006*'
    }

    It 'Should report a failure, with its counts' {
        Add-TestEnvironment @{ BUILDTEST_RESULT = 'Failed'; BUILDTEST_FAILED = '2'; BUILDTEST_TOTAL = '7'; AGENT_JOBSTATUS = 'Failed' }
        $null = & $azdSummaryScript
        Get-Content -Path $summaryPath -Raw | Should -BeLike '*Failed**: 2 of 7 tests failed*'
    }

    It 'Should say the tests did not finish when there is no result' {
        Clear-TestEnvironment 'BUILDTEST_RESULT','BUILDTEST_PASSED','BUILDTEST_FAILED','BUILDTEST_TOTAL','BUILDTEST_FAILED_FILES','BUILDTEST_MF_VERSION'
        $env:AGENT_JOBSTATUS = 'Failed'
        $null = & $azdSummaryScript
        $summary = Get-Content -Path $summaryPath -Raw
        $summary | Should -BeLike '*Did not finish*'
        $summary | Should -BeLike '*Built with ModuleForge unknown*'
    }

    It 'Should use only values of the expected shape' {
        Add-TestEnvironment @{ BUILDTEST_MF_VERSION = '1.0.0 [click](https://example.com)'; BUILDTEST_MODULE_VERSION = '##vso[task.setvariable]x' }
        $null = & $azdSummaryScript
        $summary = Get-Content -Path $summaryPath -Raw
        $summary | Should -Not -BeLike '*example.com*'
        $summary | Should -Not -BeLike '*##vso*'
        $summary | Should -BeLike '*Module version unknown*'
    }
}
