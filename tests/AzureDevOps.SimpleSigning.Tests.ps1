# NOTE: This lives in the dedicated /tests folder as what it checks is the Azure DevOps pipeline templates and their
# script (source/resource), which aren't discovered alongside functions. The steps are read out of the pipelines, so these
# tests run exactly what ships. SimpleSigning.Workflow.Tests.ps1 does the same for GitHub, and SigningSource.Tests.ps1 and
# PackageSigning.Tests.ps1 test the scripts both platforms call.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $pipelines = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines'
    $signPath = Join-Path $pipelines 'simpleSigning.yml.example'
    $signText = (Get-Content -Path $signPath -Raw) -replace '\r\n', "`n"
    $buildText = (Get-Content -Path (Join-Path $pipelines 'buildAndRelease.yml') -Raw) -replace '\r\n', "`n"
    $finaliseText = (Get-Content -Path (Join-Path $pipelines 'finaliseRelease.yml') -Raw) -replace '\r\n', "`n"
    $jobsOf = {
        param([string]$Text)
        $found = [ordered]@{}
        foreach($name in [regex]::Matches($Text, '(?m)^ *- job: (\w+)$').ForEach{ $_.Groups[1].Value }){ $found[$name] = [regex]::Match($Text, "(?ms)^ *- job: $name`$.*?(?=^ *- job: |\z)").Value }
        $found
    }
    $jobs = & $jobsOf $signText
    $buildJobs = & $jobsOf $buildText
    $buildJobs.release = (& $jobsOf $finaliseText).release

    #A step's script, ready to run, by its display name
    $getStep = {
        param([string]$Source, [string]$DisplayName)
        $lines = $Source -split '\n'
        $display = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq "displayName: '$DisplayName'" })
        if($display -lt 0){ throw "There is no step named $DisplayName" }
        $first = $display
        while($lines[$first].Trim() -ne '- pwsh: |'){ $first-- }
        $indent = $lines[$first + 1].Length - $lines[$first + 1].TrimStart().Length
        $code = for($i = $first + 1; $i -lt $display; $i++)
        {
            if($lines[$i].Trim() -and ($lines[$i].Length - $lines[$i].TrimStart().Length) -lt $indent){ break }
            if($lines[$i].Length -ge $indent){ $lines[$i].Substring($indent) }else{ '' }
        }
        [scriptblock]::Create($code -join "`n")
    }

    . (Join-Path $projectRoot 'tests/fixtures/GitRepoFixture.ps1')
    #v1.7.0 is on main, and a branch nobody reviewed has a commit of its own
    $repo = New-MFTestGitRepo -Checkout main -History @(
        @{ Message = 'feat: first'; Tag = 'v1.6.0' }
        @{ Message = 'feat: second'; Tag = 'v1.7.0', 'v1' }
        @{ Message = 'feat: third' }
        @{ Message = 'feat: forged'; Branch = 'feat/forged'; Tag = 'v1.7.1-prev001' }
    )
    $commit = git -C $repo rev-parse v1.7.0
    $forged = git -C $repo rev-parse feat/forged
    #As a clone has them
    foreach($branch in 'main', 'feat/forged'){ git -C $repo update-ref "refs/remotes/origin/$branch" "refs/heads/$branch" }

    $agentTemp = Join-Path $repo '.git/agentTemp'
    $workspace = Join-Path $repo '.git/workspace'
    $null = New-Item -ItemType Directory -Path $agentTemp, $workspace -Force
    #Runs a script from the repository, with these environment variables, and puts back what was there. Its output
    #variables are read from its log, as Azure DevOps reads them
    $runStep = {
        param([scriptblock]$Code, [hashtable]$Environment = @{})
        $stepEnv = @{
            AGENT_TEMPDIRECTORY = $agentTemp; PIPELINE_WORKSPACE = $workspace; SYSTEM_ACCESSTOKEN = 'none'; COLLECTION_URI = 'https://dev.azure.com/contoso/'; PROJECT = 'Project'; PROJECT_ID = 'p1'; REPOSITORY_ID = 'r1'
            SYSTEM_COLLECTIONURI = 'https://dev.azure.com/contoso/'; SYSTEM_TEAMPROJECTID = 'p1'; BUILD_REPOSITORY_ID = 'r1'; BUILD_SOURCEBRANCH = 'refs/heads/main'
        }
        foreach($name in $Environment.Keys){ $stepEnv[$name] = $Environment[$name] }
        $saved = @{}
        foreach($name in $stepEnv.Keys){ $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $stepEnv[$name]) }
        Push-Location $repo
        try{ $log = & $Code *>&1 | Out-String -Width 500 }finally{
            Pop-Location
            foreach($name in $saved.Keys){ [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
        }
        $outputs = @{}
        foreach($match in [regex]::Matches($log, '##vso\[task\.setvariable variable=(\w+)(?:;isOutput=true)?\](\S*)')){ $outputs[$match.Groups[1].Value] = $match.Groups[2].Value }
        [PSCustomObject]@{ Outputs = $outputs; Log = $log }
    }
}

AfterAll{
    #git makes its object files read-only, so -Force
    Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Get-MFAzureSigningRun' {
    BeforeAll{
        $runScript = Join-Path $projectRoot 'source/resource/scripts/signing/Get-MFAzureSigningRun.ps1'
        #Stands in for the REST API, and answers from $azure, what Azure DevOps says
        Mock -CommandName Invoke-RestMethod -MockWith {
            $calls.Add("$Uri")
            $answer = switch -Regex ("$Uri" -replace '^https://dev\.azure\.com/contoso/p1/_apis/', '')
            {
                '^git/repositories/r1\?' { @{ defaultBranch = 'refs/heads/main' } }
                '^build/definitions\?' { @{ value = @($azure.OtherDefinition, $azure.Definition) } }
                '^build/definitions/5\?revision=3&' { $azure.Definition }
                '^build/builds\?' { @{ value = $azure.Found } }
                '^build/builds/42\?' { if($azure.Runs.Count -gt 1){ $azure.Runs.Dequeue() }else{ $azure.Runs.Peek() } }
                '^build/builds/42/artifacts\?artifactName=([\w-]+)&' { if($Matches[1] -in $azure.Artifacts){ @{ resource = @{ downloadUrl = "https://example.invalid/$($Matches[1])" } } } }
            }
            if($null -eq $answer){ throw 'Response status code does not indicate success: 404 (Not Found).' }
            $answer | ConvertTo-Json -Depth 6 | ConvertFrom-Json
        }
        #A zip with the artifact's files in a folder named for it, as Azure DevOps gives
        Mock -CommandName Invoke-WebRequest -MockWith {
            $calls.Add("$Uri")
            $name = Split-Path -Path $Uri -Leaf
            $folder = Join-Path $TestDrive "$([guid]::NewGuid().ToString('n'))/$name"
            $null = New-Item -ItemType Directory -Path $folder
            "{ ""Tag"": ""$($azure.Released)"" }" | Set-Content -LiteralPath (Join-Path $folder 'release.json')
            Compress-Archive -Path $folder -DestinationPath $OutFile
        }
        Mock -CommandName Start-Sleep -MockWith {}
        $find = {
            param([hashtable]$Parameters = @{ RunId = '42' }, [hashtable]$Environment = @{})
            $script:result = $null
            $null = & $runStep { $script:result = & $runScript @Parameters -Destination (Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))) } $Environment
            $script:result
        }
    }

    BeforeEach{
        $calls = [Collections.Generic.List[string]]::new()
        $goodRun = @{ id = 42; status = 'completed'; result = 'succeeded'; reason = 'manual'; sourceBranch = 'refs/heads/main'; sourceVersion = $commit; repository = @{ id = 'r1' }; definition = @{ id = 5; revision = 3 } }
        $azure = @{
            Definition = @{ id = 5; process = @{ yamlFilename = '/.azuredevops/pipelines/buildAndRelease.yml' }; repository = @{ id = 'r1'; name = 'SignModule' } }
            OtherDefinition = @{ id = 6; process = @{ yamlFilename = '.azuredevops/pipelines/pesterTest.yml' }; repository = @{ id = 'r1'; name = 'SignModule' } }
            Runs = [Collections.Generic.Queue[object]]::new()
            #The same version, tried three times: on another commit, failed, then released
            Found = @(@{ id = 40; result = 'succeeded'; sourceVersion = $forged }, @{ id = 43; result = 'failed'; sourceVersion = $commit }, @{ id = 42; result = 'succeeded'; sourceVersion = $commit })
            Released = 'v1.7.0'
            Artifacts = 'release-package', 'release-identity'
        }
        $azure.Runs.Enqueue($goodRun)
    }

    It 'returns what the run made' {
        $result = & $find
        $result.RunId | Should -Be '42'
        $result.Tag | Should -Be 'v1.7.0'
        $result.Commit | Should -Be $commit
        $result.Branch | Should -Be 'main'
        $result.Tags | Should -Be 'v1.6.0', 'v1.7.0', 'v1.7.1-prev001' -Because 'v1 isn''t a whole version'
        Test-Path -LiteralPath $result.IdentityPath | Should -BeTrue
        Join-Path $result.PackageFolder 'release.json' | Should -Exist
    }

    It 'finds the run that released a tag, on the tag''s own commit' {
        (& $find @{ Tag = 'v1.7.0' }).RunId | Should -Be '42'
        $calls | Where-Object { $_ -like '*build/builds?definitions=5&buildNumber=v1.7.0&*' } | Should -HaveCount 1
    }

    It 'takes the newest release that isn''t signed when it''s given nothing' {
        git -C $repo tag v1.7.2 $commit
        git -C $repo tag v1.7.3+signed $commit
        try{
            $azure.Released = 'v1.7.2'
            (& $find @{}).Tag | Should -Be 'v1.7.2'
        }finally{
            git -C $repo tag --delete v1.7.2 v1.7.3+signed
        }
    }

    It 'waits for a run that''s still finishing, as Build and Release starts signing as its last step' {
        $azure.Runs.Clear()
        foreach($attempt in 1..2){ $azure.Runs.Enqueue(@{ id = 42; status = 'inProgress' }) }
        $azure.Runs.Enqueue($goodRun)
        (& $find).Tag | Should -Be 'v1.7.0'
        Should -Invoke -CommandName Start-Sleep -Times 2 -Exactly
    }

    It 'gives up on a run that never finishes, saying it may be waiting for this one''s agent' {
        $goodRun.status = 'inProgress'
        { & $find @{ RunId = '42'; WaitMinutes = 0 } } | Should -Throw '*still inProgress after 0 minutes, so nothing was signed*waiting for the agent this run has*rerun this job'
        $calls | Where-Object { $_ -like '*artifacts*' } | Should -BeNullOrEmpty
    }

    It 'won''t trust a run that <Name>, and downloads nothing from it' -ForEach @(
        @{ Name = 'ran another file'; Change = { $azure.Definition.process.yamlFilename = '.azuredevops/pipelines/evil.yml' }; Expected = '*ran .azuredevops/pipelines/evil.yml*not this repository''s Build and Release*' }
        @{ Name = 'ran a file from another repository'; Change = { $azure.Definition.repository.id = 'r2' }; Expected = '*not this repository''s Build and Release*' }
        @{ Name = 'built another repository'; Change = { $goodRun.repository.id = 'r2' }; Expected = '*code from another repository*' }
        @{ Name = 'was started by a pull request'; Change = { $goodRun.reason = 'pullRequest' }; Expected = '*started by pullRequest*' }
        @{ Name = 'failed'; Change = { $goodRun.result = 'failed' }; Expected = '*ended as failed, not succeeded*' }
        @{ Name = 'came from a branch nobody reviewed'; Change = { $goodRun.sourceBranch = 'refs/heads/feat/forged'; $goodRun.sourceVersion = $forged }; Expected = '*ran from refs/heads/feat/forged, and only main can release a version to sign*' }
        @{ Name = 'came from a branch that differs only in case'; Change = { $goodRun.sourceBranch = 'refs/heads/Main' }; Expected = '*ran from refs/heads/Main*' }
        @{ Name = 'came from a tag'; Change = { $goodRun.sourceBranch = 'refs/tags/main' }; Expected = '*ran from refs/tags/main*' }
        @{ Name = 'names main, but ran on a commit that isn''t part of it'; Change = { $goodRun.sourceVersion = $forged }; Expected = '*which isn''t part of main*' }
        @{ Name = 'ran on a commit that isn''t here'; Change = { $goodRun.sourceVersion = 'ab' * 20 }; Expected = '*which isn''t part of main*' }
    ) {
        . $Change
        { & $find } | Should -Throw $Expected
        $calls | Where-Object { $_ -like '*artifacts*' -or $_ -like '*example.invalid*' } | Should -BeNullOrEmpty
    }

    It 'takes the branches limitReleasesToBranches allows, wildcards included, for the run and for itself' {
        $goodRun.sourceBranch = 'refs/heads/feat/forged'
        $goodRun.sourceVersion = $forged
        $azure.Released = 'v1.7.1-prev001'
        (& $find @{ RunId = '42'; AllowedBranch = 'main', 'feat/*' }).Branch | Should -Be 'feat/forged'
        { & $find @{ RunId = '42'; AllowedBranch = 'feat/*' } } | Should -Throw '*Simple Signing can''t run from refs/heads/main. Run it from feat/`**'
        { & $find -Environment @{ BUILD_SOURCEBRANCH = 'refs/heads/feat/forged' } } | Should -Throw '*Simple Signing can''t run from refs/heads/feat/forged. Run it from main*'
    }

    It 'stops when <Name>' -ForEach @(
        @{ Name = 'the tag is on another commit'; Change = { $azure.Released = 'v1.6.0' }; Expected = '*v1.6.0 is on*the tag has moved since*' }
        @{ Name = 'there''s no such tag'; Change = { $azure.Released = 'v1.9.0' }; Expected = '*v1.9.0 is on no commit, as there''s no such tag*' }
        @{ Name = 'the run released another tag than the one asked for'; Tag = 'v1.7.0'; Change = { $azure.Released = 'v1.6.0' }; Expected = '*Run 42 released v1.6.0, not v1.7.0*' }
        @{ Name = 'the run made no release'; Change = { $azure.Artifacts = @('release-package') }; Expected = '*no release-identity artifact*dry run*' }
        @{ Name = 'no run is left for the tag'; Tag = 'v1.7.0'; Change = { $azure.Found = @($azure.Found[0]) }; Expected = '*No Build and Release run was found for v1.7.0*' }
        @{ Name = 'no pipeline runs Build and Release'; Tag = 'v1.7.0'; Change = { $azure.Definition.process.yamlFilename = 'other.yml' }; Expected = '*No pipeline in this project runs*' }
    ) {
        . $Change
        $parameters = if($Tag){ @{ Tag = $Tag } }else{ @{ RunId = '42' } }
        { & $find $parameters } | Should -Throw $Expected
    }

    It 'refuses a tag or a run id that isn''t one, and a signed copy' {
        { & $find @{ RunId = '4 2' } } | Should -Throw '*isn''t a run id*'
        { & $find @{ Tag = '../x' } } | Should -Throw '*isn''t a release''s tag*'
        { & $find @{ Tag = 'v1.6.1+signed' } } | Should -Throw '*is signed already*'
        $calls | Should -BeNullOrEmpty
    }
}

Describe 'Azure DevOps Simple Signing' {
    It 'checks, signs, tests, then releases, and only by hand or by Build and Release' {
        @($jobs.Keys) | Should -Be 'check', 'sign', 'test', 'release'
        $jobs.sign | Should -Match '\n  dependsOn: check\n'
        $jobs.test | Should -Match '\n  dependsOn:\n  - check\n  - sign\n'
        $jobs.release | Should -Match '\n    dependsOn:\n    - check\n    - sign\n    - test\n'
        $signText | Should -Match '(?m)^trigger: none\npr: none$'
        $signText | Should -Match ([regex]::Escape("- `${{ if eq(parameters.dry_run, false) }}:`n  - job: release`n"))
        $signText | Should -Not -Match '(?m)^\s+condition:' -Because 'a job here runs only when the ones before it passed'
    }

    It 'uses Windows only to sign and to test what was signed' {
        foreach($job in 'check', 'release'){ $jobs[$job] | Should -Match "vmImage: 'ubuntu-latest'" }
        foreach($job in 'sign', 'test'){ $jobs[$job] | Should -Match "vmImage: 'windows-latest'" }
    }

    It 'gives the key to one step, in a job that installs nothing and runs none of the module' {
        foreach($name in 'SIGNING_CERTIFICATE', 'SIGNING_CERTIFICATE_PASSWORD'){ @([regex]::Matches($signText, "(?m)^      $($name): \`$\($name\)$")) | Should -HaveCount 1 }
        $step = $jobs.sign.Substring($jobs.sign.IndexOf('displayName: ''Sign the package'''))
        $step.Substring(0, $step.IndexOf('- pwsh: |')) | Should -Match 'SIGNING_CERTIFICATE: '
        $used = 'Sign the package', 'Record the signed release' | ForEach-Object { (& $getStep $jobs.sign $_).Ast.FindAll({ $args[0] -is [Management.Automation.Language.CommandAst] }, $true) } | ForEach-Object { $_.GetCommandName() }
        $used | Should -Contain './scripts/signing/Invoke-MFPackageSigning.ps1'
        $used | Where-Object { $_ -match '^(Install-|Save-PSResource|Import-Module|Build-MFProject|Invoke-Pester|git$)' } | Should -BeNullOrEmpty
    }

    It 'checks out nothing in the job that can release, and keeps every token off disk' {
        $jobs.release | Should -Match '\n    - checkout: none'
        @([regex]::Matches($signText, '- checkout: self')).Count | Should -Be @([regex]::Matches($signText, 'persistCredentials: false')).Count
    }

    It 'has scripts PowerShell can read, and gives each script it calls the parameters it has' {
        $scripts = & (Join-Path $projectRoot 'tests/fixtures/Get-PipelineScript.ps1') -Path $signPath
        $scripts.Count | Should -BeGreaterThan 8
        foreach($script in $scripts)
        {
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

    It 'reads only the outputs that the jobs before it set' {
        #check.x and record.x, by the step''s name, or publishFeed from the feed step
        $set = foreach($job in $jobs.Keys)
        {
            foreach($step in [regex]::Matches($jobs[$job], '(?ms)^ *- pwsh: \|.*?(?=^ *- (?:pwsh|publish|task|download|checkout|\$)|\z)').Value)
            {
                $name = [regex]::Match($step, '(?m)^ +name: (\w+)$').Groups[1].Value
                if(!$name){ continue }
                foreach($match in [regex]::Matches($step, '(?m)^ +(\w+) = .*$|variable=(\w+);isOutput=true')){ "$job/$name.$($match.Groups[1].Value)$($match.Groups[2].Value)" }
            }
        }
        $read = [regex]::Matches($signText, "dependencies\.(\w+)\.outputs\['([\w.]+)'\]").ForEach{ "$($_.Groups[1].Value)/$($_.Groups[2].Value)" } | Sort-Object -Unique
        $read.Count | Should -BeGreaterThan 10
        foreach($name in $read){ $set | Should -Contain $name }
    }

    It 'stops before signing when <Name>' -ForEach @(
        @{ Name = 'there is no certificate'; Change = @{ SIGNING_CERTIFICATE = '' }; Expected = '*secret variable is missing or empty, so nothing was signed*' }
        #What Azure DevOps leaves when there's no such variable
        @{ Name = 'the certificate''s variable isn''t there'; Change = @{ SIGNING_CERTIFICATE = '$(SIGNING_CERTIFICATE)' }; Expected = '*secret variable is missing or empty*' }
        @{ Name = 'the password''s variable isn''t there'; Change = @{ SIGNING_CERTIFICATE_PASSWORD = '$(SIGNING_CERTIFICATE_PASSWORD)' }; Expected = '*secret variable is missing or empty*' }
        @{ Name = 'the certificate isn''t base64'; Change = @{ SIGNING_CERTIFICATE = 'not base64!' }; Expected = '*isn''t a .pfx file as base64*' }
    ) {
        $unsigned = Join-Path $workspace 'signing-source/unsigned'
        $null = New-Item -ItemType Directory -Path $unsigned -Force
        Set-Content -Path (Join-Path $unsigned 'SignModule.1.7.1.nupkg') -Value 'package'
        #A fake key, as nothing gets as far as opening it
        $environment = @{ PACKAGE_NAME = 'SignModule.1.7.1.nupkg'; SIGNING_CERTIFICATE = [Convert]::ToBase64String([byte[]](1..20)); SIGNING_CERTIFICATE_PASSWORD = [guid]::NewGuid().Guid }
        foreach($key in $Change.Keys){ $environment[$key] = $Change[$key] }
        { & $runStep (& $getStep $jobs.sign 'Sign the package') $environment } | Should -Throw $Expected
        Get-ChildItem -Path $agentTemp -Filter '*.pfx' | Should -BeNullOrEmpty
    }

    It 'releases only what the sign job handed over, the public certificates included' {
        $ownWorkspace = Join-Path $workspace 'signed'
        $artifact = Join-Path $ownWorkspace 'release-package'
        $null = New-Item -ItemType Directory -Path $artifact -Force
        $files = 'SignModule.1.7.1.nupkg', 'release.json', 'bom.json', 'signing-certificates.p7b'
        foreach($name in $files){ Set-Content -LiteralPath (Join-Path $artifact $name) -Value $name }
        $hashOf = { param([string]$Name) (Get-FileHash -LiteralPath (Join-Path $artifact $Name) -Algorithm SHA256).Hash.ToLower() }
        @{ Tag = 'v1.7.1+signed'; Sbom = @{ SHA256 = & $hashOf 'bom.json' } } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $artifact 'release.json')
        $environment = @{ PIPELINE_WORKSPACE = $ownWorkspace; VERSION = '1.7.1'; PACKAGE_NAME = $files[0]; PACKAGE_SHA256 = & $hashOf $files[0]; IDENTITY_SHA256 = & $hashOf 'release.json'; CERTIFICATES_SHA256 = & $hashOf 'signing-certificates.p7b' }
        $step = & $getStep $jobs.release 'Check the package'
        (& $runStep $step $environment).Log | Should -Match 'are what was signed and tested'
        Join-Path $agentTemp 'release-identity/signing-certificates.p7b' | Should -Exist
        foreach($name in $files)
        {
            $path = Join-Path $artifact $name
            $before = [IO.File]::ReadAllBytes($path)
            Set-Content -LiteralPath $path -Value '{ "changed": true }'
            { & $runStep $step $environment } | Should -Throw "*$name has SHA-256*Nothing was released*"
            [IO.File]::WriteAllBytes($path, $before)
        }
    }
}

Describe 'Azure DevOps version tags' {
    BeforeAll{
        #Stands in for the REST API, with the tags in $state
        Mock -CommandName Invoke-RestMethod -MockWith {
            if($Method -eq 'Post'){ $state.Created = $Body | ConvertFrom-Json; return [PSCustomObject]@{ value = @([PSCustomObject]@{ success = $true }) } }
            [PSCustomObject]@{ value = @($state.Tags.Keys | ForEach-Object { [PSCustomObject]@{ name = "refs/tags/$_"; objectId = $state.Tags[$_] } }) }
        }
        $signTag = & $getStep $jobs.release 'Apply Version Tag'
        $buildTag = & $getStep $buildJobs.release 'Apply Version Tag'
        $signEnvironment = @{ VERSION = '1.7.1'; SOURCE_TAG = 'v1.7.0'; COMMIT = $commit }
    }
    BeforeEach{ $state = @{ Tags = [ordered]@{ 'v1.6.0' = $forged; 'v1.7.0' = $commit; 'v2' = $forged }; Created = $null } }

    It 'tags a signed copy, on the commit that was built' {
        $null = & $runStep $signTag $signEnvironment
        $state.Created.name | Should -BeExactly 'refs/tags/v1.7.1+signed'
        $state.Created.newObjectId | Should -Be $commit
    }

    It 'won''t tag a signed copy when <Newer> was released while it ran' -ForEach @(@{ Newer = 'v1.7.1-prev001' }, @{ Newer = 'v1.7.1' }) {
        $state.Tags[$Newer] = $forged
        { & $runStep $signTag $signEnvironment } | Should -Throw "*$Newer was released while this ran*"
        $state.Created | Should -BeNullOrEmpty
    }

    It 'leaves a signed copy''s tag from an earlier attempt as it is, unless it''s on another commit' {
        $state.Tags['v1.7.1+signed'] = $commit
        (& $runStep $signTag $signEnvironment).Log | Should -Match 'from an earlier attempt'
        $state.Tags['v1.7.1+signed'] = $forged
        { & $runStep $signTag $signEnvironment } | Should -Throw '*already exists, on another commit*'
        $state.Created | Should -BeNullOrEmpty
    }

    It 'won''t tag a release when <Taken> took its version while it built' -ForEach @(@{ Taken = 'v1.7.1+signed' }, @{ Taken = 'v1.8.0-prev001' }) {
        $state.Tags[$Taken] = $commit
        { & $runStep $buildTag @{ NEXT_VERSION = '1.7.1-prev001'; COMMIT = $commit } } | Should -Throw "*$Taken was released while this ran*"
        $state.Created | Should -BeNullOrEmpty
    }

    It 'tags the version after a signed copy, and leaves a rerun''s own tag as it is' {
        $state.Tags['v1.7.1+signed'] = $commit
        $null = & $runStep $buildTag @{ NEXT_VERSION = '1.7.2-prev001'; COMMIT = $commit }
        $state.Created.name | Should -BeExactly 'refs/tags/v1.7.2-prev001'
        $state.Created = $null
        (& $runStep $buildTag @{ NEXT_VERSION = '1.7.0'; COMMIT = $commit }).Log | Should -Match 'from an earlier attempt'
        $state.Created | Should -BeNullOrEmpty
    }
}

Describe 'Azure DevOps Build and Release and signing' {
    It 'has no signing in it: only whether to start Simple Signing, and starting it, last' {
        "$buildText$finaliseText" | Should -Not -Match 'SIGNING_CERTIFICATE|windows-latest|Invoke-MFPackageSigning'
        @([regex]::Matches($buildJobs.release, '(?m)^ +displayName: ''(.*)''$'))[-1].Groups[1].Value | Should -Be 'Start Simple Signing'
        $buildJobs.release | Should -Match ([regex]::Escape('SIGN: $[ dependencies.build.outputs[''signing.start''] ]'))
        $buildJobs.release | Should -Match ([regex]::Escape('condition: and(succeeded(), eq(variables[''SIGN''], ''true''))'))
    }

    It 'gives <Expected> for <Version> when the setting is <Setting><Extra>' -ForEach @(
        @{ Setting = $null; Version = '1.7.0'; Expected = 'true' }
        @{ Setting = $null; Version = '1.7.0-prev003'; Expected = 'false' }
        @{ Setting = 'Stable'; Version = '1.7.0-prev003'; Expected = 'false' }
        @{ Setting = 'All'; Version = '1.7.0-prev003'; Expected = 'true' }
        @{ Setting = 'None'; Version = '1.7.0'; Expected = 'false' }
        @{ Setting = 'All'; Version = '1.7.0'; Expected = 'false'; Extra = ', in a dry run'; DryRun = 'True' }
        @{ Setting = 'All'; Version = '1.7.0'; Expected = 'false'; Extra = ', without the pipeline'; NoPipeline = $true }
    ) {
        $config = [PSCustomObject]@{ moduleName = 'SignModule' }
        if($Setting){ $config | Add-Member -NotePropertyName autoSignReleases -NotePropertyValue $Setting }
        $config | Export-Clixml -Path (Join-Path $repo 'moduleForgeConfig.xml')
        $pipeline = Join-Path $repo '.azuredevops/pipelines/simpleSigning.yml'
        $null = New-Item -ItemType Directory -Path (Split-Path $pipeline -Parent) -Force
        if($NoPipeline){ Remove-Item -LiteralPath $pipeline -ErrorAction SilentlyContinue }else{ Set-Content -LiteralPath $pipeline -Value 'trigger: none' }
        (& $runStep (& $getStep $buildJobs.build 'Decide on signing') @{ NEXT_VERSION = $Version; DRY_RUN = "$DryRun" }).Outputs.start | Should -BeExactly $Expected
    }

    It 'never takes a signed copy''s tag for its own on a rerun' {
        @([regex]::Matches($buildText, 'git tag --points-at HEAD \| Where-Object \{ \$_ -cmatch \$semverTag -and \$_ -notlike ''\*\+\*'' \}')) | Should -HaveCount 2
        @([regex]::Matches($buildText, 'git tag --points-at HEAD')) | Should -HaveCount 2
    }

    Context 'Start Simple Signing' {
        BeforeAll{
            Mock -CommandName Invoke-RestMethod -MockWith {
                if($Method -eq 'Post'){ if($started.Refuse){ throw 'TF215106: access denied' }; $started.Uri = "$Uri"; $started.Body = $Body | ConvertFrom-Json; return [PSCustomObject]@{ _links = @{ web = @{ href = 'https://example.invalid/run' } } } }
                [PSCustomObject]@{ value = @($started.Files | ForEach-Object { [PSCustomObject]@{ id = 9; name = 'Simple Signing'; process = [PSCustomObject]@{ yamlFilename = $_ } } }) }
            }
            $startStep = & $getStep $buildJobs.release 'Start Simple Signing'
            $startEnvironment = @{ NEXT_VERSION = '1.7.0'; SOURCE_BRANCH = 'refs/heads/main'; BUILD_ID = '42'; FEED_NAME = 'psPackages' }
        }

        It 'starts it from the same branch, with this run and the feed, by parameters it has' {
            $started = @{ Files = '/.azuredevops/pipelines/simpleSigning.yml' }
            (& $runStep $startStep $startEnvironment).Log | Should -Match 'Started Simple Signing'
            $started.Uri | Should -BeLike 'https://dev.azure.com/contoso/p1/_apis/pipelines/9/runs`?*'
            $started.Body.resources.repositories.self.refName | Should -Be 'refs/heads/main'
            $started.Body.templateParameters.run_id | Should -Be '42'
            $started.Body.templateParameters.feed_name | Should -Be 'psPackages'
            foreach($name in $started.Body.templateParameters.PSObject.Properties.Name){ $signText | Should -Match "(?m)^  - name: $name$" }
        }

        It 'only warns when <Name>, as a failed run couldn''t be signed later' -ForEach @(
            @{ Name = 'there''s no pipeline for it'; Started = @{ Files = @('other.yml') }; Expected = 'no pipeline in this project runs' }
            @{ Name = 'the build service can''t queue it'; Started = @{ Files = @('.azuredevops/pipelines/simpleSigning.yml'); Refuse = $true }; Expected = 'access denied.*Queue builds and Edit queue build configuration' }
        ) {
            (& $runStep $startStep $startEnvironment).Log | Should -Match "##vso\[task\.logissue type=warning\]v1\.7\.0 is released, but Simple Signing didn't start.*$Expected"
        }
    }

    Context 'Check the package' {
        BeforeAll{
            $checkPackage = & $getStep $buildJobs.release 'Check the package'
            $artifact = Join-Path $workspace 'release-package'
            $null = New-Item -ItemType Directory -Path $artifact -Force
            Set-Content -Path (Join-Path $artifact 'SignModule.1.7.0.nupkg') -Value 'package'
            Set-Content -Path (Join-Path $artifact 'bom.json') -Value '{}'
            $hashOf = { param([string]$Name) (Get-FileHash -LiteralPath (Join-Path $artifact $Name) -Algorithm SHA256).Hash.ToLower() }
            @{ Sbom = @{ Name = 'bom.json'; SHA256 = & $hashOf 'bom.json' } } | ConvertTo-Json | Set-Content -Path (Join-Path $artifact 'release.json')
            $packageEnvironment = @{ PACKAGE_NAME = 'SignModule.1.7.0.nupkg'; PACKAGE_SHA256 = & $hashOf 'SignModule.1.7.0.nupkg'; IDENTITY_SHA256 = & $hashOf 'release.json' }
        }

        It 'releases the package, release.json and SBOM that were handed over' {
            (& $runStep $checkPackage $packageEnvironment).Log | Should -Match 'match what was handed over and tested'
        }

        It 'stops when <File> isn''t the one handed over' -ForEach @(@{ File = 'release.json' }, @{ File = 'bom.json' }) {
            $path = Join-Path $artifact $File
            $before = [IO.File]::ReadAllBytes($path)
            try{
                Set-Content -LiteralPath $path -Value '{ "changed": true }'
                { & $runStep $checkPackage $packageEnvironment } | Should -Throw "*$File has SHA-256*Nothing was released*"
            }finally{
                [IO.File]::WriteAllBytes($path, $before)
            }
        }
    }
}
