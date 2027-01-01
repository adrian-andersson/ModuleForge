# NOTE: This lives in the dedicated /tests folder as what it checks is the Build and Release template
# (source/resource), and ModuleForge's own copy, which are not discovered alongside functions. The steps are
# read out of the workflows, so these tests run exactly what ships.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $pipelines = @(
        @{ Name = 'GitHub template'; Path = Join-Path $projectRoot 'source/resource/github/workflows/buildandrelease.yml'; ScriptPath = './scripts/'; Root = $projectRoot; Split = $true }
        #ModuleForge has no scripts/ folder in CI, so its own workflow runs the scripts it ships
        @{ Name = 'ModuleForge''s own workflow'; Path = Join-Path $projectRoot '.github/workflows/buildandrelease.yml'; ScriptPath = './source/resource/scripts/'; Root = $projectRoot }
    )
}

Describe 'Build and Release jobs in the <Name>' -ForEach $pipelines {
    BeforeAll{
        $text = (Get-Content -Path $Path -Raw) -replace '\r\n', "`n"
        $jobsText = $text.Substring($text.IndexOf("`njobs:`n"))
        $jobNames = @([regex]::Matches($jobsText, '(?m)^  ([a-z][a-z-]*):$').ForEach{ $_.Groups[1].Value })
        $jobs = @{}
        foreach($job in $jobNames){ $jobs[$job] = [regex]::Match($jobsText, "(?ms)^  $($job):`$.*?(?=^  [a-z][a-z-]*:`$|\z)").Value }
        #What comes before a job's steps: what it needs, where it runs and what it may do. All of it, when it calls another workflow
        $headerOf = { param([string]$Job) $end = $Job.IndexOf("`n    steps:"); if($end -lt 0){ $Job }else{ $Job.Substring(0, $end) } }
        $header = @{}
        foreach($job in $jobNames){ $header[$job] = & $headerOf $jobs[$job] }
        #The template's release job calls releaseModule.yml, which ends in finaliseRelease.yml, whose two jobs hold the
        #steps. ModuleForge's own workflow, which isn't a template, has them in its release job
        $publishHeader = $header.release
        if($Split)
        {
            $finalise = (Get-Content -Path (Join-Path (Split-Path -Path $Path -Parent) 'finaliseRelease.yml') -Raw) -replace '\r\n', "`n"
            $finaliseJobs = [ordered]@{}
            foreach($job in 'release', 'follow'){ $finaliseJobs[$job] = [regex]::Match($finalise, "(?ms)^  $($job):`$.*?(?=^  [a-z][a-z-]*:`$|\z)").Value }
            $publishHeader = & $headerOf $finaliseJobs.release
            $jobs.release = $finaliseJobs.release + $finaliseJobs.follow
        }

        #A step's script, from the job it is in, ready to run
        $getStep = {
            param([string]$Job, [string]$Step)
            $lines = $jobs[$Job] -split '\n'
            $start = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.TrimStart().StartsWith("- name: $Step") })
            if($start -lt 0){ throw "The $Job job has no step named $Step" }
            $first = [array]::FindIndex($lines, $start, [Predicate[string]]{ param($l) $l.Trim() -eq 'run: |' }) + 1
            $next = [array]::FindIndex($lines, $first, [Predicate[string]]{ param($l) $l.TrimStart().StartsWith('- name: ') })
            if($next -lt 0){ $next = $lines.Count }
            $indent = $lines[$first].Length - $lines[$first].TrimStart().Length
            [scriptblock]::Create((($lines[$first..($next - 1)] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"))
        }

        $project = Join-Path ([IO.Path]::GetTempPath()) "mfJobs-$([guid]::NewGuid().Guid.Substring(0,8))"
        $runnerTemp = Join-Path $project 'runnerTemp'
        $null = New-Item -ItemType Directory -Path $runnerTemp
        $outputPath = Join-Path $project 'output.txt'
        $envPath = Join-Path $project 'env.txt'
        $summaryPath = Join-Path $project 'summary.md'

        #Runs a step from the project, as the workflow does, and gives back what it wrote. An error in the step is thrown on
        $runStep = {
            param([scriptblock]$Code, [hashtable]$Environment = @{})
            Remove-Item -Path $outputPath, $envPath, $summaryPath -ErrorAction SilentlyContinue
            $stepEnv = @{
                GITHUB_OUTPUT = $outputPath
                GITHUB_ENV = $envPath
                GITHUB_STEP_SUMMARY = $summaryPath
                RUNNER_TEMP = $runnerTemp
            }
            foreach($name in $Environment.Keys){ $stepEnv[$name] = $Environment[$name] }
            #Put back what was there after. In CI these tests run inside a workflow step, whose own GITHUB_OUTPUT, GITHUB_ENV
            #and GITHUB_STEP_SUMMARY must survive them
            $saved = @{}
            foreach($name in $stepEnv.Keys){ $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $stepEnv[$name]) }
            Push-Location $project
            try{
                $log = & $Code *>&1 | Out-String
            }finally{
                Pop-Location
                foreach($name in $saved.Keys){ [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
            }
            $read = {
                param([string]$File)
                $values = @{}
                if(Test-Path $File){ Get-Content -Path $File | ForEach-Object { $k, $v = $_ -split '=', 2; $values[$k] = $v } }
                $values
            }
            [PSCustomObject]@{
                Outputs = & $read $outputPath
                Environment = & $read $envPath
                Summary = if(Test-Path $summaryPath){ Get-Content -Path $summaryPath -Raw }else{ '' }
                Log = $log
            }
        }

        #A package with the two files the release notes give hashes for. Not a real one: these steps only read it as a zip
        $newPackage = {
            param([string]$PackagePath, [hashtable]$File)
            $null = New-Item -ItemType Directory -Path (Split-Path -Path $PackagePath -Parent) -Force
            Remove-Item -Path $PackagePath -ErrorAction SilentlyContinue
            $zip = [IO.Compression.ZipFile]::Open($PackagePath, 'Create')
            try{
                foreach($name in $File.Keys)
                {
                    $stream = $zip.CreateEntry($name).Open()
                    try{
                        $bytes = [Text.Encoding]::UTF8.GetBytes($File[$name])
                        $stream.Write($bytes, 0, $bytes.Length)
                    }finally{
                        $stream.Dispose()
                    }
                }
            }finally{
                $zip.Dispose()
            }
        }
        $hashOf = { param([string]$Value) [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Value))).ToLower() }
    }

    AfterAll{
        #git makes its object files read-only, so -Force
        Remove-Item -Path $project -Recurse -Force -ErrorAction SilentlyContinue
    }

    Context 'The jobs' {
        It 'Should build, then test, then release' {
            $jobNames | Should -Be 'build', 'test', 'release'
        }

        It 'Should test what the build job handed over, and release only once that has passed' {
            $header.test | Should -Match '(?m)^    needs: build$'
            $header.release | Should -Match ([regex]::Escape('needs: [build, test]'))
        }

        It 'Should give only the release job write access' {
            $header.build | Should -Not -Match ': write'
            $header.test | Should -Not -Match ': write'
            $header.release | Should -Match 'contents: write'
            $header.release | Should -Match 'packages: write'
        }

        It 'Should skip only the release job in a dry run, unless it would be signed, so the signing is tried out too' {
            $condition = if($Split){ 'if: ${{ !inputs.dry_run || needs.build.outputs.sign == ''true'' }}' }else{ 'if: ${{ !inputs.dry_run }}' }
            $header.release | Should -Match ([regex]::Escape($condition))
            $header.test | Should -Not -Match 'dry_run'
        }

        It 'Should call the scripts from <ScriptPath>' {
            $calls = @([regex]::Matches($jobsText, '(\./\S*?)(Install-MFBuildDependencies|release-checks/Test-MFDependencyRecord|Invoke-MFBuildTest)\.ps1'))
            $calls.Count | Should -BeGreaterThan 4
            @($calls.ForEach{ $_.Groups[1].Value } | Sort-Object -Unique) | Should -Be $ScriptPath
        }
    }

    Context 'The build job' {
        It 'Should not download a second ModuleForge when one is already installed' {
            $code = (& $getStep 'build' 'Install the build tools').ToString()
            $code | Should -Match '-Bootstrap (-Exclude ModuleForge|@leaveOut)'
        }

        It 'Should install the build tools, then save the dependencies, then build' {
            $bootstrap = $jobs.build.IndexOf('Install-MFBuildDependencies.ps1 -Bootstrap')
            $save = $jobs.build.IndexOf('Install-MFBuildDependencies.ps1 -SavePath')
            $bootstrap | Should -BeGreaterThan $jobs.build.IndexOf('- name: Check Promote to Stable')
            $save | Should -BeGreaterThan $bootstrap
            $jobs.build.IndexOf('- name: Get next version and build') | Should -BeGreaterThan $save
        }

        It 'Should put the saved dependencies first on PSModulePath in the steps that load the module' -ForEach @(
            @{ Step = 'Get next version and build' }
            @{ Step = 'Publish to Local' }
        ) {
            (& $getStep 'build' $Step).ToString() | Should -Match ([regex]::Escape('$env:PSModulePath = "$($env:MF_DEPENDENCY_PATH)$([IO.Path]::PathSeparator)$($env:PSModulePath)"'))
        }

        It 'Should record what it was built with once the package is made, and before it is handed over' {
            $record = $jobs.build.IndexOf('- name: Record what it was built with')
            $record | Should -BeGreaterThan $jobs.build.IndexOf('- name: Publish to Local')
            $jobs.build.IndexOf('- name: Hand over the package') | Should -BeGreaterThan $record
            $code = (& $getStep 'build' 'Record what it was built with').ToString()
            $code | Should -Match 'Add-MFDependencyRecord @recordSplat'
            $code | Should -Match ([regex]::Escape("SetupFile = Join-Path -Path `$env:MF_DEPENDENCY_PATH -ChildPath 'mfBuildSetup.json'"))
            $code | Should -Match 'BuildPath = '
        }

        It 'Should leave the build test to the test job' {
            $jobs.build | Should -Not -Match 'Invoke-MFBuildTest'
            $jobs.build | Should -Not -Match '-ForBuildTest'
        }
    }

    Context 'Hand over the package' {
        BeforeAll{
            $handover = & $getStep 'build' 'Hand over the package'
            [PSCustomObject]@{ moduleName = 'HandoverModule' } | Export-Clixml -Path (Join-Path $project 'moduleForgeConfig.xml')
            #The step names the commit it built
            git -C $project init --quiet
            git -C $project -c user.name=Test -c user.email=test@example.invalid commit --quiet --allow-empty -m 'chore: start'
            $commit = git -C $project rev-parse HEAD
            #The build folder holds the manifest as it was before the record went into the package's copy
            $null = New-Item -ItemType Directory -Path (Join-Path $project 'build/HandoverModule') -Force
            Set-Content -Path (Join-Path $project 'build/HandoverModule/HandoverModule.psd1') -Value '@{ ModuleVersion = ''1.2.0'' }' -NoNewline
            $packagePath = Join-Path $project 'LocalRepository/HandoverModule.1.2.0.nupkg'
            $manifest = '@{ ModuleVersion = ''1.2.0''; PrivateData = @{ ModuleForge = @{ Dependencies = @() } } }'
            $script = 'function Get-Thing { ''thing'' }'
            #The step writes release.json and the SBOM with ModuleForge's commands, from the source here. ModuleForge's own
            #workflow runs the scripts behind them, as it builds with an earlier ModuleForge, so those are where it looks
            Mock Import-Module { } -ParameterFilter { $Name -eq 'ModuleForge' }
            $mockPsScriptRoot = Join-Path $Root 'source'
            foreach($name in 'New-MFReleaseIdentity', 'New-MFReleaseSbom'){ . (Join-Path $Root "source/functions/release/$name.ps1") }
            $scriptFolder = Join-Path $project "$($ScriptPath)signing"
            $null = New-Item -ItemType Directory -Path $scriptFolder -Force
            Copy-Item -Path (Join-Path $Root 'source/resource/scripts/signing/New-MFRelease*.ps1') -Destination $scriptFolder
            #What the step reads from the run, as GitHub sets it
            $handoverEnvironment = @{
                CHANGE_LOG = '# Changes'
                DRY_RUN = 'false'
                NEXT_VERSION = '1.2.0'
                GITHUB_SERVER_URL = 'https://github.com'
                GITHUB_REPOSITORY = 'owner/HandoverModule'
                GITHUB_RUN_ID = '51056645104'
                GITHUB_RUN_ATTEMPT = '2'
            }
            $dryRunEnvironment = $handoverEnvironment.Clone()
            $dryRunEnvironment.DRY_RUN = 'true'
        }

        BeforeEach{
            & $newPackage $packagePath @{ 'HandoverModule.psd1' = $manifest; 'HandoverModule.psm1' = $script; 'HandoverModule.nuspec' = '<package />' }
            Remove-Item -Path (Join-Path $runnerTemp 'handover') -Recurse -Force -ErrorAction SilentlyContinue
        }

        It 'Should give the manifest and module script hashes of the files in the package, not of the build folder' {
            $result = & $runStep $handover $handoverEnvironment
            $result.Outputs.psd1_sha256 | Should -Be (& $hashOf $manifest)
            $result.Outputs.psm1_sha256 | Should -Be (& $hashOf $script)
            $result.Outputs.psd1_sha256 | Should -Not -Be (Get-FileHash -Path (Join-Path $project 'build/HandoverModule/HandoverModule.psd1') -Algorithm SHA256).Hash.ToLower()
        }

        It 'Should hand over the package and the change log, with their hashes, the module and the commit' {
            $result = & $runStep $handover $handoverEnvironment
            $handedOver = Join-Path $runnerTemp 'handover'
            $result.Environment.HANDOVER_PATH | Should -Be $handedOver
            $result.Outputs.module_name | Should -Be 'HandoverModule'
            $result.Outputs.commit | Should -Be $commit
            $result.Outputs.package_name | Should -Be 'HandoverModule.1.2.0.nupkg'
            $result.Outputs.package_sha256 | Should -Be (Get-FileHash -Path $packagePath -Algorithm SHA256).Hash.ToLower()
            (Get-FileHash -Path (Join-Path $handedOver 'HandoverModule.1.2.0.nupkg') -Algorithm SHA256).Hash.ToLower() | Should -Be $result.Outputs.package_sha256
            $result.Outputs.changelog_sha256 | Should -Be (& $hashOf '# Changes')
            Get-Content -Path (Join-Path $handedOver 'changelog.md') -Raw | Should -Be '# Changes'
        }

        #The template says this in its BuildPlan instead, which ReleaseSplit.Tests.ps1 checks
        if(!$Split)
        {
            It 'Should say the test job tests it, and that the release job is skipped in a dry run' {
                (& $runStep $handover $handoverEnvironment).Summary | Should -Match 'The test job checks it against this hash and tests it, and the release job checks it again'
                (& $runStep $handover $dryRunEnvironment).Summary | Should -Match 'The test job tests it\. This is a dry run, so the release job is skipped'
            }
        }

        It 'Should write release.json beside the package, for the release job to check and hand on' {
            $result = & $runStep $handover $handoverEnvironment
            $identity = Get-Content -Path (Join-Path $runnerTemp 'handover/release.json') -Raw | ConvertFrom-Json
            $identity.Tag | Should -BeExactly 'v1.2.0'
            $identity.ModuleName | Should -Be 'HandoverModule'
            $identity.Commit | Should -Be $commit
            $identity.Package.Name | Should -Be $result.Outputs.package_name
            $identity.Package.SHA256 | Should -Be $result.Outputs.package_sha256
            $identity.Psd1SHA256 | Should -Be $result.Outputs.psd1_sha256
            $identity.Psm1SHA256 | Should -Be $result.Outputs.psm1_sha256
            $identity.ChangeLogSHA256 | Should -Be $result.Outputs.changelog_sha256
            $identity.Repository | Should -Be 'https://github.com/owner/HandoverModule'
            $identity.RunId | Should -Be '51056645104'
            $identity.RunAttempt | Should -Be '2'
        }

        It 'Should record every file in the package in release.json, and report the hash of both' {
            $result = & $runStep $handover $handoverEnvironment
            $identityPath = Join-Path $runnerTemp 'handover/release.json'
            $identity = Get-Content -Path $identityPath -Raw | ConvertFrom-Json -AsHashtable
            @($identity.Files.Keys) | Should -Be 'HandoverModule.psd1', 'HandoverModule.psm1'
            $result.Outputs.content_sha256 | Should -Be $identity.ContentSHA256
            $result.Outputs.identity_sha256 | Should -Be (Get-FileHash -Path $identityPath -Algorithm SHA256).Hash.ToLower()
        }

        It 'Should write the SBOM, name it in release.json, and pass the release job''s check, until it''s changed' {
            $result = & $runStep $handover $handoverEnvironment
            $sbomPath = Join-Path $runnerTemp 'handover/bom.json'
            (Get-Content -Path $sbomPath -Raw | ConvertFrom-Json).metadata.component.name | Should -Be 'HandoverModule'
            (Get-Content -Path (Join-Path $runnerTemp 'handover/release.json') -Raw | ConvertFrom-Json).Sbom.SHA256 | Should -Be (Get-FileHash -Path $sbomPath -Algorithm SHA256).Hash.ToLower()
            $check = & $getStep 'release' 'Check the package'
            $checkEnvironment = @{}
            foreach($name in 'package_name', 'package_sha256', 'changelog_sha256', 'identity_sha256'){ $checkEnvironment[$name.ToUpper()] = $result.Outputs[$name] }
            (& $runStep $check $checkEnvironment).Environment.NUPKG_PATH | Should -BeLike '*HandoverModule.1.2.0.nupkg'
            Add-Content -Path $sbomPath -Value ' '
            { & $runStep $check $checkEnvironment } | Should -Throw '*bom.json has SHA-256*Nothing was released*'
            Remove-Item -Path $sbomPath
            { & $runStep $check $checkEnvironment } | Should -Throw '*bom.json has SHA-256 none, as it''s missing*'
        }

        It 'Should stop when the package has no manifest' {
            & $newPackage $packagePath @{ 'HandoverModule.psm1' = $script }
            { & $runStep $handover $handoverEnvironment } | Should -Throw '*HandoverModule.1.2.0.nupkg has no HandoverModule.psd1*'
        }

        It 'Should stop when there is more than one package' {
            & $newPackage (Join-Path $project 'LocalRepository/HandoverModule.1.1.0.nupkg') @{ 'HandoverModule.psd1' = $manifest }
            try{
                { & $runStep $handover $handoverEnvironment } | Should -Throw '*Expected one package in the local repository, found 2*'
            }finally{
                Remove-Item -Path (Join-Path $project 'LocalRepository/HandoverModule.1.1.0.nupkg')
            }
        }
    }

    Context 'The release identity, in the release job' {
        BeforeAll{
            $checkIdentity = & $getStep 'release' 'Check the release identity'
            $handedOver = Join-Path $runnerTemp 'handover'
            $reported = @{
                NEXT_VERSION = '1.2.0'
                COMMIT = 'ab' * 20
                MODULE_NAME = 'IdentityModule'
                PACKAGE_NAME = 'IdentityModule.1.2.0.nupkg'
                PACKAGE_SHA256 = 'c1' * 32
                PSD1_SHA256 = 'd1' * 32
                PSM1_SHA256 = 'e1' * 32
                CHANGELOG_SHA256 = 'f1' * 32
            }
            $writeIdentity = {
                param([hashtable]$Change = @{})
                $values = @{
                    Path = Join-Path $handedOver 'release.json'
                    ModuleName = $reported.MODULE_NAME
                    Version = $reported.NEXT_VERSION
                    Commit = $reported.COMMIT
                    PackageName = $reported.PACKAGE_NAME
                    PackageSHA256 = $reported.PACKAGE_SHA256
                    Psd1SHA256 = $reported.PSD1_SHA256
                    Psm1SHA256 = $reported.PSM1_SHA256
                    ChangeLogSHA256 = $reported.CHANGELOG_SHA256
                    Repository = 'https://github.com/owner/IdentityModule'
                    RunId = '42'
                    RunAttempt = '1'
                }
                foreach($key in $Change.Keys){ $values[$key] = $Change[$key] }
                $null = & (Join-Path $Root 'source/resource/scripts/signing/New-MFReleaseIdentity.ps1') @values
            }
        }

        BeforeEach{
            Remove-Item -Path $handedOver -Recurse -Force -ErrorAction SilentlyContinue
        }

        It 'Should check it once the release is published, upload it, and only then start the PSGallery publish' {
            $published = $jobs.release.IndexOf('- name: Publish to GitHub Packages')
            $check = $jobs.release.IndexOf('- name: Check the release identity')
            $upload = $jobs.release.IndexOf('- name: Upload the release identity')
            $check | Should -BeGreaterThan $published
            $upload | Should -BeGreaterThan $check
            $jobs.release.IndexOf('- name: Start the PSGallery publish') | Should -BeGreaterThan $upload
            $jobs.release.Substring($upload) | Should -Match ([regex]::Escape('name: release-identity'))
            $jobs.release.Substring($upload) | Should -Match ([regex]::Escape('path: ${{ runner.temp }}/handover/release.json'))
        }

        It 'Should pass release.json that is what the build job reported' {
            & $writeIdentity
            (& $runStep $checkIdentity $reported).Log | Should -Match "release\.json is v1\.2\.0, as $(if($Split){ 'it was handed over' }else{ 'the build job reported' })"
        }

        It 'Should stop, naming each difference, when release.json isn''t what the build job reported' {
            & $writeIdentity @{ PackageSHA256 = '00' * 32; Psm1SHA256 = '11' * 32 }
            { & $runStep $checkIdentity $reported } | Should -Throw "*isn't what $(if($Split){ 'was handed over' }else{ 'the build job reported' })*Package.SHA256 is '0000*Psm1SHA256 is '1111*"
        }

        It 'Should stop when the build job handed over no release.json' {
            { & $runStep $checkIdentity $reported } | Should -Throw "*$(if($Split){ 'no release.json was handed over' }else{ 'handed over no release.json' })*"
        }

        It 'Should give the PSGallery publish this run, and start an older copy that refuses it with the tag alone' {
            $code = (& $getStep 'release' 'Start the PSGallery publish').ToString()
            $code | Should -Match ([regex]::Escape('-f "tag=$ver" -f "run_id=$($env:GITHUB_RUN_ID)"'))
            $code.IndexOf('gh workflow run $env:PSGALLERY_WORKFLOW --ref $env:REF -f "tag=$ver"' + "`n") | Should -BeGreaterThan $code.IndexOf('run_id=')
        }

        It 'Should start Build Test and Docs Update itself only after a Release Handover, once the release identity is uploaded' {
            $step = $jobs.release.Substring($jobs.release.IndexOf('- name: Start Build Test and Docs Update'))
            $step | Should -Match "(?m)^        if: inputs\.handover != ''$"
            $jobs.release.IndexOf('- name: Start Build Test and Docs Update') | Should -BeGreaterThan $jobs.release.IndexOf('- name: Upload the release identity')
            $header.release | Should -Match 'actions: write'
            #The job that can write to the repository starts nothing, where they're apart
            if($Split){ $publishHeader | Should -Not -Match 'actions: write'; (& $headerOf $finaliseJobs.follow) | Should -Not -Match 'contents: write|packages: write' }
        }

        Context 'Starting Build Test and Docs Update' {
            BeforeAll{
                $startFollowing = & $getStep 'release' 'Start Build Test and Docs Update'
                $followEnv = @{ NEXT_VERSION = '1.2.0-prev002'; GH_REPO = 'owner/repo'; REF = 'main'; GITHUB_RUN_ID = '42' }
                $calls = [Collections.Generic.List[string]]::new()
                #Stands in for gh: lists $active as the repository's workflows, and refuses any start $refuse matches
                $active = @()
                $refuse = $null
                $listFails = $false
                function gh
                {
                    $line = $args -join ' '
                    $calls.Add($line)
                    if($args[0] -eq 'api'){ $global:LASTEXITCODE = [int]$listFails; return $active }
                    $global:LASTEXITCODE = [int]($refuse -and $line -like $refuse)
                }
            }

            BeforeEach{
                $calls.Clear()
            }

            It 'Should start each one the project has, with this run''s id, and leave out one it hasn''t' {
                $active = @('.github/workflows/buildTest.yml', '.github/workflows/pesterTest.yml')
                $result = & $runStep $startFollowing $followEnv
                $calls | Should -Contain 'workflow run buildTest.yml --ref main -f run_id=42'
                @($calls | Where-Object { $_ -like '*docsUpdate.yml*' }) | Should -BeNullOrEmpty
                $result.Summary | Should -Match 'Started buildTest\.yml for v1\.2\.0-prev002'
                $result.Log | Should -Match 'docsUpdate\.yml isn''t on in this project'
            }

            It 'Should start a copy from before run_id without it, giving Docs Update the newest release' {
                $active = @('.github/workflows/buildTest.yml', '.github/workflows/docsUpdate.yml')
                $refuse = '*run_id=*'
                $result = & $runStep $startFollowing $followEnv
                $calls | Should -Contain 'workflow run buildTest.yml --ref main'
                $calls | Should -Contain 'workflow run docsUpdate.yml --ref main -f release_selector=latest-release'
                $result.Summary | Should -Match 'Started docsUpdate\.yml'
            }

            It 'Should warn, and not fail the release, when one doesn''t start' {
                $active = @('.github/workflows/buildTest.yml')
                $refuse = '*workflow run*'
                $result = & $runStep $startFollowing $followEnv
                $result.Summary | Should -Match 'v1\.2\.0-prev002 is released, but buildTest\.yml didn''t start\. Run it by hand'
                #GitHub ends a step with the last program's exit code
                $global:LASTEXITCODE | Should -Be 0
            }

            It 'Should warn, and not fail the release, when the workflows can''t be listed' {
                $listFails = $true
                $result = & $runStep $startFollowing $followEnv
                $calls | Should -HaveCount 1
                $result.Summary | Should -Match 'v1\.2\.0-prev002 is released, but Build Test and Docs Update couldn''t be started'
                $global:LASTEXITCODE | Should -Be 0
            }
        }
    }

    Context 'The test job' {
        It 'Should check out the commit that was built, and keep the token off disk' {
            $jobs.test | Should -Match ([regex]::Escape('ref: ${{ needs.build.outputs.commit }}'))
            $jobs.test | Should -Match 'persist-credentials: false'
        }

        It 'Should check the package before anything is installed, and test it last' {
            $check = $jobs.test.IndexOf('- name: Check the package')
            $install = $jobs.test.IndexOf('Install-MFBuildDependencies.ps1 -Bootstrap')
            $record = $jobs.test.IndexOf('Test-MFDependencyRecord.ps1')
            $check | Should -BeGreaterThan 0
            $install | Should -BeGreaterThan $check
            $record | Should -BeGreaterThan $install
            $jobs.test.IndexOf('Invoke-MFBuildTest.ps1') | Should -BeGreaterThan $record
        }

        It 'Should build nothing, and load no ModuleForge' {
            $jobs.test | Should -Not -Match 'Build-MFProject'
            $jobs.test | Should -Not -Match 'import-module ModuleForge'
            $jobs.test | Should -Match '-Bootstrap -Exclude ModuleForge' -Because 'nothing in this job uses it, so it isn''t downloaded'
        }

        It 'Should test the package that was handed over, with the saved dependencies ahead of the runner''s own' {
            $code = (& $getStep 'test' 'Build test').ToString()
            $code | Should -Match ([regex]::Escape('$env:PSModulePath = "$($env:MF_DEPENDENCY_PATH)$([IO.Path]::PathSeparator)$($env:PSModulePath)"'))
            $code | Should -Match ([regex]::Escape('Copy-Item -Path $env:NUPKG_PATH -Destination $repositoryPath'))
            $code | Should -Match ([regex]::Escape('Invoke-MFBuildTest.ps1 -Repository LocalTestRepository -Version $env:NEXT_VERSION -PesterVersion $env:PESTER_VERSION'))
        }

        It 'Should say which version failed, then why, as sentences' -ForEach @(
            @{ Note = 'Under the Strict policy, no module may arrive'; Expected = '❌ Build test against 1.2.0: Under the Strict policy, no module may arrive. Nothing was released' }
            @{ Note = ''; Expected = '❌ Build test against 1.2.0: 2 test(s) and 0 test file(s) failed. Nothing was released' }
        ) {
            #The step's own line, with a result that failed
            $line = [scriptblock]::Create(((& $getStep 'test' 'Build test').ToString() -split '\n').Where({ $_ -match '^\s*if\(!\$passed\)\{ throw' }))
            $passed = $false
            $result = @{ Note = $Note; Failed = 2; FailedContainers = 0 }
            $before = $env:NEXT_VERSION
            try{
                $env:NEXT_VERSION = '1.2.0'
                { & $line } | Should -Throw -ExceptionType ([Management.Automation.RuntimeException]) -ExpectedMessage $Expected
            }finally{ $env:NEXT_VERSION = $before }
        }
    }

    Context 'Check the package, in the test job' {
        BeforeAll{
            $checkPackage = & $getStep 'test' 'Check the package'
            $handedOver = Join-Path $runnerTemp 'handover'
        }

        BeforeEach{
            Remove-Item -Path $handedOver -Recurse -Force -ErrorAction SilentlyContinue
            $handedPackage = Join-Path $handedOver 'CheckModule.1.2.0.nupkg'
            & $newPackage $handedPackage @{ 'CheckModule.psd1' = '@{}' }
            Set-Content -Path (Join-Path $handedOver 'changelog.md') -Value '# Changes'
            $handedHash = (Get-FileHash -Path $handedPackage -Algorithm SHA256).Hash.ToLower()
        }

        It 'Should pass the package on to the later steps when it is the one the build job handed over' {
            $result = & $runStep $checkPackage @{ PACKAGE_NAME = 'CheckModule.1.2.0.nupkg'; PACKAGE_SHA256 = $handedHash }
            $result.Environment.NUPKG_PATH | Should -Be $handedPackage
        }

        It 'Should stop when the package isn''t the one that was built' {
            { & $runStep $checkPackage @{ PACKAGE_NAME = 'CheckModule.1.2.0.nupkg'; PACKAGE_SHA256 = ('0' * 64) } } | Should -Throw '*but the build job handed over 0000*Nothing was tested or released*'
        }

        It 'Should stop when the artifact holds another package' {
            { & $runStep $checkPackage @{ PACKAGE_NAME = 'CheckModule.1.3.0.nupkg'; PACKAGE_SHA256 = $handedHash } } | Should -Throw '*Expected one package, CheckModule.1.3.0.nupkg, but the artifact holds*'
        }

        It 'Should stop when the artifact holds two packages' {
            & $newPackage (Join-Path $handedOver 'Other.1.0.0.nupkg') @{ 'Other.psd1' = '@{}' }
            { & $runStep $checkPackage @{ PACKAGE_NAME = 'CheckModule.1.2.0.nupkg'; PACKAGE_SHA256 = $handedHash } } | Should -Throw '*Expected one package, CheckModule.1.2.0.nupkg*'
        }
    }

    Context 'Save dependencies, in the test job' {
        BeforeAll{
            $saveDependencies = & $getStep 'test' 'Save dependencies'
            #Stand-ins for the two scripts the step runs, where the step looks for them. Each has tests of its own. The
            #check gives back whatever check.json holds, and both note what they were asked
            $scriptFolder = Join-Path $project $ScriptPath
            $null = New-Item -ItemType Directory -Path $scriptFolder -Force
            Set-Content -Path (Join-Path $scriptFolder 'Install-MFBuildDependencies.ps1') -Value @'
param([string]$SavePath)
Set-Content -Path (Join-Path $PSScriptRoot 'asked-install.txt') -Value $SavePath -NoNewline
[PSCustomObject]@{ Name = 'SomeDependency'; Version = '2.1.0' }
'@
            $null = New-Item -ItemType Directory -Path (Join-Path $scriptFolder 'release-checks') -Force
            Set-Content -Path (Join-Path $scriptFolder 'release-checks/Test-MFDependencyRecord.ps1') -Value @'
param([string]$PackagePath, [string]$SetupFile)
Set-Content -Path (Join-Path $PSScriptRoot '../asked-check.txt') -Value "$PackagePath|$SetupFile" -NoNewline
Get-Content -Path (Join-Path $PSScriptRoot '../check.json') -Raw | ConvertFrom-Json
'@
            $setCheck = { param([hashtable]$Check) $Check | ConvertTo-Json | Set-Content -Path (Join-Path $scriptFolder 'check.json') }
            $stepEnvironment = @{ NUPKG_PATH = (Join-Path $runnerTemp 'handover/SaveModule.1.2.0.nupkg'); NEXT_VERSION = '1.2.0' }
            $savePath = Join-Path $runnerTemp 'mfModules'
        }

        It 'Should save into the run''s own folder, and check that against the package''s record' {
            & $setCheck @{ Recorded = $true; Compared = 2; Matched = 2; Problems = @(); Warnings = @() }
            $result = & $runStep $saveDependencies $stepEnvironment
            Get-Content -Path (Join-Path $scriptFolder 'asked-install.txt') -Raw | Should -Be $savePath
            Get-Content -Path (Join-Path $scriptFolder 'asked-check.txt') -Raw | Should -Be "$($stepEnvironment.NUPKG_PATH)|$(Join-Path $savePath 'mfBuildSetup.json')"
            $result.Environment.MF_DEPENDENCY_PATH | Should -Be $savePath
        }

        It 'Should say so when every recorded module is the same here' {
            & $setCheck @{ Recorded = $true; Compared = 2; Matched = 2; Problems = @(); Warnings = @() }
            $result = & $runStep $saveDependencies $stepEnvironment
            $result.Summary | Should -Match '### ✅ Dependencies, against the record'
            $result.Summary | Should -Match '2 of 2 recorded modules are the same here'
        }

        It 'Should stop, naming each difference, when a dependency isn''t the one the package was built with' {
            & $setCheck @{ Recorded = $true; Compared = 2; Matched = 1; Problems = @('SomeDependency 2.1.0 has different content here'); Warnings = @() }
            { & $runStep $saveDependencies $stepEnvironment } | Should -Throw '*isn''t what 1.2.0 was built with. Nothing was released*SomeDependency 2.1.0 has different content here*'
            $summary = Get-Content -Path $summaryPath -Raw
            $summary | Should -Match '### ❌ Dependencies'
            $summary | Should -Match '- SomeDependency 2\.1\.0 has different content here'
        }

        It 'Should carry on, with a warning, when only a build tool differs' {
            & $setCheck @{ Recorded = $true; Compared = 3; Matched = 2; Problems = @(); Warnings = @('Pester 6.3.0 was 6.2.0 when the package was built') }
            $result = & $runStep $saveDependencies $stepEnvironment
            $result.Summary | Should -Match '### ✅ Dependencies'
            $result.Summary | Should -Match '- Build tool: Pester 6\.3\.0 was 6\.2\.0'
            $result.Log | Should -Match 'Pester 6\.3\.0 was 6\.2\.0'
        }

        It 'Should carry on, saying nothing on the summary page, when the package has no record' {
            & $setCheck @{ Recorded = $false; Compared = 0; Matched = 0; Problems = @(); Warnings = @('The manifest has no record of what it was built with') }
            $result = & $runStep $saveDependencies $stepEnvironment
            $result.Summary | Should -BeNullOrEmpty
            $result.Log | Should -Match 'has no record of what it was built with'
            $result.Environment.MF_DEPENDENCY_PATH | Should -Be $savePath
        }
    }
}
