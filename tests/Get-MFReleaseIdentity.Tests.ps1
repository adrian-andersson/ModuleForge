# NOTE: This lives in the dedicated /tests folder as the script under test is a resource template,
# and neither source/resource nor its tests are discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/release-checks/Get-MFReleaseIdentity.ps1'

    #Stands in for gh, which may not be installed, and answers from $runs: each run's id and the tag its release.json
    #holds, or $null for a run with no release-identity artifact. $tags maps a tag to its commit
    $commit = 'ab' * 20
    function gh
    {
        $ghCalls.Add(($args -join ' '))
        $global:LASTEXITCODE = 0
        switch -Wildcard ($args -join ' ')
        {
            'api repos/{owner}/{repo}/commits/*' {
                $tag = [uri]::UnescapeDataString(($args[1] -split '/')[-1])
                if($tags.ContainsKey($tag)){ $tags[$tag] }else{ $global:LASTEXITCODE = 1 }
            }
            'run list *' { $runs.Keys }
            'run download *' {
                $id = $args[2]
                if($runs.Contains($id) -and $runs[$id])
                {
                    "{ ""SchemaVersion"": 1, ""Tag"": ""$($runs[$id])"" }" | Set-Content -LiteralPath (Join-Path $args[6] 'release.json')
                }else{
                    $global:LASTEXITCODE = 1
                    'no artifact matches any of the names or patterns provided'
                }
            }
        }
    }
}

Describe 'Get-MFReleaseIdentity' {
    BeforeEach{
        $ghCalls = [Collections.Generic.List[string]]::new()
        $destination = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('n'))
        $tags = @{ 'v1.2.0' = $commit; 'v1.2.0-prev003' = $commit }
    }

    It 'downloads release.json from the run it''s given, and returns its path' {
        $runs = [ordered]@{ '200' = 'v1.2.0' }
        $path = & $scriptPath -RunId '200' -Destination $destination
        $path | Should -Be (Join-Path $destination '200/release.json')
        (Get-Content -LiteralPath $path -Raw | ConvertFrom-Json).Tag | Should -Be 'v1.2.0'
        $ghCalls | Should -Be @("run download 200 --name release-identity --dir $(Join-Path $destination '200')")
    }

    It 'returns what the run made without checking its tag, so Test-MFReleaseIdentity can say it''s the wrong one' {
        $runs = [ordered]@{ '200' = 'v1.2.0' }
        & $scriptPath -RunId '200' -Tag 'v1.3.0' -Destination $destination | Should -Not -BeNullOrEmpty
    }

    It 'finds the run that released a tag, past a run that released another version of the same commit' {
        #Newest first: the Promote to Stable run, then the prerelease run it rebuilt, then a dry run with no artifact
        $runs = [ordered]@{ '300' = 'v1.2.0'; '200' = 'v1.2.0-prev003'; '100' = $null }
        $path = & $scriptPath -Tag 'v1.2.0-prev003' -Destination $destination
        $path | Should -Be (Join-Path $destination '200/release.json')
        $ghCalls[0] | Should -Be 'api repos/{owner}/{repo}/commits/v1.2.0-prev003 --jq .sha'
        $ghCalls[1] | Should -Be "run list --workflow buildandrelease.yml --commit $commit --status success --limit 20 --json databaseId --jq .[].databaseId"
    }

    It 'returns nothing, with a warning, when the run has no release.json' {
        $runs = [ordered]@{ '100' = $null }
        $path = & $scriptPath -RunId '100' -Destination $destination -WarningVariable warnings -WarningAction SilentlyContinue
        $path | Should -BeNullOrEmpty
        $warnings | Should -HaveCount 1
        "$($warnings[0])" | Should -BeLike 'No release.json in run 100.*'
    }

    It 'returns nothing, with a warning, when no run released the tag' {
        $runs = [ordered]@{ '300' = 'v1.2.0' }
        $path = & $scriptPath -Tag 'v1.2.0-prev003' -Destination $destination -WarningVariable warnings -WarningAction SilentlyContinue
        $path | Should -BeNullOrEmpty
        "$($warnings[0])" | Should -BeLike 'No release.json in the buildandrelease.yml runs on the commit tagged v1.2.0-prev003.*'
    }

    It 'returns nothing, with a warning, when the tag isn''t there' {
        $runs = [ordered]@{}
        $path = & $scriptPath -Tag 'v9.9.9' -Destination $destination -WarningVariable warnings -WarningAction SilentlyContinue
        $path | Should -BeNullOrEmpty
        "$($warnings[0])" | Should -Be 'No commit found for tag v9.9.9, so there''s no release.json to find'
    }

    It 'needs a run id or a tag, and a run id that is one' {
        { & $scriptPath -Destination $destination } | Should -Throw -ExpectedMessage 'Give -RunId, or -Tag*'
        { & $scriptPath -RunId 'latest' -Destination $destination } | Should -Throw -ExpectedMessage "RunId 'latest' isn't a run id"
    }
}
