[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightReuse'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $tree = [PSCustomObject]@{ Tree = 'aaa'; Project = 'aaa' }
    $newRecord = {
        param([string]$Scope = 'All', [string]$Base)
        [PSCustomObject]@{ When = '2026-12-25 14:02'; Project = 'aaa'; Results = @('Tests','Lint','ProjectRules','Build','BuildTest' | ForEach-Object { [PSCustomObject]@{ Step = $_; Status = 'Passed'; Summary = 'fine'; Detail = @(); Suggestion = $null; TestScope = $Scope; Base = $Base } }) }
    }
    $all = 'Commits', 'Tests', 'Lint', 'ProjectRules', 'Build', 'BuildTest'
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}
Describe 'Get-MFPreFlightReuse' {
    It 'Should give each result again when nothing has changed, saying when it''s from' {
        $reuse = Get-MFPreFlightReuse -Record (& $newRecord) -Tree $tree -Step $all -TestScope All
        $reuse.Keys | Sort-Object | Should -Be @('Build', 'BuildTest', 'Lint', 'ProjectRules', 'Tests')
        $reuse.Tests.Summary | Should -Be 'fine (from the run at 2026-12-25 14:02, as nothing has changed since. -Force runs it again)'
    }

    It 'Should give nothing when <Case>' -ForEach @(
        @{ Case = 'a file has changed'; Record = $true; Tree = [PSCustomObject]@{ Tree = 'bbb'; Project = 'bbb' } }
        @{ Case = 'nothing has passed yet'; Record = $false; Tree = [PSCustomObject]@{ Tree = 'aaa'; Project = 'aaa' } }
        @{ Case = 'there''s no repository'; Record = $true; Tree = $null }
    ) {
        $last = if($Record){ & $newRecord }
        (Get-MFPreFlightReuse -Record $last -Tree $Tree -Step $all -TestScope All).Count | Should -Be 0
    }

    It 'Should <Verb> the tests of a run with <Was> since <WasBase> for <Now> since <Base>' -ForEach @(
        @{ Verb = 'use'; Was = 'All'; WasBase = ''; Now = 'Affected'; Base = 'abc'; Used = $true }
        @{ Verb = 'use'; Was = 'Affected'; WasBase = 'abc'; Now = 'Changed'; Base = 'abc'; Used = $true }
        @{ Verb = 'use'; Was = 'Affected'; WasBase = ''; Now = 'Affected'; Base = 'abc'; Used = $true }
        @{ Verb = 'not use'; Was = 'Affected'; WasBase = 'abc'; Now = 'Affected'; Base = 'def'; Used = $false }
        @{ Verb = 'not use'; Was = 'Affected'; WasBase = ''; Now = 'All'; Base = ''; Used = $false }
        @{ Verb = 'not use'; Was = 'Changed'; WasBase = 'abc'; Now = 'Affected'; Base = 'abc'; Used = $false }
    ) {
        $reuse = Get-MFPreFlightReuse -Record (& $newRecord $Was $WasBase) -Tree $tree -Step $all -TestScope $Now -Base $Base
        $reuse.ContainsKey('Tests') | Should -Be $Used
        $reuse.ContainsKey('ProjectRules') | Should -Be $Used
        $reuse.ContainsKey('Lint') | Should -BeTrue -Because 'lint always checks every file'
    }

    It 'Should <Verb> the tests of a full run <Was> coverage for one <Now> it' -ForEach @(
        @{ Verb = 'not use'; Was = 'without'; NoCoverage = $true; Now = 'measuring'; Skip = $false; Scope = 'All'; Used = $false }
        @{ Verb = 'use'; Was = 'without'; NoCoverage = $true; Now = 'leaving out'; Skip = $true; Scope = 'All'; Used = $true }
        @{ Verb = 'use'; Was = 'with'; NoCoverage = $false; Now = 'leaving out'; Skip = $true; Scope = 'All'; Used = $true }
        @{ Verb = 'use'; Was = 'without'; NoCoverage = $true; Now = 'of the affected tests, which never measures'; Skip = $false; Scope = 'Affected'; Used = $true }
    ) {
        $record = & $newRecord
        foreach($item in $record.Results){ $item | Add-Member -NotePropertyName NoCoverage -NotePropertyValue ($NoCoverage -and $item.Step -eq 'Tests') }
        $reuse = Get-MFPreFlightReuse -Record $record -Tree $tree -Step $all -TestScope $Scope -SkipCodeCoverage:$Skip
        $reuse.ContainsKey('Tests') | Should -Be $Used
        $reuse.ContainsKey('Lint') | Should -BeTrue -Because 'coverage only matters to the tests'
    }

    It 'Should build again when the build test has to run' {
        $record = & $newRecord
        $record.Results = $record.Results.Where({ $_.Step -ne 'BuildTest' })
        (Get-MFPreFlightReuse -Record $record -Tree $tree -Step $all -TestScope All).ContainsKey('Build') | Should -BeFalse
        (Get-MFPreFlightReuse -Record $record -Tree $tree -Step 'Build' -TestScope All).ContainsKey('Build') | Should -BeTrue
    }
}
