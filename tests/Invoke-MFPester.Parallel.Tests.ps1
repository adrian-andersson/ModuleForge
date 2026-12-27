# NOTE: This lives in the dedicated /tests folder as what it checks is a project script (source/resource/scripts) and the
# Pester workflows that use it, which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $workflows = @(
        @{ Name = 'GitHub Pester template'; Path = Join-Path $projectRoot 'source/resource/github/workflows/pesterTest.yml'; Folder = 'scripts' }
        @{ Name = 'Azure DevOps Pester template'; Path = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines/pesterTest.yml'; Folder = 'scripts' }
        @{ Name = 'ModuleForge''s own Pester workflow'; Path = Join-Path $projectRoot '.github/workflows/pesterTest.yml'; Folder = 'source/resource/scripts' }
    )
}

BeforeAll{
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent }
    $script = Join-Path $projectRoot 'source/resource/scripts/Invoke-MFPester.ps1'
    $newTestProject = {
        param([string]$Name, [hashtable]$Tests, [hashtable]$Config = @{ moduleName = 'Parallel' })
        $project = Join-Path $TestDrive $Name
        $null = New-Item -ItemType Directory -Path (Join-Path $project 'source/public'), (Join-Path $project 'scripts') -Force
        [PSCustomObject]$Config | Export-Clixml -LiteralPath (Join-Path $project 'moduleForgeConfig.xml')
        'function Get-Thing { 1 }' | Set-Content -LiteralPath (Join-Path $project 'source/public/Get-Thing.ps1')
        foreach($file in $Tests.Keys){ $Tests[$file] | Set-Content -LiteralPath (Join-Path $project "source/public/$file.Tests.ps1") }
        Copy-Item -LiteralPath $script -Destination (Join-Path $project 'scripts')
        $project
    }
    #In a new process, as a user or a workflow runs it. Returns the last line it wrote, from JSON
    $runInProject = {
        param([string]$Project, [string]$Command)
        $lines = pwsh -NoProfile -Command "Set-Location -LiteralPath '$Project'; $Command" 6>$null
        ($lines -join "`n").Substring(($lines -join "`n").IndexOf('{')) | ConvertFrom-Json
    }
}

Describe 'Invoke-MFPester.ps1 sharing the test files between processes' {
    BeforeAll{
        #Every kind of result the comment and preflight show
        $tests = @{
            'Pass' = "Describe 'Pass' { It 'one' { 1 | Should -Be 1 }; It 'two' { 1 | Should -Be 1 } }"
            'Fail' = "Describe 'Fail' { Context 'inner' { It 'differs' { 'abc' | Should -Be 'abd' } } }"
            'Skip' = "Describe 'Skip' { It 'later' -Skip { 1 | Should -Be 1 } }"
            'Setup' = "Describe 'Setup' { BeforeAll{ throw 'no setup' }; It 'never runs' { 1 | Should -Be 1 } }"
            'Broken' = "throw 'broken file'"
        }
        $project = & $newTestProject 'kinds' $tests
        $one = & $runInProject $project './scripts/Invoke-MFPester.ps1 -SkipCodeCoverage -AsJson'
        $several = & $runInProject $project './scripts/Invoke-MFPester.ps1 -SkipCodeCoverage -AsJson -Parallel -ThrottleLimit 3'
    }

    It 'Should give the same <_> as one process does' -ForEach 'Result', 'Passed', 'Failed', 'Skipped', 'NotRun', 'FailedContainers' {
        $several.$_ | Should -Be $one.$_
    }

    It 'Should name the same failed and skipped tests, with the same files and errors' {
        $one.FailedTests.Count | Should -Be 2 -Because 'one fails and one has no setup'
        foreach($list in 'FailedTests', 'SkippedTests', 'FailedFiles')
        {
            $sorted = { param($Items) @($Items | Sort-Object File | ForEach-Object { "$($_.Name)|$($_.File)|$($_.Error)" }) }
            & $sorted $several.$list | Should -Be (& $sorted $one.$list) -Because "$list should match"
        }
    }

    It 'Should fail, naming the file and how its process ended, when one ends without a result' {
        $crashing = & $newTestProject 'crash' @{
            'Ends' = "Describe 'Ends' { It 'ends the process' { [Environment]::Exit(7) } }"
            'Fine' = "Describe 'Fine' { It 'one' { 1 | Should -Be 1 } }"
        }
        $result = & $runInProject $crashing './scripts/Invoke-MFPester.ps1 -SkipCodeCoverage -AsJson -Parallel -ThrottleLimit 2'
        $result.Result | Should -Be 'Failed'
        $result.Passed | Should -Be 1
        $result.FailedContainers | Should -Be 1
        $result.FailedFiles[0].File | Should -Be 'source/public/Ends.Tests.ps1'
        $result.FailedFiles[0].Error | Should -BeLike 'No result*exit code 7*'
    }

    Context 'What the processes share' {
        BeforeAll{
            #Each waits for the other to start, so the pair only passes when both run at once, and then checks nothing it set has changed
            $pair = {
                param([string]$Mine, [string]$Other)
                @(
                    "Describe '$Mine' {"
                    "    It 'keeps its own environment and temporary folder' {"
                    "        `$env:MF_SHARED = '$Mine'"
                    "        `$folder = Split-Path `$PSScriptRoot -Parent"
                    "        [IO.Path]::GetTempPath() | Set-Content (Join-Path `$folder '$Mine.started')"
                    "        foreach(`$try in 1..300){ if(Test-Path (Join-Path `$folder '$Other.started')){ break }; Start-Sleep -Milliseconds 100 }"
                    "        Join-Path `$folder '$Other.started' | Should -Exist"
                    "        Start-Sleep -Milliseconds 300"
                    "        `$env:MF_SHARED | Should -Be '$Mine'"
                    "        Get-Content (Join-Path `$folder '$Other.started') | Should -Not -Be ([IO.Path]::GetTempPath())"
                    "    }"
                    "}"
                )
            }
            $alone = @(
                '#pester:no-parallel'
                "Describe 'Alone' { It 'runs after the others' { @(Get-ChildItem (Split-Path `$PSScriptRoot -Parent) -Filter *.started).Count | Should -Be 2; Write-Host 'ran alone' } }"
            )
            $shared = & $newTestProject 'shared' @{ A = & $pair 'A' 'B'; B = & $pair 'B' 'A'; Alone = $alone } @{ moduleName = 'Parallel'; pesterParallel = $true }
            $temporaryFolders = { @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'mfPester-*' -Directory | ForEach-Object Name) }
            $log = Join-Path $TestDrive 'shared.log'
            $result = & $runInProject $shared "`$r = ./scripts/Invoke-MFPester.ps1 -SkipCodeCoverage -ThrottleLimit 2 -Verbosity Normal 6>'$log'; @{ Passed = `$r.PassedCount; Failed = @(`$r.Failed | ForEach-Object { `$_.ErrorRecord[0].Exception.Message }); Processes = `$r.Processes; Id = `$PID } | ConvertTo-Json"
        }

        It 'Should run files at once with the pesterParallel setting on, each with its own environment and temporary folder' {
            $result.Failed | Should -BeNullOrEmpty
            $result.Processes | Should -Be 2
        }

        It 'Should run a file marked #pester:no-parallel after the others' {
            $result.Passed | Should -Be 3
        }

        It 'Should say how many files there are once, as preflight counts from it, and show what each printed' {
            $lines = Get-Content -LiteralPath $log
            @($lines -match '^Running tests from \d+ files').Count | Should -Be 1
            $lines[0] | Should -Be 'Running tests from 3 files, in 2 processes, then 1 on their own'
            $lines | Should -Contain 'ran alone'
            @($lines -match 'A\.Tests\.ps1').Count | Should -Be 1
        }

        It 'Should leave nothing in the temporary folder' {
            & $temporaryFolders | Where-Object { $_ -like "mfPester-$($result.Id)-*" } | Should -BeNullOrEmpty
        }
    }

    It 'Should run a group''s files in turn, beside the others' {
        #Each member fails if another is part way through. The other file waits until one is, so it only passes when run beside them
        $member = {
            param([string]$Mine)
            @(
                '#pester:no-parallel group=Shared'
                "Describe '$Mine' { It 'has the group to itself' {"
                "    `$busy = Join-Path (Split-Path `$PSScriptRoot -Parent) 'busy'"
                "    `$busy | Should -Not -Exist"
                "    '$Mine' | Set-Content `$busy; Start-Sleep -Milliseconds 1500"
                "    Get-Content `$busy | Should -Be '$Mine'; Remove-Item `$busy"
                "} }"
            )
        }
        $beside = "Describe 'Beside' { It 'runs while the group does' { `$busy = Join-Path (Split-Path `$PSScriptRoot -Parent) 'busy'; foreach(`$try in 1..200){ if(Test-Path `$busy){ break }; Start-Sleep -Milliseconds 50 }; `$busy | Should -Exist } }"
        $grouped = & $newTestProject 'grouped' @{ One = & $member 'One'; Two = & $member 'Two'; Three = & $member 'Three'; Beside = $beside }
        $result = & $runInProject $grouped "`$r = ./scripts/Invoke-MFPester.ps1 -SkipCodeCoverage -Parallel -ThrottleLimit 4 -Verbosity None; @{ Passed = `$r.PassedCount; Failed = @(`$r.Failed | ForEach-Object { `$_.ErrorRecord[0].Exception.Message }); Processes = `$r.Processes } | ConvertTo-Json"
        $result.Failed | Should -BeNullOrEmpty
        $result.Passed | Should -Be 4
        $result.Processes | Should -Be 2 -Because 'a group is one thing to share, so a third process would have nothing to do'
    }

    It 'Should stay in one process <Case>' -ForEach @(
        @{ Case = 'by default'; Setting = $false; Arguments = '-SkipCodeCoverage' }
        @{ Case = 'when coverage is measured, though the setting is on'; Setting = $true; Arguments = "-CoveragePath 'c.xml'" }
        @{ Case = 'with -Parallel:$false, though the setting is on'; Setting = $true; Arguments = '-SkipCodeCoverage -Parallel:$false' }
    ) {
        $single = & $newTestProject "single$Setting$($Arguments.Length)" @{ One = "Describe 'One' { It 'a' { 1 | Should -Be 1 } }"; Two = "Describe 'Two' { It 'b' { 1 | Should -Be 1 } }" } @{ moduleName = 'Parallel'; pesterParallel = $Setting }
        $result = & $runInProject $single "`$r = ./scripts/Invoke-MFPester.ps1 $Arguments -Verbosity None; @{ Passed = `$r.PassedCount; Type = `$r.GetType().FullName } | ConvertTo-Json"
        $result.Passed | Should -Be 2
        $result.Type | Should -Be 'Pester.Run'
    }
}

Describe 'The <Name> with the pesterParallel setting' -ForEach $workflows {
    BeforeAll{
        #The lines that choose how to run the tests, up to the end of the try, run against a stand-in for each way
        $lines = (Get-Content -LiteralPath $Path -Raw) -split '\r?\n'
        $start = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -like '#With the project''s pesterParallel setting on*' })
        $end = [array]::FindIndex($lines, $start, [Predicate[string]]{ param($l) $l.Trim() -eq '}catch{' })
        $choose = [scriptblock]::Create((($lines[$start..($end - 1)]) -join "`n") + "`n}catch{ throw }`n`$pesterCapture")
        $stepFolder = Join-Path $TestDrive ([guid]::NewGuid().Guid)
        $null = New-Item -ItemType Directory -Path (Join-Path $stepFolder $Folder) -Force
        'param([switch]$SkipCodeCoverage) "script, coverage skipped: $SkipCodeCoverage"' | Set-Content -LiteralPath (Join-Path $stepFolder "$Folder/Invoke-MFPester.ps1")
        Mock Invoke-Pester { 'Pester' }
    }

    It 'Should use <Expected> with the setting <Setting> and coverage <withCoverage>' -ForEach @(
        @{ Setting = 'on'; Config = @{ pesterParallel = $true }; withCoverage = $false; Expected = 'script, coverage skipped: True' }
        @{ Setting = 'on'; Config = @{ pesterParallel = $true }; withCoverage = $true; Expected = 'Pester' }
        @{ Setting = 'off'; Config = @{ pesterParallel = $false }; withCoverage = $false; Expected = 'Pester' }
        @{ Setting = 'missing'; Config = @{ moduleName = 'Older' }; withCoverage = $false; Expected = 'Pester' }
    ) {
        [PSCustomObject]$Config | Export-Clixml -LiteralPath (Join-Path $stepFolder 'moduleForgeConfig.xml')
        $pesterConfig = New-PesterConfiguration
        Push-Location -LiteralPath $stepFolder
        try{ @(& $choose)[-1] | Should -Be $Expected }finally{ Pop-Location }
    }
}
