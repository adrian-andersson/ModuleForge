# NOTE: This lives in the dedicated /tests folder as what it checks is the Pester pipeline templates
# (source/resource), and ModuleForge's own copy, which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $pipelines = @(
        @{ Name = 'GitHub template'; Path = Join-Path $projectRoot 'source/resource/github/workflows/pesterTest.yml'; WarningPrefix = '::warning title=Coverage::'; ErrorPrefix = '::error title=Coverage::' }
        @{ Name = 'Azure DevOps template'; Path = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines/pesterTest.yml'; WarningPrefix = '##vso[task.logissue type=warning]'; ErrorPrefix = '##vso[task.logissue type=error]' }
        @{ Name = 'ModuleForge''s own workflow'; Path = Join-Path $projectRoot '.github/workflows/pesterTest.yml'; WarningPrefix = '::warning title=Coverage::'; ErrorPrefix = '::error title=Coverage::' }
    )
    #Every pipeline's path with each, as the first test to need a result runs the cases for all of them at once
    $allPaths = @($pipelines.Path)
    foreach($pipeline in $pipelines){ $pipeline.AllPaths = $allPaths }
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
    #A script block from its opening line to the brace at the same indent that closes it, without its indent
    $getBlock = {
        param([string]$Path, [string]$First)
        $lines = (Get-Content -Path $Path -Raw) -split '\r?\n'
        $start = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq $First })
        if($start -lt 0){ throw "No line $First in $Path" }
        $indent = $lines[$start].Length - $lines[$start].TrimStart().Length
        $end = [array]::FindIndex($lines, $start + 1, [Predicate[string]]{ param($l) $l -eq "$(' ' * $indent)}" })
        ($lines[$start..$end] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"
    }
    $folder = Join-Path ([IO.Path]::GetTempPath()) "mfPesterSettings-$([guid]::NewGuid().Guid.Substring(0,8))"
    $null = New-Item -ItemType Directory -Path $folder -Force

    #Starting pwsh takes far longer than any case here, so each kind of check runs its cases, for every pipeline, in one
    #process, the first time a test needs one, and each test reads its own result from $shared
    . (Join-Path $PSScriptRoot 'fixtures/CaseBatchFixture.ps1')
    $shared = @{}
    $quote = { param([string]$Text) "'$($Text.Replace("'", "''"))'" }
}

AfterAll{
    Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'The test settings the <Name> reads' -ForEach $pipelines {
    BeforeAll{
        if(!$shared.settings)
        {
            #The configs the tests below read the settings for, by name
            $configs = [ordered]@{
                defaults = [PSCustomObject]@{ moduleName = 'Defaults' }
                set = [PSCustomObject]@{
                    moduleName = 'Set'; pesterCoverageRunner = 'windows'; pesterAdditionalRunners = [string[]]@('MACOS', 'Linux', 'macOS')
                    pesterCoverageTestsMustPass = $false; pesterAdditionalMustPass = $false; coverageTarget = 85; coverageMustPass = $true
                    fileCoverageTarget = 0; fileCoverageMustPass = $true; noFilesWithZeroCoverage = $true
                }
                none = [PSCustomObject]@{ moduleName = 'None'; pesterCoverageRunner = 'None'; pesterAdditionalRunners = [string[]]@('Windows') }
                twice = [PSCustomObject]@{ moduleName = 'Twice'; pesterCoverageRunner = 'Linux'; pesterAdditionalRunners = [string[]]@('linux', 'Windows') }
                nothing = [PSCustomObject]@{ moduleName = 'Nothing'; pesterCoverageRunner = 'None' }
                #As ModuleForge 1.6.0 saved a project with no additional runners
                emptyObject = [PSCustomObject]@{ moduleName = 'EmptyObject'; pesterAdditionalRunners = [PSCustomObject]@{} }
                hashtable = @{ moduleName = 'Hashtable'; coverageTarget = 90; coverageMustPass = $true }
                badRunner = [PSCustomObject]@{ moduleName = 'Bad'; pesterAdditionalRunners = [string[]]@('FreeBSD') }
                badTarget = [PSCustomObject]@{ moduleName = 'Bad'; coverageTarget = 101 }
            }
            $shared.settings = Invoke-MFTestCaseBatch -Folder $folder -Name 'settings' -Case @(foreach($at in 0..($AllPaths.Count - 1))
            {
                $settingsBlock = & $getMarked $AllPaths[$at] 'test settings'
                foreach($config in $configs.Keys)
                {
                    $dir = Join-Path $folder "settings/$at/$config"
                    $null = New-Item -ItemType Directory -Path $dir -Force
                    $configs[$config] | Export-Clixml -LiteralPath (Join-Path $dir 'moduleForgeConfig.xml')
                    @{ Key = "$at/$config"; Location = $dir; Script = "$settingsBlock`n`$settings" }
                }
            })
        }
        $index = [array]::IndexOf($AllPaths, $Path)
        #What this pipeline's block gives for a config above: the settings in value, or the error it stops with
        $plan = { param([string]$Config) $shared.settings."$index/$Config" }
    }

    It 'Should read the settings from the branch a pull request merges into, not the pull request' {
        $text = Get-Content -Path $Path -Raw
        #GitHub checks out only the settings file from the base commit. Azure DevOps checks out nothing, reading it through the API
        $expected = if($Name -like 'Azure*'){ @('SYSTEM_PULLREQUEST_TARGETBRANCH', '/items?path=/moduleForgeConfig.xml') }
            else{ @('ref: ${{ github.event.pull_request.base.sha || github.sha }}', 'sparse-checkout: moduleForgeConfig.xml') }
        foreach($line in $expected){ $text.Contains($line) | Should -BeTrue -Because "it should have $line" }
    }

    It 'Should give what the template did before the settings, for a config without them' {
        $settings = (& $plan 'defaults').value
        $settings.coverageOS | Should -Be 'Linux'
        $settings.additionalOS | Should -BeNullOrEmpty
        $settings.runners | Should -Be 'Linux'
        $settings.LinuxRole | Should -Be 'coverage'
        $settings.WindowsRole | Should -Be 'none'
        $settings.macOSRole | Should -Be 'none'
        $settings.coverageTestsMustPass | Should -Be 'true'
        $settings.additionalMustPass | Should -Be 'true'
        $settings.coverageTarget | Should -Be 75
        $settings.coverageMustPass | Should -Be 'false'
        $settings.fileCoverageTarget | Should -Be 75
        $settings.fileCoverageMustPass | Should -Be 'false'
        $settings.noFilesWithZeroCoverage | Should -Be 'false'
    }

    It 'Should read the settings, with runner names in any case, once each' {
        $settings = (& $plan 'set').value
        $settings.coverageOS | Should -BeExactly 'Windows'
        $settings.additionalOS | Should -BeExactly 'macOS,Linux'
        $settings.runners | Should -BeExactly 'Windows,macOS,Linux'
        $settings.WindowsRole | Should -Be 'coverage'
        $settings.macOSRole | Should -Be 'other'
        $settings.LinuxRole | Should -Be 'other'
        $settings.coverageTestsMustPass | Should -Be 'false'
        $settings.additionalMustPass | Should -Be 'false'
        $settings.coverageTarget | Should -Be 85
        $settings.coverageMustPass | Should -Be 'true'
        $settings.fileCoverageTarget | Should -Be 0
        $settings.fileCoverageMustPass | Should -Be 'true'
        $settings.noFilesWithZeroCoverage | Should -Be 'true'
    }

    It 'Should give no coverage runner for None, and one additional runner' {
        $settings = (& $plan 'none').value
        $settings.coverageOS | Should -BeNullOrEmpty
        $settings.additionalOS | Should -Be 'Windows'
        $settings.runners | Should -Be 'Windows'
        $settings.LinuxRole | Should -Be 'none'
        $settings.WindowsRole | Should -Be 'other'
    }

    It 'Should leave the coverage runner out of the other runners, as it already runs every test' {
        $settings = (& $plan 'twice').value
        $settings.additionalOS | Should -Be 'Windows'
        $settings.runners | Should -Be 'Linux,Windows'
        $settings.LinuxRole | Should -Be 'coverage'
    }

    It 'Should give no runners when coverage is None and there are no others' {
        $settings = (& $plan 'nothing').value
        $settings.runners | Should -BeNullOrEmpty
        @($settings.LinuxRole, $settings.WindowsRole, $settings.macOSRole) | Should -Be @('none', 'none', 'none')
    }

    It 'Should read a config saved from a hashtable' {
        $settings = (& $plan 'hashtable').value
        $settings.coverageTarget | Should -Be 90
        $settings.coverageMustPass | Should -Be 'true'
    }

    It 'Should run on the coverage runner alone for the empty object ModuleForge 1.6.0 saved in place of an empty list' {
        $result = & $plan 'emptyObject'
        $result.error | Should -BeNullOrEmpty
        $result.value.runners | Should -Be 'Linux'
    }

    It 'Should stop, naming the setting, for a runner it doesn''t know or a target that isn''t a percent' {
        $badRunner = & $plan 'badRunner'
        $badRunner.error | Should -BeLike "*pesterAdditionalRunners names 'FreeBSD'*"
        $badRunner.value | Should -BeNullOrEmpty
        $badTarget = & $plan 'badTarget'
        $badTarget.error | Should -BeLike "*coverageTarget is '101'*"
        $badTarget.value | Should -BeNullOrEmpty
    }
}

Describe 'The settings block' -ForEach @{ Paths = @($pipelines.Path) } {
    It 'Should be the same in every Pester pipeline, so they read the settings alike' {
        $blocks = @($Paths.ForEach{ & $getMarked $_ 'test settings' })
        $blocks | Select-Object -Unique | Should -HaveCount 1
    }
}

Describe 'Coverage by file in the <Name>' -ForEach $pipelines {
    BeforeAll{
        if(!$shared.fileCoverage)
        {
            #Get-Thing fully covered, Get-Half partly, Get-Unused never run, and Data with no commands at all
            $project = Join-Path $folder 'files'
            $null = New-Item -ItemType Directory -Path (Join-Path $project 'source/public'), (Join-Path $project 'source/private') -Force
            'function Get-Thing { 1 }' | Set-Content (Join-Path $project 'source/public/Get-Thing.ps1')
            'function Get-Half { param($Two) if($Two){ 2 }else{ 1 } }' | Set-Content (Join-Path $project 'source/public/Get-Half.ps1')
            'function Get-Unused { 3 }' | Set-Content (Join-Path $project 'source/private/Get-Unused.ps1')
            '#Only a comment, so nothing to measure' | Set-Content (Join-Path $project 'source/private/Data.ps1')
            @(
                "BeforeAll{ . (Join-Path `$PSScriptRoot 'Get-Thing.ps1'); . (Join-Path `$PSScriptRoot 'Get-Half.ps1') }"
                "Describe 'Things' { It 'Should run' { Get-Thing | Should -Be 1; Get-Half | Should -Be 1 } }"
            ) | Set-Content (Join-Path $project 'source/public/Get-Thing.Tests.ps1')
            #One real Pester run, in another process, so this one isn't disturbed. Each pipeline's lines then read it
            $pesterRun = @(
                "Set-Location -LiteralPath $(& $quote $project)"
                "`$pesterConfigHash = @{ Run = @{ Path = './source'; PassThru = `$true }; CodeCoverage = @{ Enabled = `$true; Path = @('./source/public', './source/private') }; Output = @{ Verbosity = 'None' } }"
                "`$pesterCapture = Invoke-Pester -Configuration (New-PesterConfiguration -Hashtable `$pesterConfigHash)"
                "`$fileTarget = 75"
            ) -join "`n"
            $shared.fileCoverage = Invoke-MFTestCaseBatch -Folder $folder -Name 'fileCoverage' -Before $pesterRun -Case @(foreach($at in 0..($AllPaths.Count - 1))
            {
                $relative = "$((Get-Content -Path $AllPaths[$at]) | Where-Object { $_.TrimStart().StartsWith('$relative = ') } | Select-Object -First 1)".Trim()
                @{ Key = "$at"; Location = $project; Script = "$relative`n$(& $getMarked $AllPaths[$at] 'coverage by file')`n`$fileCoverage" }
            })
        }
        $block = & $getMarked $Path 'coverage by file'
        $fileCoverage = $shared.fileCoverage."$([array]::IndexOf($AllPaths, $Path))".value
    }

    It 'Should never round coverage up to 100%, and rounds the rest as before' {
        $line = [regex]::Match((& $getMarked $Path 'coverage by file'), '(?m)^\s*\$roundPercent = .*$').Value
        . ([scriptblock]::Create($line))
        & $roundPercent 99.96 0 | Should -Be 99
        & $roundPercent 99.96 1 | Should -Be 99.9
        & $roundPercent 100 0 | Should -Be 100
        & $roundPercent 84.6 0 | Should -Be 85
        & $roundPercent 0 1 | Should -Be 0
        (Get-Content -LiteralPath $Path -Raw).Contains('$outputs.coverage = & $roundPercent $pesterCapture.CodeCoverage.CoveragePercent 0') | Should -BeTrue
    }

    It 'Should give the three least covered, with their commands and percent' {
        $fileCoverage.leastCovered.file | Should -Be @('source/private/Get-Unused.ps1', 'source/public/Get-Half.ps1', 'source/public/Get-Thing.ps1')
        $fileCoverage.leastCovered.percent | Should -Be @(0, 66.7, 100)
        $fileCoverage.leastCovered[1].executed | Should -Be 2
        $fileCoverage.leastCovered[1].commands | Should -Be 3
    }

    It 'Should give the average, how many are below the target, and those at 0%' {
        $fileCoverage.average | Should -Be 55.6
        $fileCoverage.belowTarget | Should -Be 2
        $fileCoverage.measured | Should -Be 3
        $fileCoverage.atZero | Should -Be 'source/private/Get-Unused.ps1'
        $fileCoverage.atZeroCount | Should -Be 1
    }

    It 'Should read no setting from the environment, which the tests it follows can change, as ModuleForge''s own do' {
        $block | Should -Not -Match '\$env:'
        (& $getMarked $Path 'pester outputs') | Should -Not -Match '\$env:'
        $lines = (Get-Content -Path $Path -Raw) -split '\r?\n'
        $run = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim().StartsWith('Invoke-Pester -Configuration') })
        foreach($read in '$plan = ConvertFrom-Json -InputObject "$env:PLAN" -AsHashtable', '$fileTarget = [int]$plan.fileCoverageTarget', '$toolSources = "$env:MF_TEST_MODULE_SOURCES"')
        {
            $at = [array]::FindLastIndex($lines, $run, [Predicate[string]]{ param($l) $l.Trim() -eq $read })
            $at | Should -BeGreaterThan -1 -Because "the test step should read $read"
            $at | Should -BeLessThan $run
        }
    }

    It 'Should list a file with nothing to measure apart, and leave it out of every figure' {
        $fileCoverage.nothingToMeasure | Should -Be 'source/private/Data.ps1'
        $fileCoverage.nothingToMeasureCount | Should -Be 1
        $fileCoverage.leastCovered.file | Should -Not -Contain 'source/private/Data.ps1'
    }
}

Describe 'Coverage by file in the <Name> comment' -ForEach $pipelines {
    BeforeAll{
        . ([scriptblock]::Create((& $getBlock $Path '$cell = {')))
        . ([scriptblock]::Create((((Get-Content -Path $Path) | Where-Object { $_.TrimStart().StartsWith('$number = ') } | Select-Object -First 1).Trim())))
        $render = [scriptblock]::Create((& $getMarked $Path 'coverage by file comment'))
        #What the comment shows for this coverage, with these settings. The coverage reaches it as JSON, as from the test job
        $comment = {
            param($Coverage, [hashtable]$Settings = @{})
            $Results = @{ fileCoverage = $(if($Coverage -is [string]){ $Coverage }else{ $Coverage | ConvertTo-Json -Depth 4 -Compress | ConvertFrom-Json -AsHashtable }) }
            $Plan = @{ fileCoverageTarget = '75'; fileCoverageMustPass = "$($Settings.FileMustPass)"; noFilesWithZeroCoverage = "$($Settings.NoZero)" }
            . $render
            $fileLines -join "`n"
        }
        $sample = [ordered]@{
            average = 55.6; belowTarget = 2; measured = 3; atZero = @('source/private/Get-Unused.ps1'); atZeroCount = 1
            leastCovered = @(
                [ordered]@{ file = 'source/private/Get-Unused.ps1'; commands = 1; executed = 0; percent = 0 }
                [ordered]@{ file = 'source/public/Get-|Half@me.ps1'; commands = 3; executed = 2; percent = 66.7 }
            )
            nothingToMeasure = @('source/private/Data.ps1'); nothingToMeasureCount = 1
        }
    }
    It 'Should give the average and how many files are below the target, in yellow when that doesn''t fail the check' {
        (& $comment $sample).Contains('**By file:** 55.6% on average, 2 of 3 below 75% 🟡') | Should -BeTrue
        (& $comment $sample @{ FileMustPass = 'true' }).Contains('2 of 3 below 75% 🔴') | Should -BeTrue
        $sample.belowTarget = 0
        (& $comment $sample).Contains('0 of 3 below 75% 🟢') | Should -BeTrue
        $sample.belowTarget = 2
    }

    It 'Should fold the least covered away, each with its percent and commands, escaped' {
        $text = & $comment $sample
        $text.Contains("<details><summary>📄 The 2 least covered</summary>") | Should -BeTrue
        $text.Contains('| source/private/Get-Unused.ps1 | 0% | 0 of 1 |') | Should -BeTrue
        $text.Contains("| source/public/Get-\|Half@$([char]0x200B)me.ps1 | 66.7% | 2 of 3 |") | Should -BeTrue
    }

    It 'Should fold the files at 0% away, in red only when noFilesWithZeroCoverage is on' {
        (& $comment $sample).Contains('<details><summary>🟡 1 at 0%, as no test runs them</summary>') | Should -BeTrue
        (& $comment $sample @{ NoZero = 'true' }).Contains('<details><summary>🔴 1 at 0%') | Should -BeTrue
    }

    It 'Should fold the files with nothing to measure away, with a note to test them through the code that uses them' {
        $text = & $comment $sample
        $text.Contains('<details><summary>⚪ 1 with nothing to measure</summary>') | Should -BeTrue
        $text.Contains('Test them through the functions that use them.') | Should -BeTrue
        $text.Contains('- source/private/Data.ps1') | Should -BeTrue
    }

    It 'Should show nothing for coverage it can''t read' {
        & $comment 'not base64' | Should -BeNullOrEmpty
    }
}

Describe 'Test size in the <Name>' -ForEach $pipelines {
    BeforeAll{
        $block = & $getMarked $Path 'test size'
        #Where the pipeline finds the audit, set before the shared block, as ModuleForge's own workflow differs
        $auditPathLine = @((Get-Content -Path $Path) | Where-Object { $_ -match '^\s*\$auditScript = ' })
        $newSizeProject = {
            param([string]$Audit, [int]$TestLines = 60)
            $project = Join-Path $folder "size-$([guid]::NewGuid().Guid.Substring(0,8))"
            $null = New-Item -ItemType Directory -Path (Join-Path $project 'source/public'), (Join-Path $project 'scripts'), (Join-Path $project 'source/resource/scripts') -Force
            @{ moduleName = 'size' } | Export-Clixml (Join-Path $project 'moduleForgeConfig.xml')
            "function Get-Thing {`n1`n}" | Set-Content (Join-Path $project 'source/public/Get-Thing.ps1')
            (1..$TestLines | ForEach-Object { "Get-Thing | Should -Be $_" }) | Set-Content (Join-Path $project 'source/public/Get-Thing.Tests.ps1')
            #Where a project keeps it, and where ModuleForge's own workflow reads it, as its scripts/ is git-ignored
            if($Audit){ foreach($folder in 'scripts', 'source/resource/scripts'){ Set-Content -LiteralPath (Join-Path $project "$folder/Invoke-MFModuleAudit.ps1") -Value $Audit } }
            $project
        }
        if(!$shared.testSize)
        {
            #A project for each audit a pipeline can meet: the one that ships, one from before the TestSize check, and none
            $audits = [ordered]@{
                real = Get-Content -Raw -LiteralPath (Join-Path (Split-Path -Path $PSScriptRoot -Parent) 'source/resource/scripts/Invoke-MFModuleAudit.ps1')
                older = "param([ValidateSet('LeftOut')][string[]]`$Check)`n'never reached'"
                none = ''
            }
            #In another process, as the audit runs there
            $shared.testSize = Invoke-MFTestCaseBatch -Folder $folder -Name 'testSize' -Case @(foreach($at in 0..($AllPaths.Count - 1))
            {
                $auditLine = "$(@((Get-Content -Path $AllPaths[$at]) | Where-Object { $_ -match '^\s*\$auditScript = ' })[0])".Trim()
                foreach($audit in $audits.Keys)
                {
                    @{ Key = "$at/$audit"; Location = (& $newSizeProject $audits[$audit]); Script = "$auditLine`n$(& $getMarked $AllPaths[$at] 'test size')`n`$testSize" }
                }
                #The audit that ships, in a project whose test is short, so it finds nothing
                @{ Key = "$at/clean"; Location = (& $newSizeProject $audits.real 3); Script = "$auditLine`n$(& $getMarked $AllPaths[$at] 'test size')`n`$testSize" }
            })
        }
        $index = [array]::IndexOf($AllPaths, $Path)
        #This pipeline's test size for a project above: the block's result in value, and what it warned in messages
        $measure = { param([string]$Audit) $shared.testSize."$index/$Audit" }
    }

    It 'Should list the tests the project''s audit finds many times longer than their code' {
        $testSize = (& $measure 'real').value
        $testSize.count | Should -Be 1
        $testSize.tests[0].file | Should -Be 'source/public/Get-Thing.Tests.ps1'
        $testSize.tests[0].reason | Should -BeLike '60 code lines, 20 times the 3 in source/public/Get-Thing.ps1*'
    }

    It 'Should count none when the audit runs and finds no long test' {
        $clean = & $measure 'clean'
        $clean.value.count | Should -Be 0
        $clean.value.tests | Should -BeNullOrEmpty
        $clean.messages | Should -BeNullOrEmpty
    }

    It 'Should read the project''s scripts/, or for ModuleForge''s own workflow the shipped copy, as its scripts/ is git-ignored' {
        $expected = if($Name -eq 'ModuleForge''s own workflow'){ "'source/resource/scripts/Invoke-MFModuleAudit.ps1'" }else{ "-ChildPath 'scripts/Invoke-MFModuleAudit.ps1'" }
        $auditPathLine | Should -HaveCount 1
        $auditPathLine[0].Contains($expected) | Should -BeTrue
        $block | Should -Not -BeLike '*$auditScript = *' -Because 'the block is shared, so the same in every pipeline'
    }

    It 'Should give none, with a warning, when the project''s audit has no TestSize check, and none when there''s no audit' {
        $older = & $measure 'older'
        $older.value.count | Should -Be 0
        ($older.messages -join "`n") | Should -BeLike "*Couldn't measure the tests' size*"
        $none = & $measure 'none'
        $none.value.count | Should -Be 0
        $none.messages | Should -BeNullOrEmpty
    }
}

Describe 'Test size in the <Name> comment' -ForEach $pipelines {
    BeforeAll{
        . ([scriptblock]::Create((& $getBlock $Path '$cell = {')))
        . ([scriptblock]::Create((((Get-Content -Path $Path) | Where-Object { $_.TrimStart().StartsWith('$number = ') } | Select-Object -First 1).Trim())))
        $render = [scriptblock]::Create((& $getMarked $Path 'test size comment'))
        $comment = {
            param($TestSize)
            $Results = @{ testSize = $(if($null -eq $TestSize){ $null }else{ $TestSize | ConvertTo-Json -Depth 4 -Compress | ConvertFrom-Json -AsHashtable }) }
            . $render
            $testSizeLines -join "`n"
        }
    }

    It 'Should fold the long tests away as a hint, each with its first sentence, escaped' {
        $text = & $comment ([ordered]@{ count = 2; tests = @(
            [ordered]@{ file = 'tests/Get-|Long.Tests.ps1'; reason = '60 code lines, 20 times the 3 in source/public/Get-Long.ps1. Only a hint, as a long test can be right' }
        ) })
        $text.Contains('<details><summary>📏 2 tests are at least 5 times as long as the code tested, a hint</summary>') | Should -BeTrue
        $text.Contains('- tests/Get-\|Long.Tests.ps1: 60 code lines, 20 times the 3 in source/public/Get-Long.ps1') | Should -BeTrue
        $text | Should -Not -BeLike '*Only a hint, as*'
        $text.Contains('- _And 1 more, in the audit._') | Should -BeTrue
    }

    It 'Should show nothing when no test is long, or there''s no test size' {
        & $comment ([ordered]@{ count = 0; tests = @() }) | Should -BeNullOrEmpty
        & $comment $null | Should -BeNullOrEmpty
    }
}

Describe 'The coverage check in the <Name>' -ForEach $pipelines {
    BeforeAll{
        $block = [scriptblock]::Create((& $getMarked $Path 'coverage check'))
        #What the check writes, and what it fails for
        $run = {
            param([hashtable]$Values)
            $env:COVERAGE = '80'; $env:COVERAGE_TARGET = '75'; $env:FILES_BELOW_TARGET = '0'; $env:FILES_AT_ZERO = '0'; $env:FILE_COVERAGE_TARGET = '75'
            $env:COVERAGE_MUST_PASS = 'false'; $env:FILE_COVERAGE_MUST_PASS = 'false'; $env:NO_FILES_WITH_ZERO_COVERAGE = 'false'
            foreach($key in $Values.Keys){ Set-Item -Path "env:$key" -Value $Values[$key] }
            $output = @(. $block)
            [PSCustomObject]@{ Output = $output -join "`n"; Failures = @($failures) }
        }
    }
    AfterAll{
        'COVERAGE','COVERAGE_TARGET','FILES_BELOW_TARGET','FILES_AT_ZERO','FILE_COVERAGE_TARGET','COVERAGE_MUST_PASS','FILE_COVERAGE_MUST_PASS','NO_FILES_WITH_ZERO_COVERAGE' | ForEach-Object { Remove-Item -Path "env:$_" -ErrorAction SilentlyContinue }
    }

    It 'Should pass quietly when every target is met' {
        $result = & $run @{}
        $result.Output | Should -BeNullOrEmpty
        $result.Failures | Should -BeNullOrEmpty
    }

    It 'Should warn, not fail, for a target missed when its must-pass setting is off, naming the setting' {
        $result = & $run @{ COVERAGE = '70'; FILES_BELOW_TARGET = '2' }
        $result.Failures | Should -BeNullOrEmpty
        $result.Output.Contains("$($WarningPrefix)Code coverage (70%) is below the required threshold (75%). coverageMustPass is off") | Should -BeTrue
        $result.Output.Contains("$($WarningPrefix)2 file(s) are below 75% coverage. fileCoverageMustPass is off") | Should -BeTrue
    }

    It 'Should fail for each target missed when its must-pass setting is on' {
        $result = & $run @{ COVERAGE = '70'; FILES_BELOW_TARGET = '2'; COVERAGE_MUST_PASS = 'true'; FILE_COVERAGE_MUST_PASS = 'true' }
        $result.Failures | Should -HaveCount 2
        $result.Output.Contains("$($ErrorPrefix)Code coverage (70%) is below the required threshold (75%)") | Should -BeTrue
    }

    It 'Should fail for files at 0% only when noFilesWithZeroCoverage is on' {
        (& $run @{ FILES_AT_ZERO = '1' }).Output | Should -BeNullOrEmpty
        $result = & $run @{ FILES_AT_ZERO = '1'; NO_FILES_WITH_ZERO_COVERAGE = 'true' }
        $result.Failures | Should -HaveCount 1
        $result.Output.Contains("$($ErrorPrefix)1 file(s) have no coverage, as no test runs them") | Should -BeTrue
    }

    It 'Should leave whether it fails to the settings, not to continue-on-error' {
        $text = Get-Content -Path $Path -Raw
        $text | Should -Not -Match '(?m)^\s+continue-on-error: true\s*\r?\n\s+steps:\s*\r?\n\s+- name: Check Coverage Threshold'
        $text.Contains('To make coverage block a merge') | Should -BeFalse
    }
}

Describe 'Failing tests in the <Name>' -ForEach $pipelines {
    It 'Should only warn when the must-pass setting for that runner''s role is off' {
        $text = Get-Content -Path $Path -Raw
        $text.Contains('$testsMustPass, $mustPassSetting = if($withCoverage){ "$($plan.coverageTestsMustPass)", ''pesterCoverageTestsMustPass'' }else{ "$($plan.additionalMustPass)", ''pesterAdditionalMustPass'' }') | Should -BeTrue
        $text.Contains('$mustPassSetting is off, so this doesn''t fail the check') | Should -BeTrue
    }
}
