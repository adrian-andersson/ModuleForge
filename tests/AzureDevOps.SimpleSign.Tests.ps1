# NOTE: This lives in the dedicated /tests folder as what it checks is the Azure DevOps pipeline templates
# (source/resource), which aren't discovered alongside functions. The steps are read out of the pipelines, so these tests
# run exactly what ships. SimpleSign.Workflow.Tests.ps1 does the same for GitHub, and InitializePackageSigning.Tests.ps1 and
# PackageSigning.Tests.ps1 test the scripts both platforms call.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $pipelines = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines'
    $signPath = Join-Path $pipelines 'releaseModule.simpleSign.yml.example'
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

Describe 'SimpleSign''s releaseModule.yml on Azure DevOps' {
    BeforeAll{
        #Whether one of these pipelines' conditions is met, with each name's value in its place. The innermost call becomes its
        #answer, until there's one left, so it's the condition as it ships
        $meets = {
            param([string]$Condition, [hashtable]$Value)
            foreach($name in @($Value.Keys | Sort-Object -Property Length -Descending)){ $Condition = $Condition.Replace($name, "'$($Value[$name])'") }
            while($Condition -match '\b(and|or|not|eq|in)\(([^()]*)\)')
            {
                $call = $Matches
                $given = @($call[2] -split ',' | ForEach-Object { $_.Trim().Trim("'") })
                $answer = switch($call[1])
                {
                    'and' { $given -notcontains 'False' }
                    'or' { $given -contains 'True' }
                    'not' { $given[0] -eq 'False' }
                    'eq' { $given[0] -eq $given[1] }
                    'in' { $given[0] -in $given[1..($given.Count - 1)] }
                }
                $Condition = $Condition.Replace($call[0], "'$answer'")
            }
            #Anything left over is a name this doesn't know
            if($Condition.Trim() -notmatch "^'(True|False)'$"){ throw "Not worked out: $Condition" }
            $Matches[1] -eq 'True'
        }
    }

    It 'has jobs to sign, and to test what was signed, then the release every project has' {
        @($jobs.Keys) | Should -Be 'sign', 'test_signed'
        $jobs.sign | Should -Match '\n    dependsOn:\n    - build\n    - test\n'
        $jobs.test_signed | Should -Match '\n    dependsOn:\n    - build\n    - sign\n'
        foreach($job in 'sign', 'test_signed'){ $jobs[$job] | Should -Match ([regex]::Escape("condition: and(succeeded(), eq(dependencies.build.outputs['signing.sign'], 'true'))")) }
        $signText.TrimEnd() | Should -Match '\n- template: finaliseRelease\.yml\n  parameters:\n    feed_name: [^\n]+\n    dry_run: [^\n]+\n    signs: [^\n]+$'
        #It can't be run by itself
        $signText | Should -Not -Match '(?m)^(trigger|pr|schedules|resources|pool|steps):'
        #finaliseRelease.yml depends on both jobs by name, so it has to be told exactly when they're there
        $included = [regex]::Match($signText, '(?m)^- \$\{\{ if (.*) \}\}:$').Groups[1].Value
        [regex]::Match($signText, '(?m)^    signs: \$\{\{ (.*) \}\}').Groups[1].Value | Should -BeExactly $included
    }

    It '<Result> when signing is <Sign>, sign is <SignJob> and test_signed is <TestJob><Extra>' -ForEach @(
        @{ Result = 'releases'; Sign = 'true'; SignJob = 'Succeeded'; TestJob = 'Succeeded' }
        #As CLMCheck can only warn
        @{ Result = 'releases'; Sign = 'true'; SignJob = 'Succeeded'; TestJob = 'SucceededWithIssues' }
        @{ Result = 'releases'; Sign = 'false'; SignJob = 'Skipped'; TestJob = 'Skipped' }
        @{ Result = 'releases nothing'; Sign = 'true'; SignJob = 'Failed'; TestJob = 'Skipped' }
        @{ Result = 'releases nothing'; Sign = 'true'; SignJob = 'Succeeded'; TestJob = 'Failed' }
        @{ Result = 'releases nothing'; Sign = 'true'; SignJob = 'Skipped'; TestJob = 'Skipped' }
        @{ Result = 'releases nothing'; Sign = ''; SignJob = 'Skipped'; TestJob = 'Skipped' }
        @{ Result = 'releases nothing'; Sign = 'false'; SignJob = 'Skipped'; TestJob = 'Skipped'; Extra = ', and the tests failed'; Test = 'Failed' }
        @{ Result = 'releases nothing'; Sign = 'true'; SignJob = 'Succeeded'; TestJob = 'Succeeded'; Extra = ', once it''s cancelled'; Cancelled = $true }
    ) {
        $condition = [regex]::Match($buildJobs.release, '(?ms)^    condition: \|\n(.*?)^  \S').Groups[1].Value
        $condition | Should -Not -BeNullOrEmpty
        & $meets $condition @{
            'canceled()' = [bool]$Cancelled; 'dependencies.build.result' = 'Succeeded'; 'dependencies.test.result' = $(if($Test){ $Test }else{ 'Succeeded' })
            'dependencies.sign.result' = $SignJob; 'dependencies.test_signed.result' = $TestJob; "dependencies.build.outputs['signing.sign']" = $Sign
        } | Should -Be ($Result -eq 'releases')
    }

    It 'releases what the sign job handed over, or the build job''s when this one isn''t signed' {
        foreach($pair in @{ ARTIFACT = "'release-package'"; PACKAGE_SHA256 = "dependencies.build.outputs['handover.package_sha256']"; IDENTITY_SHA256 = "dependencies.build.outputs['handover.identity_sha256']" }.GetEnumerator())
        {
            $buildJobs.release | Should -Match ([regex]::Escape("      $($pair.Key): `$[ coalesce(dependencies.sign.outputs['record.$($pair.Key.ToLower())'], $($pair.Value)) ]"))
        }
    }

    It 'uses Windows for both, as nothing else can sign or check a script' {
        foreach($job in 'sign', 'test_signed'){ $jobs[$job] | Should -Match "vmImage: 'windows-latest'" }
        "$buildText$finaliseText" | Should -Not -Match 'windows-latest'
    }

    It 'gives the key''s password to one step, in a job that installs nothing and runs none of the module' {
        foreach($value in '$(SIGNING_CERTIFICATE_PASSWORD)', '$(signingCertificate.secureFilePath)'){ @([regex]::Matches($signText, [regex]::Escape($value))) | Should -HaveCount 1 }
        $step = $jobs.sign.Substring($jobs.sign.IndexOf('displayName: ''Sign the package'''))
        $step = $step.Substring(0, $step.IndexOf('- pwsh: |'))
        foreach($line in 'SIGNING_CERTIFICATE_PASSWORD: $(SIGNING_CERTIFICATE_PASSWORD)', 'SIGNING_CERTIFICATE_PATH: $(signingCertificate.secureFilePath)'){ $step.Contains("`n        $line`n") | Should -BeTrue -Because "the step needs $line" }
        #The secure file and the variable group are for this job alone
        @([regex]::Matches($signText, '(?m)^ *- task: DownloadSecureFile@1$')) | Should -HaveCount 1
        $jobs.sign | Should -Match "\n    - task: DownloadSecureFile@1\n      name: signingCertificate\n      displayName: [^\n]+\n      inputs:\n        secureFile: 'moduleforge-signing\.pfx'\n"
        @([regex]::Matches($signText, '(?m)^ *- group: moduleforge-signing')) | Should -HaveCount 1
        $jobs.sign | Should -Match '- group: moduleforge-signing'
        $used = 'Get the package ready', 'Sign the package', 'Record the signed release' | ForEach-Object { (& $getStep $jobs.sign $_).Ast.FindAll({ $args[0] -is [Management.Automation.Language.CommandAst] }, $true) } | ForEach-Object { $_.GetCommandName() }
        $used | Should -Contain './scripts/signing/Invoke-MFPackageSigning.ps1'
        $used | Where-Object { $_ -match '^(Install-|Save-PSResource|Import-Module|Build-MFProject|Invoke-Pester)' } | Should -BeNullOrEmpty
    }

    #A variable group takes 4,096 characters at most. A 3072-bit certificate is 4,416 as base64 by itself, and more with the
    #authority above it
    It 'never asks for the certificate as a variable, as most are too long for one' {
        $signText | Should -Not -Match '\$\(SIGNING_CERTIFICATE\)|FromBase64String|ToBase64String'
    }

    It 'downloads no ModuleForge to test what was signed, as nothing in the job uses it' {
        $jobs.test_signed | Should -Match '-Bootstrap -Exclude ModuleForge'
    }

    It 'keeps every token off disk' {
        $checkouts = [regex]::Matches($signText, '- checkout: self').Count
        $checkouts | Should -Be 2
        [regex]::Matches($signText, 'persistCredentials: false').Count | Should -Be $checkouts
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

    It 'reads only the outputs that the jobs before it set' {
        #record.x or handover.x, by the step's name
        $set = foreach($source in @{ Job = 'build'; Text = $buildJobs.build }, @{ Job = 'sign'; Text = $jobs.sign })
        {
            foreach($step in [regex]::Matches($source.Text, '(?ms)^ *- pwsh: \|.*?(?=^ *- (?:pwsh|publish|task|download|checkout|\$)|\z)').Value)
            {
                $name = [regex]::Match($step, '(?m)^ +name: (\w+)$').Groups[1].Value
                if(!$name){ continue }
                foreach($match in [regex]::Matches($step, '(?m)^ +(\w+) = .*$|variable=(\w+);isOutput=true')){ "$($source.Job)/$name.$($match.Groups[1].Value)$($match.Groups[2].Value)" }
            }
        }
        $read = [regex]::Matches("$signText$finaliseText", "dependencies\.(\w+)\.outputs\['([\w.]+)'\]").ForEach{ "$($_.Groups[1].Value)/$($_.Groups[2].Value)" } | Sort-Object -Unique
        $read.Count | Should -BeGreaterThan 10
        foreach($name in $read){ $set | Should -Contain $name }
    }

    It 'stops before signing when <Name>' -ForEach @(
        @{ Name = 'there is no password'; Change = @{ SIGNING_CERTIFICATE_PASSWORD = '' }; Expected = '*SIGNING_CERTIFICATE_PASSWORD secret variable is missing or empty, so nothing was signed*' }
        #What Azure DevOps leaves when there's no such variable
        @{ Name = 'the password''s variable isn''t there'; Change = @{ SIGNING_CERTIFICATE_PASSWORD = '$(SIGNING_CERTIFICATE_PASSWORD)' }; Expected = '*secret variable is missing or empty*' }
        @{ Name = 'there is no certificate'; Change = @{ SIGNING_CERTIFICATE_PATH = '' }; Expected = '*moduleforge-signing.pfx wasn''t downloaded, so nothing was signed*' }
        @{ Name = 'the certificate wasn''t downloaded'; Change = @{ SIGNING_CERTIFICATE_PATH = '$(signingCertificate.secureFilePath)' }; Expected = '*moduleforge-signing.pfx wasn''t downloaded*' }
    ) {
        #Not a real certificate, as nothing gets as far as opening it
        $certificatePath = Join-Path $agentTemp 'moduleforge-signing.pfx'
        Set-Content -LiteralPath $certificatePath -Value 'not a real certificate'
        $environment = @{ PACKAGE_NAME = 'SignModule.1.7.1.nupkg'; SIGNING_CERTIFICATE_PATH = $certificatePath; SIGNING_CERTIFICATE_PASSWORD = [guid]::NewGuid().Guid }
        foreach($key in $Change.Keys){ $environment[$key] = $Change[$key] }
        { & $runStep (& $getStep $jobs.sign 'Sign the package') $environment } | Should -Throw $Expected
        #Where it knows where the certificate is, it's deleted however the step ends
        Test-Path -LiteralPath $certificatePath | Should -Be ($environment.SIGNING_CERTIFICATE_PATH -ne $certificatePath)
        Remove-Item -LiteralPath $certificatePath -Force -ErrorAction SilentlyContinue
    }

    It 'signs with the certificate that was downloaded, and deletes it' {
        $certificatePath = Join-Path $agentTemp 'moduleforge-signing.pfx'
        Set-Content -LiteralPath $certificatePath -Value 'not a real certificate'
        $environment = @{ PACKAGE_NAME = 'SignModule.1.7.1.nupkg'; MODULE_NAME = 'SignModule'; READY_SHA256 = '00' * 32; AGENT_ISSELFHOSTED = '1'; SIGNING_CERTIFICATE_PATH = $certificatePath; SIGNING_CERTIFICATE_PASSWORD = [guid]::NewGuid().Guid }
        #Stands in for Invoke-MFPackageSigning.ps1, and says what it was given
        $scripts = Join-Path $repo 'scripts/signing'
        $null = New-Item -ItemType Directory -Path $scripts -Force
        $standIn = 'param($PackagePath, $ModuleName, $ExpectedSHA256, $PublicCertificatePath, $TrustOnHostedRunner, $CertificatePath, [securestring]$CertificatePassword)
            [PSCustomObject]@{ Files = @(); There = Test-Path -LiteralPath $CertificatePath; CertificatePath = $CertificatePath; Password = [Net.NetworkCredential]::new("", $CertificatePassword).Password }'
        Set-Content -LiteralPath (Join-Path $scripts 'Invoke-MFPackageSigning.ps1') -Value $standIn
        try{ $null = & $runStep (& $getStep $jobs.sign 'Sign the package') $environment }finally{ Remove-Item -LiteralPath (Join-Path $repo 'scripts') -Recurse -Force }
        $given = Get-Content -LiteralPath (Join-Path $agentTemp 'signed.json') -Raw | ConvertFrom-Json
        $given.There | Should -BeTrue
        $given.CertificatePath | Should -Be $certificatePath
        $given.Password | Should -BeExactly $environment.SIGNING_CERTIFICATE_PASSWORD
        Test-Path -LiteralPath $certificatePath | Should -BeFalse
    }

    It 'stops before signing when it isn''t the package, or the commit, that was built' {
        $built = Join-Path $workspace 'release-package'
        $null = New-Item -ItemType Directory -Path $built -Force
        Set-Content -LiteralPath (Join-Path $built 'SignModule.1.7.1.nupkg') -Value 'package'
        $step = & $getStep $jobs.sign 'Get the package ready'
        $environment = @{ PACKAGE_NAME = 'SignModule.1.7.1.nupkg'; PACKAGE_SHA256 = '00' * 32; COMMIT = $commit; MODULE_NAME = 'SignModule' }
        { & $runStep $step $environment } | Should -Throw '*has SHA-256*Nothing was signed*'
        $environment.PACKAGE_SHA256 = (Get-FileHash -LiteralPath (Join-Path $built 'SignModule.1.7.1.nupkg') -Algorithm SHA256).Hash.ToLower()
        { & $runStep $step $environment } | Should -Throw "*but the build job built $commit. Nothing was signed*"
    }
}

Describe 'Azure DevOps version tags' {
    BeforeAll{
        #Stands in for the REST API, with the tags in $state
        Mock -CommandName Invoke-RestMethod -MockWith {
            if($Method -eq 'Post'){ $state.Created = $Body | ConvertFrom-Json; return [PSCustomObject]@{ value = @([PSCustomObject]@{ success = $true }) } }
            [PSCustomObject]@{ value = @($state.Tags.Keys | ForEach-Object { [PSCustomObject]@{ name = "refs/tags/$_"; objectId = $state.Tags[$_] } }) }
        }
        $buildTag = & $getStep $buildJobs.release 'Apply Version Tag'
    }
    BeforeEach{ $state = @{ Tags = [ordered]@{ 'v1.6.0' = $forged; 'v1.7.0' = $commit; 'v2' = $forged }; Created = $null } }

    #1.7's early prereleases tagged a signed copy with +signed, so a project that ran one has such tags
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
    BeforeAll{
        #A project's settings, with only the ones given
        $setConfig = {
            param([hashtable]$Setting = @{})
            $config = [PSCustomObject]@{ moduleName = 'SignModule' }
            foreach($name in $Setting.Keys){ $config | Add-Member -NotePropertyName $name -NotePropertyValue $Setting[$name] }
            $config | Export-Clixml -Path (Join-Path $repo 'moduleForgeConfig.xml')
        }
        $signStep = & $getStep $buildJobs.build 'Decide on signing'
        $signEnvironment = @{ NEXT_VERSION = '1.7.0'; DRY_RUN = 'False'; SOURCE_BRANCH = 'refs/heads/main'; REPO_ID = 'r1' }
        $with = { param([hashtable]$Change = @{}) $copy = $signEnvironment.Clone(); foreach($key in $Change.Keys){ $copy[$key] = $Change[$key] }; $copy }
        #A whole line, as a reason has spaces in it
        $reasonOf = { param($Result) [regex]::Match($Result.Log, 'variable=reason;isOutput=true\](.*)').Groups[1].Value.Trim() }
        #Stands in for the REST API, which says which branch is the default
        $default = @{ Branch = 'refs/heads/main' }
        Mock -CommandName Invoke-RestMethod -MockWith { [PSCustomObject]@{ defaultBranch = $default.Branch } }
    }
    BeforeEach{ $default.Branch = 'refs/heads/main' }

    It 'has no signing in it, only whether to' {
        "$buildText$finaliseText" | Should -Not -Match 'SIGNING_CERTIFICATE|moduleforge-signing|Invoke-MFPackageSigning|simpleSigning'
    }

    It 'gives <Expected> for <Version> when ReleaseBehaviour is "<Behaviour>" and SignPrereleases is <Prereleases>' -ForEach @(
        @{ Behaviour = $null; Version = '1.7.0'; Expected = 'false' }
        @{ Behaviour = 'NoSign'; Version = '1.7.0'; Expected = 'false' }
        @{ Behaviour = 'NoSign'; Prereleases = $true; Version = '1.7.0-prev003'; Expected = 'false' }
        @{ Behaviour = 'SimpleSign'; Version = '1.7.0'; Expected = 'true' }
        @{ Behaviour = 'SimpleSign'; Version = '1.7.0-prev003'; Expected = 'false' }
        @{ Behaviour = 'SimpleSign'; Prereleases = $true; Version = '1.7.0-prev003'; Expected = 'true' }
    ) {
        $setting = @{}
        if($Behaviour){ $setting.releaseBehaviour = $Behaviour }
        if($null -ne $Prereleases){ $setting.signPrereleases = $Prereleases }
        & $setConfig $setting
        $result = & $runStep $signStep (& $with @{ NEXT_VERSION = $Version })
        $result.Outputs.sign | Should -BeExactly $Expected
        & $reasonOf $result | Should -Match $(if($Behaviour -eq 'SimpleSign' -and $Expected -eq 'false'){ '^without signing, as it''s a prerelease and signPrereleases is off$' }else{ '^without signing$' })
    }

    It 'signs only from <Allowed>: <From> <Outcome>' -ForEach @(
        @{ Allowed = 'the default branch'; From = 'main'; Change = @{}; Outcome = 'signs' }
        @{ Allowed = 'the default branch'; From = 'another'; Change = @{ SOURCE_BRANCH = 'refs/heads/feat/x' }; Outcome = 'stops' }
        @{ Allowed = 'the default branch'; From = 'one that differs only in case'; Change = @{ SOURCE_BRANCH = 'refs/heads/Main' }; Outcome = 'stops' }
        @{ Allowed = 'the default branch'; From = 'a tag with its name'; Change = @{ SOURCE_BRANCH = 'refs/tags/main' }; Outcome = 'stops' }
        @{ Allowed = 'limitReleasesToBranches'; Limit = 'release/*'; From = 'one it lists'; Change = @{ SOURCE_BRANCH = 'refs/heads/release/1' }; Outcome = 'signs' }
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
        $dry = & $runStep $signStep (& $with ($Change + @{ DRY_RUN = 'True' }))
        $dry.Outputs.sign | Should -BeExactly 'false'
        & $reasonOf $dry | Should -Match '^without signing, as only '
    }

    It 'signs in a dry run only from the branches the sign job is included for' {
        & $setConfig @{ releaseBehaviour = 'SimpleSign' }
        (& $runStep $signStep (& $with @{ DRY_RUN = 'True' })).Outputs.sign | Should -BeExactly 'true'
        #The run's file is put together before its jobs start, so it can't ask what the default branch is
        $default.Branch = 'refs/heads/trunk'
        $result = & $runStep $signStep (& $with @{ DRY_RUN = 'True'; SOURCE_BRANCH = 'refs/heads/trunk' })
        $result.Outputs.sign | Should -BeExactly 'false'
        & $reasonOf $result | Should -Match 'a dry run only signs on main or master, and this is trunk'
        (& $runStep $signStep (& $with @{ SOURCE_BRANCH = 'refs/heads/trunk' })).Outputs.sign | Should -BeExactly 'true'
        $signText | Should -Match ([regex]::Escape("in(variables['Build.SourceBranch'], 'refs/heads/main', 'refs/heads/master')"))
    }

    It 'stops when Azure DevOps doesn''t say which branch is the default' {
        & $setConfig @{ releaseBehaviour = 'SimpleSign' }
        $default.Branch = $null
        { & $runStep $signStep $signEnvironment } | Should -Throw '*didn''t say which branch is this repository''s default*limitReleasesToBranches*Nothing was released*'
    }

    It '<Outcome> before anything is built when the setting is "<Setting>" and releaseModule.yml is <File>' -ForEach @(
        @{ Setting = $null; File = 'NoSign'; Outcome = 'passes' }
        @{ Setting = 'SimpleSign'; File = 'SimpleSign'; Outcome = 'passes' }
        @{ Setting = 'SimpleSign'; File = 'NoSign'; Outcome = 'stops' }
        @{ Setting = 'NoSign'; File = 'SimpleSign'; Outcome = 'stops' }
    ) {
        & $setConfig $(if($Setting){ @{ releaseBehaviour = $Setting } }else{ @{} })
        $target = Join-Path $repo '.azuredevops/pipelines/releaseModule.yml'
        $null = New-Item -ItemType Directory -Path (Split-Path $target -Parent) -Force
        Copy-Item -LiteralPath $(if($File -eq 'SimpleSign'){ $signPath }else{ Join-Path $pipelines 'releaseModule.yml' }) -Destination $target
        $step = & $getStep $buildJobs.build 'Check how it releases'
        if($Outcome -eq 'passes'){ (& $runStep $step).Log | Should -Match "This project releases with $(if($Setting){ $Setting }else{ 'NoSign' })" }
        else{ { & $runStep $step } | Should -Throw "*releaseModule.yml is the one for $File. Run Update-MFProject -ReleaseBehaviour $Setting*Nothing was built*" }
    }

    It 'never takes a signed copy''s tag for its own on a rerun' {
        @([regex]::Matches($buildText, 'git tag --points-at HEAD \| Where-Object \{ \$_ -cmatch \$semverTag -and \$_ -notlike ''\*\+\*'' \}')) | Should -HaveCount 2
        @([regex]::Matches($buildText, 'git tag --points-at HEAD')) | Should -HaveCount 2
    }

    Context 'Check the package, for <Artifact>' -ForEach @(
        @{ Artifact = 'release-package'; Signed = $false; Files = 'release.json', 'bom.json' }
        @{ Artifact = 'signed-package'; Signed = $true; Files = 'release.json', 'bom.json', 'signing-certificates.p7b' }
    ) {
        BeforeAll{
            $checkPackage = & $getStep $buildJobs.release 'Check the package'
            $folder = Join-Path $workspace $Artifact
            Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
            $null = New-Item -ItemType Directory -Path $folder -Force
            Set-Content -Path (Join-Path $folder 'SignModule.1.7.0.nupkg') -Value 'package'
            $hashOf = { param([string]$Name) (Get-FileHash -LiteralPath (Join-Path $folder $Name) -Algorithm SHA256).Hash.ToLower() }
            Set-Content -Path (Join-Path $folder 'bom.json') -Value '{}'
            $identity = @{ Tag = 'v1.7.0'; Commit = $commit; Signed = $Signed; Package = @{ Name = 'SignModule.1.7.0.nupkg'; SHA256 = & $hashOf 'SignModule.1.7.0.nupkg' }; Sbom = @{ Name = 'bom.json'; SHA256 = & $hashOf 'bom.json' } }
            if($Signed)
            {
                Set-Content -Path (Join-Path $folder 'signing-certificates.p7b') -Value 'certificates'
                $identity.Signature = @{ Certificates = @{ Name = 'signing-certificates.p7b'; SHA256 = & $hashOf 'signing-certificates.p7b' } }
            }
            $identity | ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $folder 'release.json')
            $packageEnvironment = @{ ARTIFACT = $Artifact; NEXT_VERSION = '1.7.0'; COMMIT = $commit; PACKAGE_NAME = 'SignModule.1.7.0.nupkg'; PACKAGE_SHA256 = & $hashOf 'SignModule.1.7.0.nupkg'; IDENTITY_SHA256 = & $hashOf 'release.json'; SIGN = "$Signed".ToLower() }
        }

        It 'releases what was handed over, and hands on the files that go with it' {
            (& $runStep $checkPackage $packageEnvironment).Log | Should -Match 'match what was handed over and tested'
            $kept = Join-Path $agentTemp 'release-identity'
            Remove-Item -LiteralPath $kept -Recurse -Force -ErrorAction SilentlyContinue
            $null = & $runStep (& $getStep $buildJobs.release 'Check the release identity') $packageEnvironment
            (Get-ChildItem -LiteralPath $kept).Name | Sort-Object | Should -Be ($Files | Sort-Object)
        }

        It 'stops when any file isn''t the one handed over' {
            foreach($name in @('SignModule.1.7.0.nupkg') + $Files)
            {
                $path = Join-Path $folder $name
                $before = [IO.File]::ReadAllBytes($path)
                try{
                    Set-Content -LiteralPath $path -Value '{ "changed": true }'
                    { & $runStep $checkPackage $packageEnvironment } | Should -Throw "*$name has SHA-256*Nothing was released*"
                }finally{
                    [IO.File]::WriteAllBytes($path, $before)
                }
            }
        }

        It 'stops when it isn''t signed as it should be' {
            $other = $packageEnvironment.Clone()
            $other.SIGN = "$(!$Signed)".ToLower()
            { & $runStep $checkPackage $other } | Should -Throw '*This release should*be signed, but release.json says*Nothing was released*'
        }
    }
}
