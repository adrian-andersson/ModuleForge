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

BeforeAll{
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent }
    #The workflow calls Get-MFNextSemver from the installed ModuleForge, so use the source's
    . (Join-Path $projectRoot 'source/private/versioning/ConvertTo-MFSemver.ps1')
    . (Join-Path $projectRoot 'source/functions/versioning/Get-MFNextSemver.ps1')
}

Describe 'Build and Release version in the <Name>' -ForEach $workflows {
    BeforeAll{
        $lines = (Get-Content -Path $Path -Raw) -split '\r?\n'
        #The workflow's own lines, from reading the release choice to working out the version, run as they are
        #Ignoring case, as the templates write the command names differently
        $semver = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Contains('$nextVersion = get-mfNextSemver @nextVerSplat', [StringComparison]::OrdinalIgnoreCase) })
        #The last reading of the choice before it, in case a template reads it in an earlier step too
        $first = [array]::FindLastIndex($lines, $semver, [Predicate[string]]{ param($l) $l.Contains('$choice = ($env:RELEASE', [StringComparison]::OrdinalIgnoreCase) })
        $indent = $lines[$first].Length - $lines[$first].TrimStart().Length
        #The } closing the first release's else, at the same indent as the choice
        $last = $semver + 1
        while($lines[$last].Trim() -ne '}' -or ($lines[$last].Length - $lines[$last].TrimStart().Length) -ne $indent){ $last++ }
        $code = ($lines[$first..$last] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"
        $patternLine = ($lines | Where-Object { $_.TrimStart().StartsWith('$semverTag = ') } | Select-Object -First 1).Trim()
        $code = "$patternLine`n$code"

        #A real repository, as the step reads its tags with git
        . (Join-Path $projectRoot 'tests/fixtures/GitRepoFixture.ps1')
        $repo = New-MFTestGitRepo -History @(@{ Message = 'feat: first' })
        #The tags the last test left, to take away before the next one's
        $tagged = [Collections.Generic.List[string]]::new()

        $invokeVersion = {
            param([string]$Release, [string[]]$Tags, [object]$StartVersion, [string]$Latest = '1.0.0', [int]$CommitsAfter, [switch]$Allow)
            Push-Location $repo
            try{
                #This test's tags in place of the last one's, in one git call
                Update-MFTestGitTag -Path $repo -Remove $tagged -Add @($Tags)
                $tagged.Clear()
                foreach($tag in $Tags){ $tagged.Add($tag) }
                for($i = 1; $i -le $CommitsAfter; $i++){ git commit -q --allow-empty -m "fix: after the prerelease $i" }
                $env:ALLOW_UNRELEASED_CHANGES = if($Allow){ 'true' }else{ 'false' }
                $config = [PSCustomObject]@{ moduleName = 'TestModule' }
                if($null -ne $StartVersion){ $config | Add-Member -NotePropertyName startVersion -NotePropertyValue $StartVersion }
                $config | Export-Clixml -Path (Join-Path $repo 'moduleForgeConfig.xml')
                $env:RELEASE = $Release
                $latest = $Latest
                . ([scriptblock]::Create($code))
                "$nextVersion"
            }finally{
                Remove-Item Env:RELEASE, Env:ALLOW_UNRELEASED_CHANGES -ErrorAction Ignore
                Pop-Location
            }
        }
    }

    AfterAll{
        Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction Ignore
    }

    It 'Should start at <Expected> for <Release> with no tag, and a start version of <StartVersion>' -ForEach @(
        @{ Release = 'Next Prerelease (x.y.z-prevN -> prevN+1)'; StartVersion = 1; Expected = '1.0.0-prev001' }
        @{ Release = 'New Prerelease Series: minor (x.y.z -> x.Y.0-prev001)'; StartVersion = 0; Expected = '0.0.0-prev001' }
        @{ Release = 'New Prerelease Series: major (x.y.z -> X.0.0-prev001)'; StartVersion = 3; Expected = '3.0.0-prev001' }
        @{ Release = 'Stable Release: patch (x.y.z -> x.y.Z)'; StartVersion = 2; Expected = '2.0.0' }
        @{ Release = 'Next Prerelease (x.y.z-prevN -> prevN+1)'; StartVersion = $null; Expected = '1.0.0-prev001' }
        @{ Release = 'Next Prerelease (x.y.z-prevN -> prevN+1)'; StartVersion = '2.3.0'; Expected = '2.3.0-prev001' }
        @{ Release = 'Stable Release: patch (x.y.z -> x.y.Z)'; StartVersion = '2.3.0'; Expected = '2.3.0' }
    ) {
        & $invokeVersion -Release $Release -Tags @() -StartVersion $StartVersion | Should -Be $Expected
    }

    It 'Should refuse Promote to Stable before there is a release' {
        { & $invokeVersion -Release 'Promote to Stable (x.y.z-prevN -> x.y.z)' -Tags @() -StartVersion 1 } | Should -Throw '*no release yet*'
    }

    It 'Should ignore the start version once there is a release' {
        & $invokeVersion -Release 'Next Prerelease (x.y.z-prevN -> prevN+1)' -Tags @('v1.2.0') -StartVersion 5 -Latest '1.2.0' | Should -Be '1.2.1-prev001'
    }

    It 'Should promote the last prerelease when nothing has been merged since' {
        & $invokeVersion -Release 'Promote to Stable (rebuilds the last prerelease''s commit as x.y.z)' -Tags @('v1.1.0-prev002') -Latest '1.1.0-prev002' | Should -Be '1.1.0'
    }

    It 'Should refuse Promote to Stable with commits since the last prerelease, naming them' {
        { & $invokeVersion -Release 'Promote to Stable (rebuilds the last prerelease''s commit as x.y.z)' -Tags @('v1.1.0-prev002') -Latest '1.1.0-prev002' -CommitsAfter 2 } | Should -Throw '*2 commit(s) since v1.1.0-prev002*fix: after the prerelease*'
    }

    It 'Should promote anyway with commits since the last prerelease when allow_unreleased_changes is ticked' {
        & $invokeVersion -Release 'Promote to Stable (rebuilds the last prerelease''s commit as x.y.z)' -Tags @('v1.1.0-prev002') -Latest '1.1.0-prev002' -CommitsAfter 1 -Allow | Should -Be '1.1.0'
    }

    It 'Should let Next Prerelease take commits since the last prerelease' {
        & $invokeVersion -Release 'Next Prerelease (x.y.z-prevN -> prevN+1)' -Tags @('v1.1.0-prev002') -Latest '1.1.0-prev002' -CommitsAfter 1 | Should -Be '1.1.0-prev003'
    }

    It 'Should treat a tag that is not a semantic version as no release' {
        & $invokeVersion -Release 'Next Prerelease (x.y.z-prevN -> prevN+1)' -Tags @('v1.2') -StartVersion 2 | Should -Be '2.0.0-prev001'
    }
}
