# NOTE: This lives in the dedicated /tests folder as what it checks is the workflow templates (source/resource), which
# aren't discovered alongside functions. The steps are read out of the workflows, so these tests run exactly what ships.
# SigningSource.Tests.ps1 and PackageSigning.Tests.ps1 test the scripts they call.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $workflows = Join-Path $projectRoot 'source/resource/github/workflows'
    $jobsOf = {
        param([string]$Text)
        $body = $Text.Substring($Text.IndexOf("`njobs:`n"))
        $found = [ordered]@{}
        foreach($name in [regex]::Matches($body, '(?m)^  ([a-z][a-z-]*):$').ForEach{ $_.Groups[1].Value }){ $found[$name] = [regex]::Match($body, "(?ms)^  $($name):`$.*?(?=^  [a-z][a-z-]*:`$|\z)").Value }
        $found
    }
    $signText = (Get-Content -Path (Join-Path $workflows 'simpleSigning.yml.example') -Raw) -replace '\r\n', "`n"
    $buildText = (Get-Content -Path (Join-Path $workflows 'buildandrelease.yml') -Raw) -replace '\r\n', "`n"
    $jobs = & $jobsOf $signText
    $buildJobs = & $jobsOf $buildText
    #Build and Release's release job calls these, through releaseModule.yml
    $finaliseText = (Get-Content -Path (Join-Path $workflows 'finaliseRelease.yml') -Raw) -replace '\r\n', "`n"
    $finaliseJobs = & $jobsOf $finaliseText

    #A step's script, ready to run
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

    $folder = Join-Path ([IO.Path]::GetTempPath()) "mfSimpleSigning-$([guid]::NewGuid().Guid.Substring(0,8))"
    $null = New-Item -ItemType Directory -Path (Join-Path $folder '.github/workflows')
    $outputPath = Join-Path $folder 'output.txt'
    #Runs a step from a folder of its own, with these environment variables, and puts back what was there. In CI these
    #tests run inside a workflow step, whose own GITHUB_OUTPUT and GITHUB_STEP_SUMMARY must survive them
    $runStep = {
        param([scriptblock]$Code, [hashtable]$Environment = @{})
        Remove-Item -Path $outputPath -ErrorAction SilentlyContinue
        $stepEnv = @{ GITHUB_OUTPUT = $outputPath; GITHUB_ENV = Join-Path $folder 'env.txt'; GITHUB_STEP_SUMMARY = Join-Path $folder 'summary.md'; RUNNER_TEMP = $folder; GH_REPO = 'owner/SignModule' }
        foreach($name in $Environment.Keys){ $stepEnv[$name] = $Environment[$name] }
        $saved = @{}
        foreach($name in $stepEnv.Keys){ $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $stepEnv[$name]) }
        Push-Location $folder
        try{ $log = & $Code *>&1 | Out-String }finally{
            Pop-Location
            foreach($name in $saved.Keys){ [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
        }
        $outputs = @{}
        if(Test-Path $outputPath){ Get-Content -Path $outputPath | ForEach-Object { $k, $v = $_ -split '=', 2; $outputs[$k] = $v } }
        [PSCustomObject]@{ Outputs = $outputs; Log = $log }
    }
    #Stands in for gh, which may not be installed: the repository's tags, each with its commit, and what was made
    function gh
    {
        $ghCalls.Add(($args -join ' '))
        $global:LASTEXITCODE = 0
        switch -Wildcard ($args -join ' ')
        {
            'api --paginate repos/owner/SignModule/tags* --jq .`[`].name' { $tags.Keys }
            'api --paginate repos/owner/SignModule/tags*commit*' { foreach($tag in $tags.Keys){ "$tag $($tags[$tag])" } }
            'api repos/owner/SignModule/git/ref/tags/*' {
                $tag = $args[1].Split('/')[-1]
                if($tags.Contains($tag)){ $tags[$tag] }else{ $global:LASTEXITCODE = 1 }
            }
            'release view *' { if($existing){ $existing | ConvertTo-Json -Depth 4 }else{ $global:LASTEXITCODE = 1 } }
            'release create *' { if($uploadFails){ $global:LASTEXITCODE = 1 } }
        }
    }
    $commit = 'ab' * 20
}

AfterAll{
    Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Simple Signing' {
    It 'checks, signs, tests, then releases, and only by hand or by Build and Release' {
        @($jobs.Keys) | Should -Be 'check', 'sign', 'test', 'release'
        $jobs.sign | Should -Match '(?m)^    needs: check$'
        $jobs.test | Should -Match ([regex]::Escape('needs: [check, sign]'))
        $jobs.release | Should -Match ([regex]::Escape('needs: [check, sign, test]'))
        $triggers = [regex]::Match($signText, '(?ms)^on:\n(.*?)^\S').Groups[1].Value
        @([regex]::Matches($triggers, '(?m)^  (\w+):').ForEach{ $_.Groups[1].Value }) | Should -Be 'workflow_dispatch'
    }

    It 'gives only the release job write access, and skips only it in a dry run' {
        foreach($job in 'check', 'sign', 'test'){ $jobs[$job] | Should -Not -Match '(?m)^      \w[\w-]*: write'; $jobs[$job] | Should -Not -Match 'inputs\.dry_run' }
        $jobs.release | Should -Match '(?m)^      contents: write'
        $jobs.release | Should -Match ([regex]::Escape('if: ${{ !inputs.dry_run }}'))
    }

    It 'uses Windows only to sign and to test what was signed' {
        foreach($job in 'check', 'release'){ $jobs[$job] | Should -Match 'runs-on: ubuntu-latest' }
        foreach($job in 'sign', 'test'){ $jobs[$job] | Should -Match 'runs-on: windows-latest' }
    }

    It 'gives the key to one step, in a job that installs nothing and runs none of the module' {
        @([regex]::Matches($signText, 'secrets\.SIGNING_CERTIFICATE \}\}')) | Should -HaveCount 1
        @([regex]::Matches($signText, 'secrets\.SIGNING_CERTIFICATE_PASSWORD \}\}')) | Should -HaveCount 1
        $step = $jobs.sign.Substring($jobs.sign.IndexOf('- name: Sign the package'))
        $step.Substring(0, $step.IndexOf('- name: Record the signed release')) | Should -Match 'secrets\.SIGNING_CERTIFICATE'
        $used = 'Sign the package', 'Record the signed release' | ForEach-Object { (& $getStep $jobs.sign $_).Ast.FindAll({ $args[0] -is [Management.Automation.Language.CommandAst] }, $true) } | ForEach-Object { $_.GetCommandName() }
        $used | Should -Contain './scripts/signing/Invoke-MFPackageSigning.ps1'
        $used | Where-Object { $_ -match '^(Install-|Save-PSResource|Import-Module|Build-MFProject|Invoke-Pester|gh$|git$)' } | Should -BeNullOrEmpty
    }

    It 'checks out nothing in the job that can release, and keeps every token off disk' {
        $jobs.release | Should -Not -Match 'actions/checkout'
        @([regex]::Matches($signText, 'uses: actions/checkout')).Count | Should -Be @([regex]::Matches($signText, 'persist-credentials: false')).Count
    }

    It 'never puts an expression inside a script, where its value would be code' {
        & (Join-Path $projectRoot 'tests/fixtures/Get-PipelineScript.ps1') -Path (Join-Path $workflows 'simpleSigning.yml.example') | Where-Object { $_.Text.Contains('${{') } | Should -BeNullOrEmpty
    }

    It 'has scripts PowerShell can read' {
        $scripts = & (Join-Path $projectRoot 'tests/fixtures/Get-PipelineScript.ps1') -Path (Join-Path $workflows 'simpleSigning.yml.example')
        $scripts.Count | Should -BeGreaterThan 8
        foreach($script in $scripts)
        {
            $errors = $null
            $null = [Management.Automation.Language.Parser]::ParseInput($script.Text, [ref]$null, [ref]$errors)
            $errors | Should -BeNullOrEmpty -Because "the step at line $($script.Line) should parse"
        }
    }

    It 'gives each script the parameters it has' {
        foreach($script in & (Join-Path $projectRoot 'tests/fixtures/Get-PipelineScript.ps1') -Path (Join-Path $workflows 'simpleSigning.yml.example'))
        {
            $ast = [scriptblock]::Create($script.Text).Ast
            $calls = $ast.FindAll({ $args[0] -is [Management.Automation.Language.CommandAst] -and "$($args[0].GetCommandName())" -like '*scripts/*.ps1' }, $true)
            foreach($call in $calls)
            {
                $path = Join-Path $projectRoot "source/resource/scripts/$($call.GetCommandName() -replace '^.*?scripts/')"
                $known = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null).ParamBlock.Parameters.Name.VariablePath.UserPath
                $given = @($call.CommandElements | Where-Object { $_ -is [Management.Automation.Language.CommandParameterAst] } | ForEach-Object { $_.ParameterName })
                #And the keys of a hashtable it's splatted with
                foreach($splat in $call.CommandElements | Where-Object { $_ -is [Management.Automation.Language.VariableExpressionAst] -and $_.Splatted })
                {
                    $name = $splat.VariablePath.UserPath
                    $set = $ast.Find({ $args[0] -is [Management.Automation.Language.AssignmentStatementAst] -and "$($args[0].Left)" -eq "`$$name" }, $true)
                    $given += @($set.Right.Expression.KeyValuePairs | ForEach-Object { "$($_.Item1.Value)" })
                }
                foreach($parameter in $given){ $known | Should -Contain $parameter -Because "line $($script.Line) gives it to $($call.GetCommandName())" }
            }
        }
    }

    Context 'Create new tag' {
        BeforeAll{
            $tagStep = & $getStep $jobs.release 'Create new tag'
            $tagEnvironment = @{ VERSION = '1.7.1'; SOURCE_TAG = 'v1.7.0'; COMMIT = $commit }
        }
        BeforeEach{ $ghCalls = [Collections.Generic.List[string]]::new() }

        It 'tags the commit that was built' {
            $tags = [ordered]@{ 'v1.7.0' = $commit; 'v1.6.0' = 'cd' * 20; 'v2' = 'cd' * 20 }
            $null = & $runStep $tagStep $tagEnvironment
            $ghCalls[-1] | Should -Be "api repos/owner/SignModule/git/refs -f ref=refs/tags/v1.7.1+signed -f sha=$commit --silent"
        }

        It 'stops when <Newer> was released while it ran' -ForEach @(@{ Newer = 'v1.7.1-prev001' }, @{ Newer = 'v1.7.1' }) {
            $tags = [ordered]@{ 'v1.7.0' = $commit; $Newer = 'cd' * 20 }
            { & $runStep $tagStep $tagEnvironment } | Should -Throw "*$Newer was released while this ran*"
            $ghCalls | Should -HaveCount 1
        }

        It 'leaves a tag from an earlier attempt as it is, unless it''s on another commit' {
            $tags = [ordered]@{ 'v1.7.0' = $commit; 'v1.7.1+signed' = $commit }
            (& $runStep $tagStep $tagEnvironment).Log | Should -Match 'from an earlier attempt'
            $ghCalls | Should -HaveCount 1
            $tags['v1.7.1+signed'] = 'cd' * 20
            { & $runStep $tagStep $tagEnvironment } | Should -Throw '*already exists, on another commit*'
        }
    }

    Context 'What it releases' {
        BeforeAll{
            $handover = Join-Path $folder 'handover'
            $null = New-Item -ItemType Directory -Path $handover -Force
            $names = 'SignModule.1.7.1.nupkg', 'release.json', 'bom.json', 'signing-certificates.p7b'
            foreach($name in $names){ Set-Content -LiteralPath (Join-Path $handover $name) -Value $name }
            $hashOf = { param([string]$Name) (Get-FileHash -LiteralPath (Join-Path $handover $Name) -Algorithm SHA256).Hash.ToLower() }
            @{ Tag = 'v1.7.1+signed'; Sbom = @{ SHA256 = & $hashOf 'bom.json' } } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $handover 'release.json')
            $checkStep = & $getStep $jobs.release 'Check the package'
            $checkEnvironment = @{ VERSION = '1.7.1'; PACKAGE_NAME = $names[0]; PACKAGE_SHA256 = & $hashOf $names[0]; IDENTITY_SHA256 = & $hashOf 'release.json'; CERTIFICATES_SHA256 = & $hashOf 'signing-certificates.p7b' }
            $releaseStep = & $getStep $jobs.release 'Create GitHub Release'
            $releaseEnvironment = @{ VERSION = '1.7.1'; SOURCE_TAG = 'v1.7.0'; COMMIT = $commit; MODULE_NAME = 'SignModule'; NUPKG_PATH = Join-Path $handover $names[0] }
            #A release that's there already, with the files this run has
            $released = { @{ isDraft = $false; assets = @($names | ForEach-Object { @{ name = $_; digest = "sha256:$(& $hashOf $_)" } }) } }
        }
        BeforeEach{
            $ghCalls = [Collections.Generic.List[string]]::new()
            $existing = $null
            $uploadFails = $false
        }

        It 'checks every file against what the sign job handed over' {
            (& $runStep $checkStep $checkEnvironment).Log | Should -Match 'are what was signed and tested'
            $jobs.sign | Should -Match ([regex]::Escape('certificates_sha256: ${{ steps.record.outputs.certificates_sha256 }}'))
        }

        It 'stops when <_> changed on the way' -ForEach 'SignModule.1.7.1.nupkg', 'release.json', 'bom.json', 'signing-certificates.p7b' {
            $path = Join-Path $handover $_
            $before = [IO.File]::ReadAllBytes($path)
            try{
                Set-Content -LiteralPath $path -Value '{ "changed": true }'
                { & $runStep $checkStep $checkEnvironment } | Should -Throw "*$_ has SHA-256*Nothing was released*"
            }finally{
                [IO.File]::WriteAllBytes($path, $before)
            }
        }

        It 'makes the release with every file in one command, so it''s never there without them' {
            $null = & $runStep $releaseStep $releaseEnvironment
            $made = @($ghCalls | Where-Object { $_ -like 'release create*' })
            $made | Should -HaveCount 1
            foreach($name in $names){ $made[0] | Should -Match ([regex]::Escape((Join-Path $folder "handover/$name"))) }
            $ghCalls | Where-Object { $_ -like 'release upload*' } | Should -BeNullOrEmpty
        }

        It 'says CLMCheck: Pass or Fail in the notes, when it was checked, and never fails for it' {
            $null = & $runStep $releaseStep ($releaseEnvironment + @{ CLM_CHECK = 'Fail, with 14 findings unsigned and 1 signed' })
            $ghCalls[-1] | Should -Match '(?m)^- CLMCheck: Fail, with 14 findings unsigned and 1 signed$'
            $null = & $runStep $releaseStep ($releaseEnvironment + @{ CLM_CHECK = '' })
            $ghCalls[-1] | Should -Not -Match 'CLMCheck'
            $jobs.test | Should -Match ([regex]::Escape('clm_check: ${{ steps.clm.outputs.summary }}'))
            $jobs.test | Should -Match '(?m)- name: CLMCheck.*\n +id: clm\n +continue-on-error: true'
        }

        It 'fails when a file doesn''t upload' {
            $uploadFails = $true
            { & $runStep $releaseStep $releaseEnvironment } | Should -Throw '*Unable to create release v1.7.1+signed with its files*'
        }

        It 'leaves a whole release from an earlier attempt as it is' {
            $existing = & $released
            (& $runStep $releaseStep $releaseEnvironment).Log | Should -Match 'already exists, with every file'
            $ghCalls | Should -HaveCount 1
        }

        It 'makes a draft that was never published again' {
            $existing = & $released
            $existing.isDraft = $true
            $null = & $runStep $releaseStep $releaseEnvironment
            $ghCalls[1] | Should -Be 'release delete v1.7.1+signed --yes'
            $ghCalls[2] | Should -BeLike 'release create v1.7.1+signed *'
        }

        It 'fails for a published release that <Name>, and deletes nothing' -ForEach @(
            @{ Name = 'has a file missing'; Change = { $existing.assets = @($existing.assets | Where-Object { $_.name -ne 'bom.json' }) }; Expected = '*already exists, but bom.json is missing. Delete that release, keeping its tag*' }
            @{ Name = 'has another run''s package'; Change = { $existing.assets[0].digest = "sha256:$('00' * 32)" }; Expected = '*already exists, but SignModule.1.7.1.nupkg isn''t the one this run signed*' }
        ) {
            $existing = & $released
            . $Change
            { & $runStep $releaseStep $releaseEnvironment } | Should -Throw $Expected
            $ghCalls | Should -HaveCount 1
        }
    }
}

Describe 'Build and Release and signing' {
    It 'has no signing in it: only whether to start Simple Signing, and starting it, last' {
        "$buildText$finaliseText" | Should -Not -Match 'secrets\.SIGNING|windows-latest|Invoke-MFPackageSigning'
        @([regex]::Matches($finaliseJobs.follow, '(?m)^      - name: (.*)$'))[-1].Groups[1].Value | Should -BeLike 'Start Simple Signing*'
        $finaliseJobs.follow | Should -Match ([regex]::Escape('if: fromJSON(inputs.release).sign == ''true'''))
        $buildJobs.build | Should -Match ([regex]::Escape('sign: ${{ steps.signing.outputs.start }}'))
    }

    It 'keeps the package it hands over, as Simple Signing signs from it' {
        $buildJobs.build | Should -Not -Match 'retention-days'
    }

    It 'gives <Expected> for <Version> when the setting is <Setting><Extra>' -ForEach @(
        @{ Setting = $null; Version = '1.7.0'; Expected = 'true' }
        @{ Setting = $null; Version = '1.7.0-prev003'; Expected = 'false' }
        @{ Setting = 'Stable'; Version = '1.7.0'; Expected = 'true' }
        @{ Setting = 'Stable'; Version = '1.7.0-prev003'; Expected = 'false' }
        @{ Setting = 'All'; Version = '1.7.0-prev003'; Expected = 'true' }
        @{ Setting = 'None'; Version = '1.7.0'; Expected = 'false' }
        @{ Setting = 'All'; Version = '1.7.0'; Expected = 'false'; Extra = ', in a dry run'; DryRun = 'true' }
        @{ Setting = 'All'; Version = '1.7.0'; Expected = 'false'; Extra = ', without the workflow'; NoWorkflow = $true }
    ) {
        $config = [PSCustomObject]@{ moduleName = 'SignModule' }
        if($Setting){ $config | Add-Member -NotePropertyName autoSignReleases -NotePropertyValue $Setting }
        $config | Export-Clixml -Path (Join-Path $folder 'moduleForgeConfig.xml')
        $workflow = Join-Path $folder '.github/workflows/simpleSigning.yml'
        if($NoWorkflow){ Remove-Item -LiteralPath $workflow -ErrorAction SilentlyContinue }else{ Set-Content -LiteralPath $workflow -Value 'name: Simple Signing' }
        (& $runStep (& $getStep $buildJobs.build 'Decide on signing') @{ NEXT_VERSION = $Version; DRY_RUN = "$DryRun" }).Outputs.start | Should -BeExactly $Expected
    }

    It 'only warns when Simple Signing doesn''t start, as a failed run couldn''t be signed later' {
        $step = (& $getStep $finaliseJobs.follow 'Start Simple Signing').ToString()
        $step | Should -Match ([regex]::Escape('gh workflow run simpleSigning.yml --ref $env:REF -f "run_id=$($env:GITHUB_RUN_ID)"'))
        $step | Should -Match 'write-warning'
        $step | Should -Not -Match 'throw'
        $step.TrimEnd() | Should -Match 'exit 0$'
    }

    Context 'Create new tag' {
        BeforeAll{ $tagStep = & $getStep $finaliseJobs.release 'Create new tag' }
        BeforeEach{ $ghCalls = [Collections.Generic.List[string]]::new() }

        It 'stops when <Taken> took its version while it built' -ForEach @(@{ Taken = 'v1.7.1+signed' }, @{ Taken = 'v1.8.0-prev001' }) {
            $tags = [ordered]@{ 'v1.7.0' = $commit; $Taken = $commit }
            { & $runStep $tagStep @{ NEXT_VERSION = '1.7.1-prev001'; COMMIT = $commit } } | Should -Throw "*$Taken was released while this ran*"
            $ghCalls | Where-Object { $_ -like '*git/refs*' } | Should -BeNullOrEmpty
        }

        It 'tags the version after a signed copy' {
            $tags = [ordered]@{ 'v1.7.0' = $commit; 'v1.7.1+signed' = $commit; 'v2' = $commit }
            $null = & $runStep $tagStep @{ NEXT_VERSION = '1.7.2-prev001'; COMMIT = $commit }
            $ghCalls[-1] | Should -Be "api repos/owner/SignModule/git/refs -f ref=refs/tags/v1.7.2-prev001 -f sha=$commit --silent"
        }
    }

    It 'never takes a signed copy''s tag for its own on a rerun' {
        @([regex]::Matches($buildText, 'git tag --points-at HEAD \| Where-Object \{ \$_ -cmatch \$semverTag -and \$_ -notlike ''\*\+\*'' \}')) | Should -HaveCount 2
        @([regex]::Matches($buildText, 'git tag --points-at HEAD')) | Should -HaveCount 2
    }
}

Describe 'The other workflows and signed copies' {
    It 'publishes or documents one only when it''s named, by its version without +signed: <File>' -ForEach @(
        @{ File = 'psgalleryRelease.yml.example' }
        @{ File = 'docsUpdate.yml.example' }
    ) {
        $text = (Get-Content -Path (Join-Path $workflows $File) -Raw)
        $text | Should -Match ([regex]::Escape('$_.tagName -notlike ''*+*'''))
        $text | Should -Match ([regex]::Escape('.Substring(1) -replace ''\+.*$'''))
    }

    It 'finds a signed copy''s release to write Build Test''s result in' {
        Get-Content -Path (Join-Path $workflows 'buildTest.yml.example') -Raw | Should -Match ([regex]::Escape('foreach($tag in "v$moduleVersion", "v$moduleVersion%2Bsigned")'))
    }
}
