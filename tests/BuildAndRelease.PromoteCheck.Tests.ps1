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

BeforeAll{
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent }
    $sourcePath = Join-Path $projectRoot 'source'
    #ModuleForge's own way of finding the latest version, to check the step agrees with it
    $dependencies = & (Join-Path $sourcePath 'resource/scripts/Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ConvertTo-MFSemver.ps1'
        'Get-MFGitVersionTag.ps1'
    )
    $dependencies.ForEach{ . $_ }
}

Describe 'Build and Release Check Promote to Stable step in the <Name>' -ForEach $pipelines {
    BeforeAll{
        $lines = (Get-Content -Path $Path -Raw) -split '\r?\n'
        if($Platform -eq 'GitHub')
        {
            $step = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Contains('- name: Check Promote to Stable') })
            $first = [array]::FindIndex($lines, $step, [Predicate[string]]{ param($l) $l.Trim() -eq 'run: |' }) + 1
            $next = [array]::FindIndex($lines, $first, [Predicate[string]]{ param($l) $l.TrimStart().StartsWith('- name: ') })
            $stepText = $lines[$step..($next - 1)] -join "`n"
        }else{
            $display = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq "displayName: 'Check Promote to Stable'" })
            $first = [array]::FindLastIndex($lines, $display, [Predicate[string]]{ param($l) $l.Trim() -eq '- pwsh: |' }) + 1
            $next = $display
            $stepText = $lines[($first - 1)..($display + 6)] -join "`n"
        }
        $indent = $lines[$first].Length - $lines[$first].TrimStart().Length
        $code = ($lines[$first..($next - 1)] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"
        $check = [scriptblock]::Create($code)

        #A fresh repository for each test, made in one go: a first commit, then the tags given, in the order given, each
        #on a new commit, then any commits after. A real one, outside TestDrive, as git makes its object files read-only
        . (Join-Path $projectRoot 'tests/fixtures/GitRepoFixture.ps1')
        $repos = [Collections.Generic.List[string]]::new()
        $current = @{ Repo = $null }
        $setHistory = {
            param([string[]]$Tags, [int]$CommitsAfter = 0)
            $history = @(@{ Message = 'chore: start' })
            $history += foreach($tag in $Tags){ @{ Message = "feat: for $tag"; Tag = $tag } }
            $history += for($i = 0; $i -lt $CommitsAfter; $i++){ @{ Message = "fix: after the prerelease $i" } }
            $current.Repo = New-MFTestGitRepo -History $history
            $repos.Add($current.Repo)
        }
        $invokeCheck = {
            param([string]$Allow = 'false', [int]$Attempt = 1)
            $env:ALLOW_UNRELEASED_CHANGES = $Allow
            $env:RUN_ATTEMPT = $Attempt
            Push-Location $current.Repo
            try{
                & $check 6>&1 4>$null
            }finally{
                Pop-Location
                Remove-Item Env:ALLOW_UNRELEASED_CHANGES, Env:RUN_ATTEMPT -ErrorAction Ignore
            }
        }
    }

    AfterAll{
        foreach($repo in $repos){ Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction Ignore }
    }

    It 'Should come before ModuleForge is installed' {
        $raw = Get-Content -Path $Path -Raw
        $raw.IndexOf('Check Promote to Stable') | Should -BeLessThan $raw.IndexOf('Install-MFBuildDependencies.ps1')
    }

    It 'Should only run for Promote to Stable, and pass allow_unreleased_changes and the attempt in' {
        $stepText.Contains('Promote to Stable'')') | Should -BeTrue
        $stepText.Contains('ALLOW_UNRELEASED_CHANGES:') | Should -BeTrue
        $stepText.Contains('RUN_ATTEMPT:') | Should -BeTrue
    }

    It 'Should pass when nothing was merged since the last prerelease' {
        & $setHistory 'v1.0.0', 'v1.1.0-prev001'
        "$(& $invokeCheck)" | Should -BeLike '*Promoting v1.1.0-prev001*'
    }

    It 'Should fail when something was merged since the last prerelease, naming it' {
        & $setHistory 'v1.1.0-prev001' -CommitsAfter 1
        { & $invokeCheck } | Should -Throw '*1 commit(s) since v1.1.0-prev001*fix: after the prerelease 0*'
    }

    It 'Should pass with allow_unreleased_changes ticked, saying so' {
        & $setHistory 'v1.1.0-prev001' -CommitsAfter 2
        "$(& $invokeCheck -Allow 'true')" | Should -BeLike '*2 commit(s) since*allow_unreleased_changes*'
    }

    It 'Should read Azure DevOps'' True for a ticked box' {
        & $setHistory 'v1.1.0-prev001' -CommitsAfter 1
        "$(& $invokeCheck -Allow 'True')" | Should -BeLike '*Promoting v1.1.0-prev001*'
    }

    It 'Should fail when the latest version is already stable' {
        & $setHistory 'v1.1.0-prev001', 'v1.1.0'
        { & $invokeCheck } | Should -Throw '*v1.1.0 is already stable*'
    }

    It 'Should fail when there is no release yet' {
        & $setHistory @()
        { & $invokeCheck } | Should -Throw '*no release yet*'
    }

    It 'Should leave a rerun of a run that tagged this commit to the build step' {
        & $setHistory 'v1.1.0-prev001', 'v1.1.0'
        "$(& $invokeCheck -Attempt 2)" | Should -BeLike '*Rerun of a run that tagged this commit*'
    }

    It 'Should find the same latest version as ModuleForge, by version, not by when or how it was tagged' {
        & $setHistory 'v1.10.0-prev002', 'v1.9.0', 'v1.10.0-prev010', 'v1.10.0-prev009', 'v1.2', 'notAVersion'
        Push-Location $current.Repo
        try{ $moduleForgeLatest = (Get-MFGitVersionTag | Select-Object -First 1).Tag }finally{ Pop-Location }
        $moduleForgeLatest | Should -Be 'v1.10.0-prev010'
        "$(& $invokeCheck -Allow 'true')" | Should -BeLike "*Promoting $moduleForgeLatest*"
    }
}
