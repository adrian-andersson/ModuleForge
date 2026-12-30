# NOTE: This lives in the dedicated /tests folder as what it checks is the Build and Release workflow templates
# (source/resource), and ModuleForge's own copy, which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $workflows = @(
        @{ Name = 'GitHub template'; Path = Join-Path $projectRoot 'source/resource/github/workflows/buildandrelease.yml' }
        @{ Name = 'Azure DevOps template'; Path = Join-Path $projectRoot 'source/resource/azureDevOps/pipelines/buildAndRelease.yml' }
        @{ Name = 'ModuleForge''s own workflow'; Path = Join-Path $projectRoot '.github/workflows/buildandrelease.yml' }
    )
}

Describe 'Build and Release release notes in the <Name>' -ForEach $workflows {
    BeforeAll{
        $text = Get-Content -Path $Path -Raw
    }

    It 'Should describe a stable release''s whole series, with -FromLastStable' {
        $text | Should -Match 'get-mfGitChangeLog -FromLastStable'
    }

    It 'Should keep -FromLastTag for prereleases' {
        $text | Should -Match 'get-mfGitChangeLog -fromLastTag'
    }

    It 'Should decide by whether the version being built is stable, so a rerun of a stable release is covered too' {
        $text | Should -Match '\$isStableRelease = !\(\[semver\]"\$nextVersion"\)\.PreReleaseLabel'
    }

    It 'Should fall back with a warning, not fail, when the pinned ModuleForge has no -FromLastStable' {
        $text | Should -Match "Parameters\.ContainsKey\('FromLastStable'\)"
        $text | Should -Match 'write-warning .This ModuleForge has no Get-MFGitChangeLog -FromLastStable'
    }

    It 'Should build the changelog once' {
        ([regex]::Matches($text, 'get-mfGitChangeLog -(fromLastTag|FromLastStable)')).Count | Should -Be 2
    }
}

Describe 'Build and Release release notes titles in the <Name>' -ForEach $workflows {
    BeforeAll{
        $text = Get-Content -Path $Path -Raw
        #The workflow's own changelog and title lines, from deciding stable or not to the titled changelog, run as they are
        $lines = $text -split '\r?\n'
        $first = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Contains('$isStableRelease = ') })
        $last = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Contains('$changeLog = "$title') })
        $indent = $lines[$first].Length - $lines[$first].TrimStart().Length
        $code = ($lines[$first..$last] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"
        #The tag pattern, set earlier in the step for the rerun check
        $patternLine = ($lines | Where-Object { $_.TrimStart().StartsWith('$semverTag = ') } | Select-Object -First 1).Trim()
        $code = "$patternLine`n$code"

        #A real repository, as the block reads its tags with git
        . (Join-Path $PSScriptRoot 'fixtures/GitRepoFixture.ps1')
        $repo = New-MFTestGitRepo -History @(@{ Message = 'feat: first' })
        #The tags the last test left, to take away before the next one's
        $tagged = [Collections.Generic.List[string]]::new()

        #Runs the block for a version, with these tags, and a Get-MFGitChangeLog that has or lacks -FromLastStable
        $invokeTitle = {
            param([string]$NextVersion, [string[]]$Tags, [switch]$OldModuleForge, [switch]$NoChanges)
            Push-Location $repo
            try{
                #This test's tags in place of the last one's, in one git call
                Update-MFTestGitTag -Path $repo -Remove $tagged -Add @($Tags)
                $tagged.Clear()
                foreach($tag in $Tags){ $tagged.Add($tag) }
                $body = if($NoChanges){ '# No relevant commit messages to convert to changelog' }else{ "# Change Log`n`n## New Features`n- a feature" }
                $fake = if($OldModuleForge){
                    "function Get-MFGitChangeLog { param([switch]`$fromLastTag) '$body' }"
                }else{
                    "function Get-MFGitChangeLog { param([switch]`$fromLastTag, [switch]`$FromLastStable) '$body' }"
                }
                & ([scriptblock]::Create("$fake`n`$nextVersion = '$NextVersion'`n$code`n`$changeLog")) 3>$null
            }finally{
                Pop-Location
            }
        }
    }

    AfterAll{
        Remove-Item -Path $repo -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'Should title a prerelease''s notes, and say they start at the last release' {
        $notes = & $invokeTitle -NextVersion '1.1.0-prev002' -Tags 'v1.0.0','v1.1.0-prev001'
        ($notes -split "`n")[0] | Should -Be '# Prerelease Change Log'
        $notes.Contains('_Changes since v1.1.0-prev001. The stable release will list the whole series._') | Should -BeTrue
    }

    It 'Should title a stable release''s notes as the whole series, since the last stable release, counting its prereleases' {
        $notes = & $invokeTitle -NextVersion '1.1.0' -Tags 'v1.0.0-prev003','v1.0.0','v1.1.0-prev001','v1.1.0-prev002'
        ($notes -split "`n")[0] | Should -Be '# Complete Series Change Log'
        $notes.Contains('_Everything since v1.0.0, the last stable release, across 2 prereleases._') | Should -BeTrue
    }

    It 'Should leave out the version being released, so a rerun reads the same' {
        $notes = & $invokeTitle -NextVersion '1.1.0' -Tags 'v1.0.0','v1.1.0-prev001','v1.1.0'
        $notes.Contains('_Everything since v1.0.0, the last stable release, across 1 prerelease._') | Should -BeTrue
    }

    It 'Should say when a stable release is the first' {
        $notes = & $invokeTitle -NextVersion '1.0.1' -Tags 'v1.0.1-prev001','v1.0.1-prev002','v1.0.1-prev003'
        $notes.Contains('_Everything so far, as this is the first stable release, across 3 prereleases._') | Should -BeTrue
    }

    It 'Should say when a stable release has no prereleases before it' {
        $notes = & $invokeTitle -NextVersion '1.0.1' -Tags 'v1.0.0'
        $notes.Contains('_Everything since v1.0.0, the last stable release._') | Should -BeTrue
    }

    It 'Should say when it''s the first release' {
        $notes = & $invokeTitle -NextVersion '0.1.0-prev001' -Tags @()
        $notes.Contains('_Everything so far, as this is the first release._') | Should -BeTrue
    }

    It 'Should leave out tags that aren''t semantic versions exactly, such as v1.5 or v1.2.3.4' {
        $notes = & $invokeTitle -NextVersion '1.1.0' -Tags 'v1.0.0','v1.1.0-prev001','v1.0','v1.0.5.0','01.0.9','V1.0.8'
        $notes.Contains('_Everything since v1.0.0, the last stable release, across 1 prerelease._') | Should -BeTrue
        #01.1.0-prev001.5 is read by [semver] as between prev001 and prev002, but has a leading zero
        $notes = & $invokeTitle -NextVersion '1.1.0-prev002' -Tags 'v1.1.0-prev001','01.1.0-prev001.5','v1.1'
        $notes.Contains('_Changes since v1.1.0-prev001. The stable release will list the whole series._') | Should -BeTrue
    }

    It 'Should not claim the whole series when the ModuleForge used has no -FromLastStable' {
        $notes = & $invokeTitle -NextVersion '1.1.0' -Tags 'v1.0.0','v1.1.0-prev001' -OldModuleForge
        ($notes -split "`n")[0] | Should -Be '# Change Log'
        $notes.Contains('_Changes since v1.1.0-prev001 only._') | Should -BeTrue
    }

    It 'Should replace Get-MFGitChangeLog''s own heading, so there''s one title' {
        $notes = & $invokeTitle -NextVersion '1.1.0-prev002' -Tags 'v1.1.0-prev001'
        @($notes -split "`n" | Where-Object { $_ -match '^# ' }).Count | Should -Be 1
        $notes.Contains('## New Features') | Should -BeTrue
    }

    It 'Should say so when there are no changes to list' {
        $notes = & $invokeTitle -NextVersion '1.1.0-prev002' -Tags 'v1.1.0-prev001' -NoChanges
        $notes.Contains('_No conventional commits in this range._') | Should -BeTrue
        $notes.Contains('No relevant commit messages') | Should -BeFalse
    }
}

Describe 'Build and Release version tags in the <Name>' -ForEach $workflows {
    BeforeAll{
        $sourcePath = Join-Path (Split-Path $PSScriptRoot -Parent) 'source'
        . (Join-Path $sourcePath 'private/versioning/ConvertTo-MFSemver.ps1')
        $patternLine = (Get-Content -Path $Path | Where-Object { $_.TrimStart().StartsWith('$semverTag = ') } | Select-Object -First 1).Trim()
        $semverTag = $null
        . ([scriptblock]::Create($patternLine))
    }

    It 'Should read the same tags as versions as ModuleForge does, for <_>' -ForEach @(
        'v1.2.3','1.2.3','v1.5.0-prev008','v1.0.0-alpha.1','v1.0.0+build.5','v1.0.0-x-y-z.--',
        'v1','v1.5','v1.2.3.4','01.2.3','v1.0.0-01','V1.0.0','v1.0.0-a_b','release-notes',' v1.0.0'
    ) {
        $version = $null
        $workflowReads = ($_ -cmatch $semverTag) -and [semver]::TryParse(($_ -replace '^v', ''), [ref]$version)
        $workflowReads | Should -Be ([bool](ConvertTo-MFSemver -InputObject $_))
    }

    It 'Should only finish a rerun''s version from a tag that is a semantic version' {
        (Get-Content -Path $Path -Raw) | Should -Match ([regex]::Escape('git tag --points-at HEAD | Where-Object { $_ -cmatch $semverTag'))
    }
}

Describe 'Build and Release GitHub release names in the <Name>' -ForEach ($workflows | Where-Object { $_.Name -ne 'Azure DevOps template' }) {
    It 'Should name a prerelease as one, so the releases list tells them apart' {
        #The template makes the release in finaliseRelease.yml, and ModuleForge's own workflow in itself
        $finalisePath = Join-Path (Split-Path -Path $Path -Parent) 'finaliseRelease.yml'
        $releasePath = if(Test-Path -LiteralPath $finalisePath){ $finalisePath }else{ $Path }
        (Get-Content -LiteralPath $releasePath -Raw) | Should -Match ([regex]::Escape('$releaseName = if($ver -like ''*-*''){ "Prerelease $ver" }else{ "Release $ver" }'))
    }
}
