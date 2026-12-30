# NOTE: This lives in the dedicated /tests folder as what it checks is the Build and Release template
# (source/resource), and ModuleForge's own copy, which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $pipelines = @(
        @{ Name = 'GitHub template'; Path = Join-Path $projectRoot 'source/resource/github/workflows/buildandrelease.yml'; Workflow = 'psgalleryRelease.yml'; PSGalleryPath = Join-Path $projectRoot 'source/resource/github/workflows/psgalleryRelease.yml.example' }
        @{ Name = 'ModuleForge''s own workflow'; Path = Join-Path $projectRoot '.github/workflows/buildandrelease.yml'; Workflow = 'psgalleryRelease_NoModuleForge.yml'; PSGalleryPath = Join-Path $projectRoot '.github/workflows/psgalleryRelease_NoModuleForge.yml' }
    )
}

Describe 'Build and Release PSGallery publish in the <Name>' -ForEach $pipelines {
    BeforeAll{
        $text = (Get-Content -Path $Path -Raw) -replace '\r\n', "`n"
        $lines = $text -split '\n'
        $step = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Contains('- name: Decide on PSGallery') })
        $first = [array]::FindIndex($lines, $step, [Predicate[string]]{ param($l) $l.Trim() -eq 'run: |' }) + 1
        $next = [array]::FindIndex($lines, $first, [Predicate[string]]{ param($l) $l.TrimStart().StartsWith('- name: ') })
        $stepText = $lines[$step..($next - 1)] -join "`n"
        $indent = $lines[$first].Length - $lines[$first].TrimStart().Length
        $code = ($lines[$first..($next - 1)] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"
        $decide = [scriptblock]::Create($code)
        #The template's release steps are in finaliseRelease.yml. ModuleForge's own workflow, which isn't a template, has its own
        $finalisePath = Join-Path (Split-Path -Path $Path -Parent) 'finaliseRelease.yml'
        $releaseText = if(Test-Path -LiteralPath $finalisePath){ (Get-Content -LiteralPath $finalisePath -Raw) -replace '\r\n', "`n" }else{ $text }
        $releaseJob = $releaseText.Substring($releaseText.IndexOf("`n  release:`n"))

        $project = Join-Path ([IO.Path]::GetTempPath()) "mfPSGallery-$([guid]::NewGuid().Guid.Substring(0,8))"
        $null = New-Item -ItemType Directory -Path (Join-Path $project '.github/workflows')
        #Runs the step from the project, as the pipeline does, and gives back what it wrote
        $run = {
            param(
                [Nullable[bool]]$Publish = $true,
                [bool]$AllowPrivate = $false,
                [string]$Release = 'Promote to Stable (rebuilds the last prerelease''s commit as x.y.z)',
                [string]$Version = '1.2.0',
                [string]$Visibility = 'public',
                [switch]$AllowUnreleased,
                [switch]$DryRun,
                [switch]$NoWorkflow
            )
            $config = [ordered]@{ moduleName = 'GalleryModule' }
            if($null -ne $Publish){ $config.publishStableToPSGallery = $Publish }
            if($AllowPrivate){ $config.allowPSGalleryPublishForPrivateRepo = $true }
            [PSCustomObject]$config | Export-Clixml -Path (Join-Path $project 'moduleForgeConfig.xml')
            $workflowPath = Join-Path $project ".github/workflows/$Workflow"
            if($NoWorkflow){ Remove-Item -Path $workflowPath -ErrorAction SilentlyContinue }else{ Set-Content -Path $workflowPath -Value 'name: PSGallery Release' }
            $outputPath = Join-Path $project 'output.txt'
            $summaryPath = Join-Path $project 'summary.md'
            Remove-Item -Path $outputPath, $summaryPath -ErrorAction SilentlyContinue
            $stepEnv = [ordered]@{
                GITHUB_OUTPUT = $outputPath
                GITHUB_STEP_SUMMARY = $summaryPath
                RELEASE = $Release
                NEXT_VERSION = $Version
                VISIBILITY = $Visibility
                ALLOW_UNRELEASED_CHANGES = if($AllowUnreleased){ 'true' }else{ 'false' }
                DRY_RUN = if($DryRun){ 'true' }else{ 'false' }
                PSGALLERY_WORKFLOW = $Workflow
            }
            #Put back what was there after. In CI these tests run inside a workflow step, whose own GITHUB_OUTPUT and
            #GITHUB_STEP_SUMMARY must survive them, or the step's outputs are written to nowhere
            $saved = @{}
            foreach($name in $stepEnv.Keys){ $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $stepEnv[$name]) }
            Push-Location $project
            try{
                $log = & $decide *>&1 | Out-String
            }finally{
                Pop-Location
                foreach($name in $saved.Keys){ [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
            }
            $outputs = @{}
            Get-Content -Path $outputPath | ForEach-Object { $k, $v = $_ -split '=', 2; $outputs[$k] = $v }
            [PSCustomObject]@{
                Publish = $outputs.publish
                Workflow = $outputs.workflow
                Log = $log
                Summary = if(Test-Path $summaryPath){ Get-Content -Path $summaryPath -Raw }else{ '' }
            }
        }
    }

    AfterAll{
        Remove-Item -Path $project -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'Should decide in the build job, naming <Workflow>' {
        $step | Should -BeGreaterThan 0 -Because 'the step should exist'
        $stepText | Should -Match "PSGALLERY_WORKFLOW: $([regex]::Escape($Workflow))"
        $stepText | Should -Match ([regex]::Escape('VISIBILITY: ${{ github.event.repository.visibility }}'))
        $text | Should -Match ([regex]::Escape('psgallery: ${{ steps.psgallery.outputs.publish }}'))
        $text | Should -Match ([regex]::Escape('psgallery_workflow: ${{ steps.psgallery.outputs.workflow }}'))
    }

    It 'Should start the PSGallery workflow from the release job, with the tag, after publishing to GitHub Packages' {
        $releaseJob | Should -Match 'actions: write'
        $start = $releaseJob.IndexOf('- name: Start the PSGallery publish')
        $start | Should -BeGreaterThan $releaseJob.IndexOf('- name: Publish to GitHub Packages')
        $releaseJob | Should -Match "if: (needs\.build\.outputs|fromJSON\(inputs\.release\))\.psgallery == 'true'"
        $releaseJob | Should -Match ([regex]::Escape('gh workflow run $env:PSGALLERY_WORKFLOW --ref $env:REF -f "tag=$ver"'))
    }

    It 'Should publish a Promote to Stable from a public repository' {
        $result = & $run
        $result.Publish | Should -Be 'true'
        $result.Workflow | Should -Be $Workflow
        $result.Summary | Should -Match "starts $([regex]::Escape($Workflow)) to publish v1\.2\.0"
    }

    It 'Should say nothing, and not publish, when the setting is <Setting>' -ForEach @(
        @{ Setting = 'not set'; Value = $null }
        @{ Setting = 'off'; Value = $false }
    ) {
        $result = & $run -Publish $Value
        $result.Publish | Should -Be 'false'
        $result.Log | Should -Match 'publishStableToPSGallery is not set'
        $result.Summary | Should -BeNullOrEmpty
    }

    It 'Should not publish a prerelease, or mention it in the summary' {
        $result = & $run -Release 'Next Prerelease (x.y.z-prevN -> prevN+1, or starts a patch series from stable)' -Version '1.2.0-prev003'
        $result.Publish | Should -Be 'false'
        $result.Log | Should -Match 'is a prerelease'
        $result.Summary | Should -BeNullOrEmpty
    }

    It 'Should not publish a stable release that is not a Promote to Stable' {
        $result = & $run -Release 'Stable Release: patch (x.y.z -> x.y.Z)' -Version '1.2.1'
        $result.Publish | Should -Be 'false'
        $result.Summary | Should -Match 'Only Promote to Stable publishes'
        $result.Summary | Should -Match 'with tag v1\.2\.1'
    }

    It 'Should not publish when allow_unreleased_changes is ticked' {
        $result = & $run -AllowUnreleased
        $result.Publish | Should -Be 'false'
        $result.Summary | Should -Match 'allow_unreleased_changes'
    }

    It 'Should not publish without the PSGallery workflow, saying how to add it' {
        $result = & $run -NoWorkflow
        $result.Publish | Should -Be 'false'
        $result.Summary | Should -Match 'Add-MFProjectWorkflow -Name PSGalleryRelease'
    }

    It 'Should not publish from a <Visibility> repository unless allowed' -ForEach @(
        @{ Visibility = 'private' }
        @{ Visibility = 'internal' }
        @{ Visibility = '' }
    ) {
        $result = & $run -Visibility $Visibility
        $result.Publish | Should -Be 'false'
        $result.Summary | Should -Match 'AllowPSGalleryPublishForPrivateRepo'
        (& $run -Visibility $Visibility -AllowPrivate $true).Publish | Should -Be 'true'
    }

    It 'Should not publish from a dry run, saying what a real run would do' {
        $result = & $run -DryRun
        $result.Publish | Should -Be 'false'
        $result.Summary | Should -Match 'dry run'
        $result.Summary | Should -Match 'A real run would start'
    }

    It 'Should leave GITHUB_OUTPUT and GITHUB_STEP_SUMMARY as they were, as CI runs these tests inside a step' {
        $before = $env:GITHUB_OUTPUT, $env:GITHUB_STEP_SUMMARY
        $null = & $run
        $env:GITHUB_OUTPUT | Should -Be $before[0]
        $env:GITHUB_STEP_SUMMARY | Should -Be $before[1]
    }

    It 'Should let the PSGallery workflow take the tag to publish, defaulting to the latest stable' {
        $psgallery = (Get-Content -Path $PSGalleryPath -Raw) -replace '\r\n', "`n"
        $psgallery | Should -Match '(?m)^      tag:\n'
        $psgallery | Should -Match "default: 'latest-stable'"
        $psgallery | Should -Not -Match 'latest-release'
        $psgallery | Should -Match ([regex]::Escape('$_.tagName -ceq $env:TAG'))
    }

    It 'publishes only the copy Test-MFReleaseChecksum matched to the release''s checksums, after it checks' {
        $psgallery = (Get-Content -Path $PSGalleryPath -Raw) -replace '\r\n', "`n"
        $check = $psgallery.IndexOf('Test-MFReleaseChecksum -ModuleName $moduleName -Version $version')
        $publish = $psgallery.IndexOf('Publish-PSResource @publishSplat')
        $check | Should -BeGreaterThan 0
        $publish | Should -BeGreaterThan $check
        $psgallery.Substring($check, $publish - $check) | Should -Match ([regex]::Escape('-FailOnProblem'))
        $psgallery | Should -Match 'Path\s+= \$check\.ModuleBase'
        $psgallery | Should -Not -Match 'moduleFound'
    }
}
