[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Save-MFPreFlightRecord'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    . (Join-Path $projectRoot 'tests/fixtures/GitRepoFixture.ps1')
    . (Join-Path $PSScriptRoot 'Get-MFPreFlightRecord.ps1')
    $repo = New-MFTestGitRepo -History @(@{ Message = 'feat: start' })
    $newResult = { param($Step, $Status = 'Passed', $Summary = 'fine') [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = @('one'); Suggestion = $null } }
    $tree = [PSCustomObject]@{ Tree = 'aaa'; Project = 'aaa' }
    $read = { Get-MFPreFlightRecord -ModulePath $repo -ModuleForgeVersion '1.7.0' }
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
Describe 'Save-MFPreFlightRecord' {
    BeforeEach{ Remove-Item -LiteralPath (Get-MFPreFlightRecord -ModulePath $repo -PathOnly) -ErrorAction Ignore }

    It 'Should keep the results that depend only on the files, inside .git, for Get-MFPreFlightRecord' {
        Save-MFPreFlightRecord -ModulePath $repo -Tree $tree -Result @((& $newResult 'Tests'), (& $newResult 'Lint' 'Findings'), (& $newResult 'Commits'), (& $newResult 'BuildTest' 'Skipped')) -TestScope All -Base 'abc' -ModuleForgeVersion '1.7.0'
        $record = & $read
        $record.Results.Step | Should -Be @('Tests', 'Lint')
        $record.Results[0].Detail | Should -Be 'one'
        $record.Results[0].Base | Should -BeNullOrEmpty -Because 'a full run isn''t compared with anything'
        $record.Tree | Should -Be 'aaa'
        git -C $repo status --porcelain | Should -BeNullOrEmpty
    }

    It 'Should mark only the tests of a run that left coverage out' {
        Save-MFPreFlightRecord -ModulePath $repo -Tree $tree -Result @((& $newResult 'Tests'), (& $newResult 'Lint')) -TestScope All -SkipCodeCoverage -ModuleForgeVersion '1.7.0'
        (& $read).Results.NoCoverage | Should -Be @($true, $false)
        Save-MFPreFlightRecord -ModulePath $repo -Tree $tree -Result @(& $newResult 'Tests') -TestScope All -ModuleForgeVersion '1.7.0'
        (& $read).Results[0].NoCoverage | Should -BeFalse
    }

    It 'Should not keep a run with no tests in place of one that had them' {
        Save-MFPreFlightRecord -ModulePath $repo -Tree $tree -Result @(& $newResult 'Tests') -TestScope All -ModuleForgeVersion '1.7.0'
        Save-MFPreFlightRecord -ModulePath $repo -Tree ([PSCustomObject]@{ Tree = 'bbb'; Project = 'bbb' }) -Result @(& $newResult 'Lint') -TestScope All -ModuleForgeVersion '1.7.0' -Last (& $read)
        (& $read).Tree | Should -Be 'aaa'
    }

    It 'Should add to the last record when the files are the same' {
        Save-MFPreFlightRecord -ModulePath $repo -Tree $tree -Result @(& $newResult 'Tests') -TestScope All -ModuleForgeVersion '1.7.0'
        Save-MFPreFlightRecord -ModulePath $repo -Tree $tree -Result @(& $newResult 'Lint') -TestScope Affected -Base 'abc' -ModuleForgeVersion '1.7.0' -Last (& $read)
        $record = & $read
        $record.Results.Step | Sort-Object | Should -Be @('Lint', 'Tests')
        $record.Results.Where({ $_.Step -eq 'Tests' }).TestScope | Should -Be 'All'
    }

    It 'Should cover, since the last pass, what that one did: <Case>' -ForEach @(
        @{ Case = 'everything'; Was = 'All'; WasBase = $null; Now = 'Affected'; Scope = 'Affected'; Base = $null }
        @{ Case = 'what changed on the branch'; Was = 'Affected'; WasBase = 'abc'; Now = 'Affected'; Scope = 'Affected'; Base = 'abc' }
        @{ Case = 'the narrower of the two'; Was = 'Changed'; WasBase = 'abc'; Now = 'Affected'; Scope = 'Changed'; Base = 'abc' }
    ) {
        Save-MFPreFlightRecord -ModulePath $repo -Tree $tree -Result @(& $newResult 'Tests') -TestScope $Was -Base "$WasBase" -ModuleForgeVersion '1.7.0'
        Save-MFPreFlightRecord -ModulePath $repo -Tree ([PSCustomObject]@{ Tree = 'bbb'; Project = 'bbb' }) -Result @(& $newResult 'Tests') -TestScope $Now -Base 'aaa' -SinceLastPass -ModuleForgeVersion '1.7.0' -Last (& $read)
        $tests = (& $read).Results[0]
        $tests.TestScope | Should -Be $Scope
        "$($tests.Base)" | Should -Be "$Base"
    }
}
