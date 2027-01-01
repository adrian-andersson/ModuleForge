# NOTE: This lives in the dedicated /tests folder as what it checks is the workflow templates (source/resource), which
# aren't discovered alongside functions. The steps are read out of the workflows, so these tests run exactly what ships.
# InitializePackageSigning.Tests.ps1 and PackageSigning.Tests.ps1 test the scripts they call, and ReleaseSplit.Tests.ps1 how
# the files fit together.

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
    $signPath = Join-Path $workflows 'releaseModule.simpleSign.yml.example'
    $signText = (Get-Content -Path $signPath -Raw) -replace '\r\n', "`n"
    $buildText = (Get-Content -Path (Join-Path $workflows 'buildandrelease.yml') -Raw) -replace '\r\n', "`n"
    $jobs = & $jobsOf $signText
    $buildJobs = & $jobsOf $buildText
    #Every releaseModule.yml ends with these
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

    $folder = Join-Path ([IO.Path]::GetTempPath()) "mfSimpleSign-$([guid]::NewGuid().Guid.Substring(0,8))"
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

Describe 'SimpleSign''s releaseModule.yml' {
    It 'signs, tests what was signed, then finalises, and only when Build and Release calls it' {
        @($jobs.Keys) | Should -Be 'sign', 'test', 'finalise'
        $jobs.sign | Should -Match ([regex]::Escape("if: fromJSON(inputs.release).sign == 'true'"))
        $jobs.test | Should -Match '(?m)^    needs: sign$'
        $jobs.test | Should -Not -Match '(?m)^    if:' -Because 'it''s skipped with the sign job, and when that fails'
        $jobs.finalise | Should -Match ([regex]::Escape('needs: [sign, test]'))
        $triggers = [regex]::Match($signText, '(?ms)^on:\n(.*?)^\S').Groups[1].Value
        @([regex]::Matches($triggers, '(?m)^  (\w+):').ForEach{ $_.Groups[1].Value }) | Should -Be 'workflow_call'
    }

    It '<Result> when signing is <Sign>, the sign job is <SignJob> and the test job is <TestJob><Extra>' -ForEach @(
        @{ Result = 'releases'; Sign = 'true'; SignJob = 'success'; TestJob = 'success' }
        @{ Result = 'releases'; Sign = 'false'; SignJob = 'skipped'; TestJob = 'skipped' }
        @{ Result = 'releases nothing'; Sign = 'true'; SignJob = 'failure'; TestJob = 'skipped' }
        @{ Result = 'releases nothing'; Sign = 'true'; SignJob = 'success'; TestJob = 'failure' }
        @{ Result = 'releases nothing'; Sign = 'true'; SignJob = 'success'; TestJob = 'skipped' }
        #A job that's skipped for any other reason
        @{ Result = 'releases nothing'; Sign = 'true'; SignJob = 'skipped'; TestJob = 'skipped' }
        @{ Result = 'releases nothing'; Sign = 'true'; SignJob = 'success'; TestJob = 'success'; Extra = ', in a dry run'; DryRun = 'true' }
        @{ Result = 'releases nothing'; Sign = 'true'; SignJob = 'success'; TestJob = 'success'; Extra = ', once it''s cancelled'; Cancelled = 'true' }
    ) {
        $condition = ([regex]::Match($jobs.finalise, '(?ms)^    if: >-\n(.*?)\}\}').Groups[1].Value -replace '\s+', ' ').Replace('${{', '')
        #The expression as PowerShell, with each name's value in its place
        $values = [ordered]@{ '!cancelled()' = "('$Cancelled' -ne 'true')"; 'fromJSON(inputs.release).dry_run' = "'$DryRun'"; 'fromJSON(inputs.release).sign' = "'$Sign'"; 'needs.sign.result' = "'$SignJob'"; 'needs.test.result' = "'$TestJob'"; '&&' = '-and'; '||' = '-or'; '==' = '-eq'; '!=' = '-ne' }
        foreach($name in $values.Keys){ $condition.Contains($name) | Should -BeTrue; $condition = $condition.Replace($name, $values[$name]) }
        & ([scriptblock]::Create($condition)) | Should -Be ($Result -eq 'releases')
    }

    It 'lets the sign and test jobs only read, and releases what the sign job handed over, or the build job when it isn''t signed' {
        foreach($job in 'sign', 'test'){ $jobs[$job] | Should -Not -Match '(?m)^      \w[\w-]*: write' }
        $jobs.finalise | Should -Match ([regex]::Escape('release: ${{ needs.sign.outputs.release || inputs.release }}'))
        $jobs.finalise | Should -Match ([regex]::Escape('clm_check: ${{ needs.test.outputs.clm_check }}'))
        $jobs.finalise | Should -Not -Match 'secrets'
    }

    It 'uses Windows for both, as nothing else can sign or check a script' {
        foreach($job in 'sign', 'test'){ $jobs[$job] | Should -Match 'runs-on: windows-latest' }
        "$buildText$finaliseText" | Should -Not -Match 'windows-latest'
    }

    It 'gives the key to one step, in a job that installs nothing and runs none of the module' {
        @([regex]::Matches($signText, 'secrets\.SIGNING_CERTIFICATE \}\}')) | Should -HaveCount 1
        @([regex]::Matches($signText, 'secrets\.SIGNING_CERTIFICATE_PASSWORD \}\}')) | Should -HaveCount 1
        $step = $jobs.sign.Substring($jobs.sign.IndexOf('- name: Sign the package'))
        $step.Substring(0, $step.IndexOf('- name: Record the signed release')) | Should -Match 'secrets\.SIGNING_CERTIFICATE'
        $used = 'Get the package ready', 'Sign the package', 'Record the signed release' | ForEach-Object { (& $getStep $jobs.sign $_).Ast.FindAll({ $args[0] -is [Management.Automation.Language.CommandAst] }, $true) } | ForEach-Object { $_.GetCommandName() }
        $used | Should -Contain './scripts/signing/Invoke-MFPackageSigning.ps1'
        $used | Where-Object { $_ -match '^(Install-|Save-PSResource|Import-Module|Build-MFProject|Invoke-Pester|gh$|git$)' } | Should -BeNullOrEmpty
    }

    It 'checks out the commit that was built, with every token kept off disk' {
        $checkouts = [regex]::Matches($signText, 'uses: actions/checkout').Count
        $checkouts | Should -Be 2
        [regex]::Matches($signText, 'persist-credentials: false').Count | Should -Be $checkouts
        [regex]::Matches($signText, [regex]::Escape('ref: ${{ fromJSON(inputs.release).commit }}')).Count | Should -Be $checkouts
    }

    It 'downloads no ModuleForge to test what was signed, as nothing in the job uses it' {
        $jobs.test | Should -Match '-Bootstrap -Exclude ModuleForge'
    }

    It 'only reports CLMCheck, and never fails for it' {
        $jobs.test | Should -Match ([regex]::Escape('clm_check: ${{ steps.clm.outputs.summary }}'))
        $jobs.test | Should -Match '(?m)- name: CLMCheck.*\n +id: clm\n +continue-on-error: true'
    }

    It 'has scripts PowerShell can read, with no expression in them, and gives each script it calls the parameters it has' {
        $scripts = & (Join-Path $projectRoot 'tests/fixtures/Get-PipelineScript.ps1') -Path $signPath
        $scripts.Count | Should -BeGreaterThan 6
        foreach($script in $scripts)
        {
            $script.Text.Contains('${{') | Should -BeFalse -Because 'its value would be code'
            $errors = $null
            $ast = [Management.Automation.Language.Parser]::ParseInput($script.Text, [ref]$null, [ref]$errors)
            $errors | Should -BeNullOrEmpty -Because "the step at line $($script.Line) should parse"
            foreach($call in $ast.FindAll({ $args[0] -is [Management.Automation.Language.CommandAst] -and "$($args[0].GetCommandName())" -like '*scripts/*.ps1' }, $true))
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

    It 'reads only what the build job gives, as a name it doesn''t give is empty, with no error' {
        $given = [regex]::Matches([regex]::Match($buildJobs.build, '(?ms)^    outputs:\n(.*?)\n\n').Groups[1].Value, '(?m)^      (\w+):').ForEach{ $_.Groups[1].Value }
        $read = [regex]::Matches($signText, 'fromJSON\(inputs\.release\)\.(\w+)').ForEach{ $_.Groups[1].Value } | Sort-Object -Unique
        $read.Count | Should -BeGreaterThan 6
        $read | Where-Object { $_ -notin $given } | Should -BeNullOrEmpty
    }

    Context 'Getting it ready and signing it' {
        BeforeAll{
            #The scripts these steps call from the checkout, standing in for the real ones, which have tests of their own
            $null = New-Item -ItemType Directory -Path (Join-Path $folder 'scripts/signing'), (Join-Path $folder 'built') -Force
            Set-Content -LiteralPath (Join-Path $folder 'scripts/signing/Initialize-MFPackageSigning.ps1') -Value 'param($PackagePath, $ModuleName, $Destination); $null = New-Item -ItemType Directory -Path $Destination -Force; $copy = Copy-Item -LiteralPath $PackagePath -Destination $Destination -PassThru; Add-Content -LiteralPath $copy.FullName -Value ready; @{ SHA256 = (Get-FileHash -LiteralPath $copy.FullName).Hash.ToLower() }'
            Set-Content -LiteralPath (Join-Path $folder 'built/SignModule.1.7.1.nupkg') -Value 'package'
            Set-Content -LiteralPath (Join-Path $folder 'built/changelog.md') -Value '# Changes'
            $builtHash = { param([string]$Name) (Get-FileHash -LiteralPath (Join-Path $folder "built/$Name") -Algorithm SHA256).Hash.ToLower() }
            $readyStep = & $getStep $jobs.sign 'Get the package ready'
            $readyEnvironment = @{ MODULE_NAME = 'SignModule'; PACKAGE_NAME = 'SignModule.1.7.1.nupkg'; PACKAGE_SHA256 = & $builtHash 'SignModule.1.7.1.nupkg'; CHANGELOG_SHA256 = & $builtHash 'changelog.md' }
        }
        BeforeEach{ Remove-Item -LiteralPath (Join-Path $folder 'handover') -Recurse -Force -ErrorAction SilentlyContinue }

        It 'makes the package that was handed over ready, with its change log beside it' {
            $result = & $runStep $readyStep $readyEnvironment
            $result.Outputs.package_sha256 | Should -Be (Get-FileHash -LiteralPath (Join-Path $folder 'handover/SignModule.1.7.1.nupkg') -Algorithm SHA256).Hash.ToLower()
            Join-Path $folder 'handover/changelog.md' | Should -Exist
        }

        It 'stops before signing when <_> isn''t what the build job handed over' -ForEach 'SignModule.1.7.1.nupkg', 'changelog.md' {
            $changed = $readyEnvironment.Clone()
            $changed[$(if($_ -eq 'changelog.md'){ 'CHANGELOG_SHA256' }else{ 'PACKAGE_SHA256' })] = '00' * 32
            { & $runStep $readyStep $changed } | Should -Throw "*$_ has SHA-256*Nothing was signed*"
            Join-Path $folder 'handover' | Should -Not -Exist
        }

        It 'stops when <Name>, and leaves no key behind' -ForEach @(
            @{ Name = 'there is no certificate'; Change = @{ SIGNING_CERTIFICATE = '' }; Expected = '*secret is missing or empty, so nothing was signed*' }
            @{ Name = 'there is no password'; Change = @{ SIGNING_CERTIFICATE_PASSWORD = '' }; Expected = '*secret is missing or empty, so nothing was signed*' }
            @{ Name = 'the certificate isn''t base64'; Change = @{ SIGNING_CERTIFICATE = 'not base64!' }; Expected = '*isn''t a .pfx file as base64*' }
        ) {
            #A fake key, as nothing gets as far as opening it
            $environment = @{ MODULE_NAME = 'SignModule'; PACKAGE_NAME = 'SignModule.1.7.1.nupkg'; READY_SHA256 = '00' * 32; SIGNING_CERTIFICATE = [Convert]::ToBase64String([byte[]](1..20)); SIGNING_CERTIFICATE_PASSWORD = [guid]::NewGuid().Guid }
            foreach($key in $Change.Keys){ $environment[$key] = $Change[$key] }
            { & $runStep (& $getStep $jobs.sign 'Sign the package') $environment } | Should -Throw $Expected
            Get-ChildItem -Path $folder -Filter '*.pfx' | Should -BeNullOrEmpty
        }
    }

    Context 'What it hands over' {
        BeforeAll{
            #A real package, and the real scripts that record it, so this is the release.json and SBOM a signed release has
            $handover = Join-Path $folder 'handover'
            $null = New-Item -ItemType Directory -Path $handover -Force
            Get-ChildItem -LiteralPath $handover -File | Remove-Item
            New-Item -ItemType Directory -Path (Join-Path $folder 'scripts/signing') -Force | Out-Null
            foreach($name in 'New-MFReleaseSbom', 'New-MFReleaseIdentity'){ Copy-Item -LiteralPath (Join-Path $projectRoot "source/resource/scripts/signing/$name.ps1") -Destination (Join-Path $folder 'scripts/signing') -Force }
            $package = Join-Path $handover 'SignModule.1.7.1.nupkg'
            $zip = [IO.Compression.ZipFile]::Open($package, 'Create')
            try{
                foreach($file in @{ Name = 'SignModule.psd1'; Text = "@{ ModuleVersion = '1.7.1' }" }, @{ Name = 'SignModule.psm1'; Text = '#code' })
                {
                    $writer = [IO.StreamWriter]::new($zip.CreateEntry($file.Name).Open())
                    try{ $writer.Write($file.Text) }finally{ $writer.Dispose() }
                }
            }finally{
                $zip.Dispose()
            }
            $textHash = { param([string]$Text) [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Text))).ToLower() }
            $fileHash = { param([string]$Name) (Get-FileHash -LiteralPath (Join-Path $handover $Name) -Algorithm SHA256).Hash.ToLower() }
            Set-Content -LiteralPath (Join-Path $handover 'signing-certificates.p7b') -Value 'certificates'
            Set-Content -LiteralPath (Join-Path $handover 'changelog.md') -Value '# Changes'
            @{
                SHA256 = & $fileHash 'SignModule.1.7.1.nupkg'; Subject = 'CN=Contoso | Ltd'; Thumbprint = 'A1' * 32; NotAfter = [DateTime]'2030-01-01'; TimestampedBy = 'CN=Time'; LeftUnsigned = @()
                Files = @(@{ Name = 'SignModule.psd1'; SHA256 = & $textHash "@{ ModuleVersion = '1.7.1' }" }, @{ Name = 'SignModule.psm1'; SHA256 = & $textHash '#code' })
            } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $folder 'signed.json')
            $built = [ordered]@{
                next_version = '1.7.1'; module_name = 'SignModule'; commit = $commit; package_name = 'SignModule.1.7.1.nupkg'; package_sha256 = 'b1' * 32; changelog_sha256 = & $fileHash 'changelog.md'
                psd1_sha256 = 'c1' * 32; psm1_sha256 = 'c2' * 32; content_sha256 = 'c3' * 32; identity_sha256 = 'c4' * 32; psgallery = 'false'; psgallery_workflow = ''; sign = 'true'; artifact = 'release-package'; dry_run = 'false'
            }
            $recorded = & $runStep (& $getStep $jobs.sign 'Record the signed release') @{ RELEASE = $built | ConvertTo-Json; GITHUB_SERVER_URL = 'https://github.com'; GITHUB_REPOSITORY = 'owner/SignModule'; GITHUB_RUN_ID = '42'; GITHUB_RUN_ATTEMPT = '1' }
            $release = $recorded.Outputs.release | ConvertFrom-Json -AsHashtable
            $checkStep = & $getStep $finaliseJobs.release 'Check the package'
            $checkEnvironment = @{ PACKAGE_NAME = $release.package_name; PACKAGE_SHA256 = $release.package_sha256; CHANGELOG_SHA256 = $release.changelog_sha256; IDENTITY_SHA256 = $release.identity_sha256; SIGN = $release.sign }
        }

        It 'keeps what the build job said, and changes only what signing did' {
            foreach($name in 'next_version', 'module_name', 'commit', 'package_name', 'changelog_sha256', 'psgallery', 'sign', 'dry_run'){ $release[$name] | Should -BeExactly $built[$name] }
            $release.artifact | Should -BeExactly 'signed-package'
            $release.package_sha256 | Should -BeExactly (& $fileHash 'SignModule.1.7.1.nupkg')
            $release.psd1_sha256 | Should -BeExactly (& $textHash "@{ ModuleVersion = '1.7.1' }")
            $release.signed_by | Should -BeExactly 'CN=Contoso | Ltd'
            #It's what every step of finaliseRelease.yml reads
            $read = [regex]::Matches($finaliseText, 'fromJSON\(inputs\.release\)\.(\w+)').ForEach{ $_.Groups[1].Value } | Sort-Object -Unique
            $read | Where-Object { !$release.Contains($_) } | Should -BeNullOrEmpty
        }

        It 'records who signed it and what was signed in release.json, under the version''s own tag' {
            $identity = Get-Content -LiteralPath (Join-Path $handover 'release.json') -Raw | ConvertFrom-Json
            $identity.Tag | Should -BeExactly 'v1.7.1'
            $identity.Signed | Should -BeTrue
            $identity.Signature.Subject | Should -BeExactly 'CN=Contoso | Ltd'
            $identity.Signature.UnsignedPackageSHA256 | Should -BeExactly ('b1' * 32)
            $identity.Sbom.SHA256 | Should -BeExactly (& $fileHash 'bom.json')
        }

        It 'passes finaliseRelease.yml''s check, until <_> changes on the way' -ForEach 'SignModule.1.7.1.nupkg', 'changelog.md', 'release.json', 'bom.json', 'signing-certificates.p7b' {
            (& $runStep $checkStep $checkEnvironment).Log | Should -Match 'match what was handed over and tested'
            $path = Join-Path $handover $_
            $before = [IO.File]::ReadAllBytes($path)
            try{
                Add-Content -LiteralPath $path -Value ' '
                { & $runStep $checkStep $checkEnvironment } | Should -Throw '*has SHA-256*Nothing was released*'
                Remove-Item -LiteralPath $path
                if($_ -notlike '*.nupkg' -and $_ -ne 'changelog.md'){ { & $runStep $checkStep $checkEnvironment } | Should -Throw '*as it''s missing*Nothing was released*' }
            }finally{
                [IO.File]::WriteAllBytes($path, $before)
            }
        }

        It 'stops when a release that should be signed isn''t, or one that shouldn''t be is' {
            { & $runStep $checkStep ($checkEnvironment.Clone() | ForEach-Object { $_.SIGN = 'false'; $_ }) } | Should -Throw '*This release shouldn''t be signed, but release.json says it is. Nothing was released*'
            $path = Join-Path $handover 'release.json'
            $before = [IO.File]::ReadAllBytes($path)
            try{
                '{ "Signed": false }' | Set-Content -LiteralPath $path
                { & $runStep $checkStep ($checkEnvironment.Clone() | ForEach-Object { $_.IDENTITY_SHA256 = & $fileHash 'release.json'; $_ }) } | Should -Throw '*This release should be signed, but release.json says it isn''t. Nothing was released*'
            }finally{
                [IO.File]::WriteAllBytes($path, $before)
            }
        }

        It 'says why when GitHub drops what the sign job handed over, as it held a secret''s value' {
            { & $runStep (& $getStep $jobs.test 'Check the signed package') @{ SIGNED = '' } } | Should -Throw '*a password that''s a short, common word does this*Nothing was released*'
        }

        Context 'and what is made of it' {
            BeforeAll{
                $releaseStep = & $getStep $finaliseJobs.release 'Create GitHub Release'
                $releaseEnvironment = @{ NEXT_VERSION = '1.7.1'; MODULE_NAME = 'SignModule'; NUPKG_PATH = $package; CHANGELOG_PATH = Join-Path $handover 'changelog.md'; PSD1_SHA256 = $release.psd1_sha256; PSM1_SHA256 = $release.psm1_sha256; CONTENT_SHA256 = $release.content_sha256 }
            }
            BeforeEach{
                $ghCalls = [Collections.Generic.List[string]]::new()
                $existing = $null
                $uploadFails = $false
            }

            It 'makes the release with every file in one command, so it''s never there without them' {
                $null = & $runStep $releaseStep $releaseEnvironment
                $made = @($ghCalls | Where-Object { $_ -like 'release create v1.7.1 *' })
                $made | Should -HaveCount 1
                foreach($name in 'SignModule.1.7.1.nupkg', 'release.json', 'bom.json', 'signing-certificates.p7b'){ $made[0] | Should -Match ([regex]::Escape((Join-Path $handover $name))) }
                $made[0] | Should -Match '--verify-tag'
                $ghCalls | Where-Object { $_ -like 'release upload*' } | Should -BeNullOrEmpty
            }

            It 'lists the checksum of each script beside the module file, and none in a folder' {
                $path = Join-Path $handover 'release.json'
                $before = [IO.File]::ReadAllBytes($path)
                try{
                    @{ Signed = $false; Files = [ordered]@{ 'SignModule.Main.ps1' = 'd1' * 32; 'SignModule.Types.ps1' = 'd2' * 32; 'SignModule.psm1' = 'd3' * 32; 'resource/other.ps1' = 'd4' * 32 } } | ConvertTo-Json | Set-Content -LiteralPath $path
                    $null = & $runStep $releaseStep $releaseEnvironment
                    $ghCalls[-1] | Should -Match "(?m)^SignModule\.Main\.ps1: $('d1' * 32)\s*$"
                    $ghCalls[-1] | Should -Match "(?m)^SignModule\.Types\.ps1: $('d2' * 32)\s*$"
                    $ghCalls[-1] | Should -Not -Match 'd3d3|other\.ps1'
                }finally{
                    [IO.File]::WriteAllBytes($path, $before)
                }
            }

            It 'says who signed it in the notes, and CLMCheck when it was checked' {
                $null = & $runStep $releaseStep ($releaseEnvironment + @{ CLM_CHECK = 'Fail, with 14 findings unsigned and 1 signed' })
                $ghCalls[-1] | Should -Match "By ``CN=Contoso \| Ltd``, whose certificate has the SHA-256 thumbprint ``$('a1' * 32)``"
                $ghCalls[-1] | Should -Match '(?m)^CLMCheck: Fail, with 14 findings unsigned and 1 signed'
                $null = & $runStep $releaseStep ($releaseEnvironment + @{ CLM_CHECK = '' })
                $ghCalls[-1] | Should -Not -Match 'CLMCheck'
            }

            It 'says nothing of signing, and looks for no certificates, for one that isn''t signed' {
                $path = Join-Path $handover 'release.json'
                $before = [IO.File]::ReadAllBytes($path)
                try{
                    '{ "Signed": false }' | Set-Content -LiteralPath $path
                    $null = & $runStep $releaseStep $releaseEnvironment
                    $ghCalls[-1] | Should -Match 'bom\.json'
                    $ghCalls[-1] | Should -Not -Match 'Signed|signing-certificates'
                }finally{
                    [IO.File]::WriteAllBytes($path, $before)
                }
            }

            It 'fails when a file doesn''t upload' {
                $uploadFails = $true
                { & $runStep $releaseStep $releaseEnvironment } | Should -Throw '*Unable to create release v1.7.1 with its files*'
            }

            It 'leaves a release that''s out as it is, and makes a draft that never was again' {
                $code = $releaseStep.ToString().Replace('exit 0', 'return')
                $existing = @{ isDraft = $false }
                (& $runStep ([scriptblock]::Create($code)) $releaseEnvironment).Log | Should -Match 'already exists, so it is left as it is'
                $ghCalls | Should -HaveCount 1
                $existing = @{ isDraft = $true }
                $null = & $runStep $releaseStep $releaseEnvironment
                $ghCalls[2] | Should -Be 'release delete v1.7.1 --yes'
                $ghCalls[3] | Should -BeLike 'release create v1.7.1 *'
            }

            It 'names who signed it in the Release summary, without breaking the table' {
                $summaryPath = Join-Path $folder 'summary.md'
                Remove-Item -LiteralPath $summaryPath -ErrorAction SilentlyContinue
                $null = & $runStep (& $getStep $finaliseJobs.follow 'Release summary') @{ NEXT_VERSION = '1.7.1'; MODULE_NAME = 'SignModule'; SIGNED_BY = $release.signed_by }
                Get-Content -LiteralPath $summaryPath -Raw | Should -Match '\| Signed \| By CN=Contoso \\\| Ltd \|'
            }
        }
    }
}

Describe 'Build and Release and signing' {
    BeforeAll{
        #A project's settings, with only the ones given
        $setConfig = {
            param([hashtable]$Setting = @{})
            $config = [PSCustomObject]@{ moduleName = 'SignModule' }
            foreach($name in $Setting.Keys){ $config | Add-Member -NotePropertyName $name -NotePropertyValue $Setting[$name] }
            $config | Export-Clixml -Path (Join-Path $folder 'moduleForgeConfig.xml')
        }
        $signStep = & $getStep $buildJobs.build 'Decide on signing'
        $signEnvironment = @{ NEXT_VERSION = '1.7.0'; DRY_RUN = 'false'; BRANCH = 'main'; REF_TYPE = 'branch'; DEFAULT_BRANCH = 'main' }
        $with = { param([hashtable]$Change = @{}) $copy = $signEnvironment.Clone(); foreach($key in $Change.Keys){ $copy[$key] = $Change[$key] }; $copy }
    }

    It 'has no signing in it, only whether to' {
        "$buildText$finaliseText" | Should -Not -Match 'secrets\.SIGNING|Invoke-MFPackageSigning|simpleSigning'
        $buildJobs.build | Should -Match ([regex]::Escape('sign: ${{ steps.signing.outputs.sign }}'))
        $buildJobs.release | Should -Match '(?m)^    secrets: inherit'
    }

    It 'gives <Expected> for <Version> when ReleaseBehaviour is "<Behaviour>" and SignPrereleases is <Prereleases>' -ForEach @(
        @{ Behaviour = $null; Version = '1.7.0'; Expected = 'false' }
        @{ Behaviour = 'NoSign'; Version = '1.7.0'; Expected = 'false' }
        #On its own, the setting for prereleases does nothing
        @{ Behaviour = 'NoSign'; Prereleases = $true; Version = '1.7.0-prev003'; Expected = 'false' }
        @{ Behaviour = 'SimpleSign'; Version = '1.7.0'; Expected = 'true' }
        @{ Behaviour = 'SimpleSign'; Version = '1.7.0-prev003'; Expected = 'false' }
        @{ Behaviour = 'SimpleSign'; Prereleases = $false; Version = '1.7.0-prev003'; Expected = 'false' }
        @{ Behaviour = 'SimpleSign'; Prereleases = $true; Version = '1.7.0-prev003'; Expected = 'true' }
        @{ Behaviour = 'SimpleSign'; Prereleases = $true; Version = '1.7.0'; Expected = 'true' }
    ) {
        $setting = @{}
        if($Behaviour){ $setting.releaseBehaviour = $Behaviour }
        if($null -ne $Prereleases){ $setting.signPrereleases = $Prereleases }
        & $setConfig $setting
        $result = & $runStep $signStep (& $with @{ NEXT_VERSION = $Version })
        $result.Outputs.sign | Should -BeExactly $Expected
        $result.Outputs.reason | Should -Match '^without signing'
        if($Behaviour -eq 'SimpleSign' -and $Expected -eq 'false'){ $result.Outputs.reason | Should -Match 'as it''s a prerelease and signPrereleases is off' }
    }

    It 'signs only from <Allowed>: <From> <Outcome>' -ForEach @(
        @{ Allowed = 'the default branch'; From = 'main'; Change = @{}; Outcome = 'signs' }
        @{ Allowed = 'the default branch'; From = 'another'; Change = @{ BRANCH = 'feat/x' }; Outcome = 'stops' }
        @{ Allowed = 'the default branch'; From = 'one that differs only in case'; Change = @{ BRANCH = 'Main' }; Outcome = 'stops' }
        @{ Allowed = 'the default branch'; From = 'a tag with its name'; Change = @{ REF_TYPE = 'tag' }; Outcome = 'stops' }
        @{ Allowed = 'limitReleasesToBranches'; Limit = 'release/*'; From = 'one it lists'; Change = @{ BRANCH = 'release/1' }; Outcome = 'signs' }
        @{ Allowed = 'limitReleasesToBranches'; Limit = 'release/*'; From = 'main'; Change = @{}; Outcome = 'stops' }
    ) {
        & $setConfig (@{ releaseBehaviour = 'SimpleSign' } + $(if($Limit){ @{ limitReleasesToBranches = [string[]]@($Limit) } }else{ @{} }))
        if($Outcome -eq 'signs')
        {
            (& $runStep $signStep (& $with $Change)).Outputs.sign | Should -BeExactly 'true'
            return
        }
        { & $runStep $signStep (& $with $Change) } | Should -Throw '*v1.7.0 would be signed, but only * can sign*Nothing was released*'
        #A dry run releases nothing, so it only goes without
        $dry = & $runStep $signStep (& $with ($Change + @{ DRY_RUN = 'true' }))
        $dry.Outputs.sign | Should -BeExactly 'false'
        $dry.Outputs.reason | Should -Match '^without signing, as only '
    }

    It 'signs in a dry run from a branch that can, so the signing is tried out' {
        & $setConfig @{ releaseBehaviour = 'SimpleSign' }
        (& $runStep $signStep (& $with @{ DRY_RUN = 'true' })).Outputs.sign | Should -BeExactly 'true'
        $jobs.sign | Should -Match ([regex]::Escape('retention-days: ${{ fromJSON(inputs.release).dry_run == ''true'' && 1 || 0 }}'))
    }

    It '<Outcome> before anything is built when the setting is "<Setting>" and releaseModule.yml is <File>' -ForEach @(
        @{ Setting = $null; File = 'NoSign'; Outcome = 'passes' }
        @{ Setting = 'NoSign'; File = 'NoSign'; Outcome = 'passes' }
        @{ Setting = 'SimpleSign'; File = 'SimpleSign'; Outcome = 'passes' }
        @{ Setting = 'SimpleSign'; File = 'NoSign'; Outcome = 'stops' }
        @{ Setting = 'NoSign'; File = 'SimpleSign'; Outcome = 'stops' }
        #One from before the line
        @{ Setting = 'SimpleSign'; File = 'older'; Outcome = 'stops' }
        @{ Setting = 'NoSign'; File = 'older'; Outcome = 'passes' }
    ) {
        & $setConfig $(if($Setting){ @{ releaseBehaviour = $Setting } }else{ @{} })
        $target = Join-Path $folder '.github/workflows/releaseModule.yml'
        switch($File)
        {
            'NoSign' { Copy-Item -LiteralPath (Join-Path $workflows 'releaseModule.yml') -Destination $target }
            'SimpleSign' { Copy-Item -LiteralPath $signPath -Destination $target }
            'older' { Set-Content -LiteralPath $target -Value 'name: Release Module' }
        }
        $step = & $getStep $buildJobs.build 'Check how it releases'
        if($Outcome -eq 'passes'){ (& $runStep $step).Log | Should -Match "This project releases with $(if($Setting){ $Setting }else{ 'NoSign' })" }
        else{ { & $runStep $step } | Should -Throw "*releaseModule.yml is the one for *Update-MFProject -ReleaseBehaviour $Setting*Nothing was built*" }
    }

    Context 'Create new tag' {
        BeforeAll{ $tagStep = & $getStep $finaliseJobs.release 'Create new tag' }
        BeforeEach{ $ghCalls = [Collections.Generic.List[string]]::new() }

        #1.7's early prereleases tagged a signed copy with +signed, so a project that ran one has such tags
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
