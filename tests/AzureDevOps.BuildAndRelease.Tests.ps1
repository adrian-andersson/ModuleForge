# NOTE: This lives in the dedicated /tests folder as what it checks is the Azure DevOps Build and Release template, and
# finaliseRelease.yml, which holds its release job (source/resource), which is not discovered alongside functions. The steps are read out of the pipeline, so these
# tests check exactly what ships. BuildAndRelease.Jobs.Tests.ps1 does the same for GitHub.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $pipelines = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines'
    $text = (Get-Content -Path (Join-Path $pipelines 'buildAndRelease.yml') -Raw) -replace '\r\n', "`n"
    $finaliseText = (Get-Content -Path (Join-Path $pipelines 'finaliseRelease.yml') -Raw) -replace '\r\n', "`n"
    #Each job's text, from its own line to the next job's. Build and Release includes the release job as a template, and
    #ReleaseSplit.Tests.ps1 checks how
    $buildAt = $text.IndexOf("`n- job: build`n")
    $testAt = $text.IndexOf("`n- job: test`n")
    $releaseAt = $text.IndexOf("`n- template: releaseModule.yml")
    $jobs = @{
        build = $text.Substring($buildAt, $testAt - $buildAt)
        test = $text.Substring($testAt, $releaseAt - $testAt)
        release = $finaliseText.Substring($finaliseText.IndexOf("`n- job: release`n"))
    }

    #Where a step starts in its job, by its display name, and its script, from the pwsh: | above that name
    $stepAt = {
        param([string]$Job, [string]$DisplayName)
        $index = $jobs[$Job].IndexOf("displayName: '$DisplayName'")
        if($index -lt 0){ throw "No step named $DisplayName in the $Job job" }
        $index
    }
    $getStep = {
        param([string]$Job, [string]$DisplayName)
        $lines = $jobs[$Job] -split '\n'
        $display = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq "displayName: '$DisplayName'" })
        if($display -lt 0){ throw "No step named $DisplayName in the $Job job" }
        $first = $display
        while($first -ge 0 -and $lines[$first].Trim() -ne '- pwsh: |'){ $first-- }
        $indent = $lines[$first + 1].Length - $lines[$first + 1].TrimStart().Length
        $code = for($i = $first + 1; $i -lt $display; $i++)
        {
            $line = $lines[$i]
            if($line.Trim() -and ($line.Length - $line.TrimStart().Length) -lt $indent){ break }
            if($line.Length -ge $indent){ $line.Substring($indent) }else{ $line.Trim() }
        }
        $code -join "`n"
    }
}

Describe 'Azure DevOps Build and Release: three jobs' {
    It 'has build, test and release, in that order' {
        $buildAt | Should -BeGreaterThan 0
        $testAt | Should -BeGreaterThan $buildAt
        $releaseAt | Should -BeGreaterThan $testAt
        $text | Should -Not -Match 'build_test'
    }

    It 'skips only the release job in a dry run, so a dry run still tests the package' {
        $jobs.release | Should -Match ([regex]::Escape("  `${{ if eq(parameters.dry_run, true) }}:`n    condition: false`n"))
        $jobs.test.Substring(0, 200) | Should -Not -Match 'condition:|dry_run'
    }

    It 'runs test after build, and release after both have passed' {
        $jobs.test | Should -Match '\n  dependsOn: build\n'
        $jobs.release | Should -Match '\n  dependsOn:\n  - build\n  - test\n'
        #When it signs, SimpleSign's jobs are in it too, which AzureDevOps.SimpleSign.Tests.ps1 checks
        $jobs.release | Should -Match ([regex]::Escape("  `${{ if and(eq(parameters.dry_run, false), eq(parameters.signs, false)) }}:`n    condition: succeeded()`n"))
    }

    It 'gives the <Job> job the version, commit, package name and hash the build job handed over' -ForEach @(
        @{ Job = 'test' }
        @{ Job = 'release' }
    ) {
        foreach($pair in @{ NEXT_VERSION = 'next_version'; COMMIT = 'commit'; PACKAGE_NAME = 'package_name'; PACKAGE_SHA256 = 'package_sha256' }.GetEnumerator())
        {
            $jobs[$Job] | Should -Match ([regex]::Escape("$($pair.Key): `$[ dependencies.build.outputs['handover.$($pair.Value)'] ]"))
        }
    }

    It 'takes the package''s hash in the build job, where no build test runs' {
        $jobs.build | Should -Not -Match 'Invoke-MFBuildTest'
        $handover = & $getStep build 'Hand over the package'
        $handover | Should -Match ([regex]::Escape('Write-Output "##vso[task.setvariable variable=package_sha256;isOutput=true]$sha"'))
        (& $stepAt build 'Hand over the package') | Should -BeGreaterThan (& $stepAt build 'Record what it was built with')
        $jobs.build.IndexOf('artifact: release-package') | Should -BeGreaterThan (& $stepAt build 'Hand over the package')
    }

    It 'checks out the repository in the test job without keeping the token, and nothing in the release job' {
        $jobs.test | Should -Match '\n  - checkout: self\n    displayName: ''Checkout repository''\n    persistCredentials: false'
        $jobs.release | Should -Match '\n  - checkout: none'
    }

    It 'installs nothing and runs none of the repository''s scripts in the release job' {
        $jobs.release | Should -Not -Match 'Install-MFBuildDependencies|\./scripts/|import-module|Install-PSResource'
    }
}

Describe 'Azure DevOps pipelines: started by hand' {
    #The run form marks a text parameter with an empty default as required, and won't start the run until it's filled in
    It 'gives no parameter an empty default in <Name>, so the run form never asks for one' -ForEach @(
        Get-ChildItem -Path (Join-Path $PSScriptRoot '../source/resource/azureDevOps/pipelines') -File | ForEach-Object { @{ Name = $_.Name; Path = $_.FullName } }
    ) {
        #Quoted and empty. A default: with nothing after it starts a list or an object, such as pesterAgents
        Get-Content -LiteralPath $Path -Raw | Should -Not -Match '(?m)^\s+default:\s*(''''|"")\s*(#.*)?\r?$'
    }

    It 'shows the Release Handover step only when handover names who asked, not for a run started by hand' {
        $text | Should -Match "\n  - name: handover\n    displayName: '[^\n]*Leave as none when running by hand'\n    type: string\n    default: 'none'\n"
        $jobs.build | Should -Match ([regex]::Escape("- `${{ if and(ne(parameters.handover, 'none'), ne(parameters.handover, '')) }}:`n    - pwsh: |"))
    }
}

Describe 'Azure DevOps Build and Release: the build job''s tools, dependencies and record' {
    It 'installs the build tools with the bootstrap, then saves the dependencies, then builds' {
        $bootstrap = $jobs.build.IndexOf('Install-MFBuildDependencies.ps1 -Bootstrap')
        $save = $jobs.build.IndexOf('Install-MFBuildDependencies.ps1 -SavePath')
        $bootstrap | Should -BeGreaterThan (& $stepAt build 'Check Promote to Stable')
        $save | Should -BeGreaterThan $bootstrap
        (& $stepAt build 'Get next version and build') | Should -BeGreaterThan $save
    }

    It 'installs a ModuleForge that dependency_source chose before the bootstrap, as the bootstrap can unregister PSGallery' {
        $code = & $getStep build 'Install the build tools'
        $code.IndexOf('-Source $source -Name ModuleForge') | Should -BeGreaterThan 0
        $code.IndexOf('-Bootstrap') | Should -BeGreaterThan $code.IndexOf('-Source $source -Name ModuleForge')
        $code | Should -Match ([regex]::Escape('$leaveOut = if($fromGallery){ @{ Exclude = ''ModuleForge'' } }else{ @{} }'))
        $code | Should -Match '-Bootstrap @leaveOut'
        $code | Should -Match ([regex]::Escape('$installed = if($fromGallery){ $fromGallery }else{ $tools | Where-Object Name -eq ''ModuleForge'' }'))
        $code | Should -Match ([regex]::Escape('##vso[task.setvariable variable=MODULEFORGE_VERSION]$moduleForgeVersion'))
    }

    It 'downloads no ModuleForge in the test job, which builds nothing' {
        $jobs.test | Should -Match '-Bootstrap -Exclude ModuleForge'
        $jobs.test | Should -Not -Match 'import-module ModuleForge'
    }

    It 'saves into the job''s own folder, and tells later steps where' {
        $code = & $getStep build 'Save dependencies'
        $code | Should -Match ([regex]::Escape('$savePath = Join-Path -Path $env:AGENT_TEMPDIRECTORY -ChildPath ''mfModules'''))
        $code | Should -Match ([regex]::Escape('##vso[task.setvariable variable=MF_DEPENDENCY_PATH]$savePath'))
    }

    It 'puts the saved dependencies first on PSModulePath in the <_> step' -ForEach 'Get next version and build', 'Publish to Local' {
        (& $getStep build $_) | Should -Match ([regex]::Escape('$env:PSModulePath = "$($env:MF_DEPENDENCY_PATH)$([IO.Path]::PathSeparator)$($env:PSModulePath)"'))
    }

    It 'gives the package the repository''s address with its project, from <Given>' -ForEach @(
        @{ Given = 'https://dev.azure.com/contoso/My%20Project/_git/TestModule'; Expected = 'https://dev.azure.com/contoso/My%20Project/_git/TestModule' }
        @{ Given = 'https://contoso@dev.azure.com/contoso/My%20Project/_git/TestModule'; Expected = 'https://dev.azure.com/contoso/My%20Project/_git/TestModule' }
        @{ Given = 'https://contoso.visualstudio.com/Project/_git/TestModule'; Expected = 'https://contoso.visualstudio.com/Project/_git/TestModule' }
    ) {
        #The step's own lines that work the address out, run as they ship
        $code = & $getStep build 'Publish to Local'
        $from = $code.IndexOf('$repositoryUri = $null')
        $to = $code.IndexOf("write-verbose 'Step2")
        $from | Should -BeGreaterThan 0
        $to | Should -BeGreaterThan $from
        $before = $env:BUILD_REPOSITORY_URI
        try{
            $env:BUILD_REPOSITORY_URI = $Given
            $escapedUri = $null
            . ([scriptblock]::Create($code.Substring($from, $to - $from)))
            $escapedUri | Should -BeExactly $Expected
        }finally{
            $env:BUILD_REPOSITORY_URI = $before
        }
        $code | Should -Match ([regex]::Escape('repositoryUri = $escapedUri'))
        #The collection's address and the repository's name leave the project out
        $code | Should -Not -Match 'SYSTEM_COLLECTIONURI'
    }

    It 'stops when Azure DevOps gives no address for the repository' {
        $code = & $getStep build 'Publish to Local'
        $from = $code.IndexOf('$repositoryUri = $null')
        $snippet = $code.Substring($from, $code.IndexOf("write-verbose 'Step2") - $from)
        $before = $env:BUILD_REPOSITORY_URI
        try{
            $env:BUILD_REPOSITORY_URI = ''
            { . ([scriptblock]::Create($snippet)) } | Should -Throw '*Build.Repository.Uri*'
        }finally{
            $env:BUILD_REPOSITORY_URI = $before
        }
    }

    It 'records what it was built with once the package is made, and before it is hashed and handed over' {
        $record = & $stepAt build 'Record what it was built with'
        $record | Should -BeGreaterThan (& $stepAt build 'Publish to Local')
        (& $stepAt build 'Hand over the package') | Should -BeGreaterThan $record
        $code = & $getStep build 'Record what it was built with'
        $code | Should -Match 'Add-MFDependencyRecord @recordSplat'
        $code | Should -Match ([regex]::Escape('SetupFile = Join-Path -Path $env:MF_DEPENDENCY_PATH -ChildPath ''mfBuildSetup.json'''))
        $code | Should -Match ([regex]::Escape('NugetPackagePath = $env:NUGET_PACKAGE_PATH'))
        $code | Should -Match 'BuildPath = '
    }

    It 'installs nothing the bootstrap and the save didn''t, in either job' {
        $text | Should -Not -Match '-ForBuildTest'
        @([regex]::Matches($jobs.build, 'Install-MFBuildDependencies\.ps1')).Count | Should -Be 3
        @([regex]::Matches($jobs.test, 'Install-MFBuildDependencies\.ps1')).Count | Should -Be 2
    }
}

Describe 'Azure DevOps Build and Release: the test job' {
    It 'checks the package, then bootstraps, saves and tests, in that order' {
        $check = & $stepAt test 'Check the package'
        $bootstrap = & $stepAt test 'Install the build tools'
        $save = & $stepAt test 'Save dependencies'
        $buildTest = & $stepAt test 'Build test'
        $jobs.test.IndexOf('artifact: release-package') | Should -BeLessThan $check
        $bootstrap | Should -BeGreaterThan $check
        $save | Should -BeGreaterThan $bootstrap
        $buildTest | Should -BeGreaterThan $save
    }

    It 'stops when the package isn''t the one the build job hashed, or the checkout isn''t the commit it built' {
        $code = & $getStep test 'Check the package'
        $code | Should -Match ([regex]::Escape('if($packageHash -ne $env:PACKAGE_SHA256){ throw'))
        $code | Should -Match ([regex]::Escape('if($nupkgs.Count -ne 1 -or $nupkgs[0].Name -ne $env:PACKAGE_NAME){ throw'))
        $code | Should -Match ([regex]::Escape('if($head -ne $env:COMMIT){ throw'))
    }

    It 'gives the build test the Pester version the bootstrap installed' {
        (& $getStep test 'Install the build tools') | Should -Match ([regex]::Escape('##vso[task.setvariable variable=PESTER_VERSION]$(($tools | Where-Object Name -eq ''Pester'').ModuleVersion)'))
        (& $getStep test 'Build test') | Should -Match ([regex]::Escape('-PesterVersion $env:PESTER_VERSION'))
    }

    It 'checks what it saved against the record in the package''s manifest, and stops when they differ' {
        $code = & $getStep test 'Save dependencies'
        $code | Should -Match ([regex]::Escape('./scripts/release-checks/Test-MFDependencyRecord.ps1 -PackagePath $env:NUGET_PACKAGE_PATH -SetupFile (Join-Path -Path $savePath -ChildPath ''mfBuildSetup.json'')'))
        $code.IndexOf('Test-MFDependencyRecord.ps1') | Should -BeGreaterThan $code.IndexOf('Install-MFBuildDependencies.ps1 -SavePath')
        $code | Should -Match ([regex]::Escape('if(!$check.Recorded){ return }'))
        $code | Should -Match ([regex]::Escape('if(!$same){ throw'))
    }

    It 'tests a local repository holding only the package handed over, with the saved dependencies first on PSModulePath' {
        $code = & $getStep test 'Build test'
        $code | Should -Match ([regex]::Escape('$env:PSModulePath = "$($env:MF_DEPENDENCY_PATH)$([IO.Path]::PathSeparator)$($env:PSModulePath)"'))
        $code | Should -Match ([regex]::Escape('Copy-Item -LiteralPath $env:NUGET_PACKAGE_PATH -Destination $repositoryPath'))
        $code | Should -Match ([regex]::Escape('Register-PSResourceRepository -Name LocalTestRepository -Uri $repositoryPath -Trusted'))
        $code.IndexOf('Invoke-MFBuildTest.ps1 -Repository LocalTestRepository -Version $env:NEXT_VERSION') | Should -BeGreaterThan $code.IndexOf('Register-PSResourceRepository')
        $code | Should -Match ([regex]::Escape('if(!$passed){ throw'))
    }

    It 'says which version failed, then why, as sentences' -ForEach @(
        @{ Note = 'Under the Strict policy, no module may arrive'; Expected = '❌ Build test against 1.2.0: Under the Strict policy, no module may arrive. Nothing was released' }
        @{ Note = ''; Expected = '❌ Build test against 1.2.0: 2 test(s) and 0 test file(s) failed. Nothing was released' }
    ) {
        #The step's own line, with a result that failed
        $line = [scriptblock]::Create(((& $getStep test 'Build test') -split '\n').Where({ $_ -match '^\s*if\(!\$passed\)\{ throw' }))
        $passed = $false
        $result = @{ Note = $Note; Failed = 2; FailedContainers = 0 }
        $before = $env:NEXT_VERSION
        try{
            $env:NEXT_VERSION = '1.2.0'
            { & $line } | Should -Throw -ExceptionType ([Management.Automation.RuntimeException]) -ExpectedMessage $Expected
        }finally{ $env:NEXT_VERSION = $before }
    }
}

Describe 'Azure DevOps Build and Release: every script parses as PowerShell' {
    It 'parses the <Job> job''s <Step> step' -ForEach @(
        @{ Job = 'build'; Step = 'Install the build tools' }
        @{ Job = 'build'; Step = 'Save dependencies' }
        @{ Job = 'build'; Step = 'Get next version and build' }
        @{ Job = 'build'; Step = 'Publish to Local' }
        @{ Job = 'build'; Step = 'Record what it was built with' }
        @{ Job = 'build'; Step = 'Hand over the package' }
        @{ Job = 'build'; Step = 'BuildPlan' }
        @{ Job = 'test'; Step = 'Check the package' }
        @{ Job = 'test'; Step = 'Install the build tools' }
        @{ Job = 'test'; Step = 'Save dependencies' }
        @{ Job = 'test'; Step = 'Build test' }
        @{ Job = 'release'; Step = 'Check the package' }
        @{ Job = 'release'; Step = 'Apply Version Tag' }
        @{ Job = 'release'; Step = 'Check the release identity' }
        @{ Job = 'release'; Step = 'Release summary' }
    ) {
        $code = & $getStep $Job $Step
        $code | Should -Not -BeNullOrEmpty
        $errors = $null
        $null = [Management.Automation.Language.Parser]::ParseInput($code, [ref]$null, [ref]$errors)
        $errors | Should -BeNullOrEmpty
    }
}
