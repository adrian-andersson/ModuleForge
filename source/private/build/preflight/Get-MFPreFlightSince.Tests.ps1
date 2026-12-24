[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightSince'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    . (Join-Path $projectRoot 'tests/fixtures/GitRepoFixture.ps1')
    $repo = New-MFTestGitRepo -History @(@{ Message = 'feat: start'; Tag = 'v1.0.0' }, @{ Message = 'feat: more' })
    $tree = [PSCustomObject]@{ Tree = 'now' }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

AfterAll{
    #git makes its object files read-only, so -Force
    Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue
}
Describe 'Get-MFPreFlightSince' {
    It 'Should give the commit a tag names' {
        $since = Get-MFPreFlightSince -Since 'v1.0.0' -ModulePath $repo
        $since.Base | Should -Be (git -C $repo rev-parse 'v1.0.0^{commit}')
        $since.To | Should -BeNullOrEmpty
        $since.From | Should -Be 'since v1.0.0'
    }

    It 'Should refuse one that isn''t there' {
        { Get-MFPreFlightSince -Since 'v9.9.9' -ModulePath $repo } | Should -Throw '*isn''t a commit, branch or tag*'
    }

    It 'Should give the last pass''s files, and the files now' {
        $record = [PSCustomObject]@{ Tree = "$(git -C $repo rev-parse 'HEAD^{tree}')"; When = '2026-12-25 14:02' }
        $since = Get-MFPreFlightSince -Since LastPass -Record $record -Tree $tree -ModulePath $repo
        $since.Base | Should -Be $record.Tree
        $since.To | Should -Be 'now'
        $since.From | Should -Be 'since the last pass, at 2026-12-25 14:02'
    }

    It 'Should give nothing without a last pass, or when git has cleared its files away' {
        Get-MFPreFlightSince -Since LastPass -Tree $tree -ModulePath $repo | Should -BeNullOrEmpty
        Get-MFPreFlightSince -Since LastPass -Record ([PSCustomObject]@{ Tree = 'a' * 40 }) -Tree $tree -ModulePath $repo | Should -BeNullOrEmpty
    }
}
