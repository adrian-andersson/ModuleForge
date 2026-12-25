[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    . (Join-Path $PSScriptRoot 'ConvertTo-MFSemver.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    . (join-path -path $projectRoot -childPath 'tests/fixtures/GitRepoFixture.ps1')

    $remote = New-MFTestGitRepo -History @(
        @{ Message = 'feat: one'; Tag = 'v1.0.0', 'not-a-version' }
        @{ Message = 'feat: two'; Tag = 'v1.1.0-prev002' }
    )
    $clone = Join-Path ([IO.Path]::GetTempPath()) "mfRemoteTag-$([guid]::NewGuid().Guid.Substring(0,8))"
    $null = git clone --quiet $remote $clone 2>&1
}

AfterAll{
    Remove-Item -LiteralPath $remote, $clone -Recurse -Force -ErrorAction Ignore
}

Describe 'Get-MFRemoteVersionTag' {
    It 'lists the remote''s version tags, newest first, with one made since the last fetch, and fetches nothing' {
        git -C $remote tag v1.1.0-prev003
        $tags = @(Get-MFRemoteVersionTag -ModulePath $clone)
        $tags.Tag | Should -Be @('v1.1.0-prev003', 'v1.1.0-prev002', 'v1.0.0')
        $tags[0].Version | Should -Be ([semver]'1.1.0-prev003')
        git -C $clone tag --list | Should -Not -Contain 'v1.1.0-prev003'
    }

    It 'returns nothing with no remote' {
        Get-MFRemoteVersionTag -ModulePath $remote | Should -BeNullOrEmpty
    }

    It 'returns nothing, with no error, when the remote can''t be reached' {
        git -C $clone remote add gone (Join-Path ([IO.Path]::GetTempPath()) 'mfNoSuchRepository')
        git -C $clone config branch.main.remote gone
        try{ Get-MFRemoteVersionTag -ModulePath $clone -ErrorAction Stop | Should -BeNullOrEmpty }
        finally{ git -C $clone config branch.main.remote origin }
    }

    It 'uses origin on a branch that follows no remote' {
        git -C $clone switch -q -c feat/thing --no-track
        (Get-MFRemoteVersionTag -ModulePath $clone).Tag | Should -Contain 'v1.0.0'
    }
}
