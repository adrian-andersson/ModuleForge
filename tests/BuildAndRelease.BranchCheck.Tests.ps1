# NOTE: This lives in the dedicated /tests folder as what it checks is the Build and Release templates
# (source/resource), and ModuleForge's own copy, which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $pipelines = @(
        @{ Name = 'GitHub template'; Path = Join-Path $projectRoot 'source/resource/github/workflows/buildandrelease.yml'; Platform = 'GitHub' }
        @{ Name = 'ModuleForge''s own workflow'; Path = Join-Path $projectRoot '.github/workflows/buildandrelease.yml'; Platform = 'GitHub' }
        @{ Name = 'Azure DevOps template'; Path = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines/buildAndRelease.yml'; Platform = 'AzureDevOps' }
    )
}

Describe 'Build and Release Check the branch can release step in the <Name>' -ForEach $pipelines {
    BeforeAll{
        $lines = (Get-Content -Path $Path -Raw) -split '\r?\n'
        if($Platform -eq 'GitHub')
        {
            $step = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Contains('- name: Check the branch can release') })
            $first = [array]::FindIndex($lines, $step, [Predicate[string]]{ param($l) $l.Trim() -eq 'run: |' }) + 1
            $next = [array]::FindIndex($lines, $first, [Predicate[string]]{ param($l) $l.TrimStart().StartsWith('- name: ') })
            $stepText = $lines[$step..($next - 1)] -join "`n"
        }else{
            $display = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq "displayName: 'Check the branch can release'" })
            $first = [array]::FindLastIndex($lines, $display, [Predicate[string]]{ param($l) $l.Trim() -eq '- pwsh: |' }) + 1
            $next = $display
            $stepText = $lines[($first - 2)..($display + 2)] -join "`n"
        }
        $indent = $lines[$first].Length - $lines[$first].TrimStart().Length
        $code = ($lines[$first..($next - 1)] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"
        $check = [scriptblock]::Create($code)

        $project = Join-Path ([IO.Path]::GetTempPath()) "mfBranchCheck-$([guid]::NewGuid().Guid.Substring(0,8))"
        $null = New-Item -ItemType Directory -Path $project
        #A config with only the setting, as the step reads nothing else
        $setLimit = {
            param([string[]]$Branches)
            [PSCustomObject]@{ moduleName = 'BranchModule'; limitReleasesToBranches = $Branches } | Export-Clixml -Path (Join-Path $project 'moduleForgeConfig.xml')
        }
        #Runs the step from the project, as the pipeline does, on the branch given, or on a tag
        $runOn = {
            param([string]$Branch, [switch]$Tag)
            $env:BRANCH = $Branch
            $env:REF_TYPE = if($Tag){ 'tag' }else{ 'branch' }
            $env:SOURCE_BRANCH = if($Tag){ "refs/tags/$Branch" }else{ "refs/heads/$Branch" }
            Push-Location $project
            try{ & $check *>&1 | Out-String }finally{ Pop-Location }
        }
    }

    AfterAll{
        Remove-Item Env:BRANCH, Env:REF_TYPE, Env:SOURCE_BRANCH -ErrorAction SilentlyContinue
        Remove-Item -Path $project -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'Should be there, and skipped by a dry run' {
        $first | Should -BeGreaterThan 0 -Because 'the step should exist'
        if($Platform -eq 'GitHub')
        {
            $stepText | Should -Match 'if: \$\{\{ !inputs\.dry_run \}\}'
        }else{
            $stepText | Should -Match ([regex]::Escape('${{ if eq(parameters.dry_run, false) }}:'))
        }
    }

    It 'Should come before anything installs' {
        $install = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l -match 'Install-MFBuildDependencies' })
        $first | Should -BeLessThan $install
    }

    It 'Should let any branch release when the setting isn''t set' {
        & $setLimit $null
        & $runOn 'feature/anything' | Should -Match 'any branch can release'
    }

    It 'Should let <Branch> release when the setting allows <Allowed>' -ForEach @(
        @{ Branch = 'main'; Allowed = @('main') }
        @{ Branch = 'release/1.6'; Allowed = @('main', 'release/*') }
        @{ Branch = 'hotfix1'; Allowed = @('hotfix?') }
    ) {
        & $setLimit $Allowed
        & $runOn $Branch | Should -Match ([regex]::Escape("$Branch can release"))
    }

    It 'Should stop <Branch> when the setting allows <Allowed>, naming the ones allowed' -ForEach @(
        @{ Branch = 'feature/x'; Allowed = @('main') }
        @{ Branch = 'Main'; Allowed = @('main') }
        @{ Branch = 'release'; Allowed = @('release/*') }
        @{ Branch = 'mainline'; Allowed = @('main') }
    ) {
        & $setLimit $Allowed
        { & $runOn $Branch } | Should -Throw "*can't release from*$Branch*allows only $($Allowed -join ', ')*"
    }

    It 'Should stop a run from a tag, even one named like an allowed branch' {
        & $setLimit @('main')
        { & $runOn 'main' -Tag } | Should -Throw "*can't release from*"
    }
}
