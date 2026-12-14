# NOTE: This lives in the dedicated /tests folder as what it checks is source/resource/templateHistory.psd1 against the
# repository's release tags, not a function.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #A shallow clone has no tags, so the history can't be checked against them
    $hasTags = [bool](git -C $PSScriptRoot tag --list 'v*' 2>$null | Select-Object -First 1)
}

BeforeAll{
    $projectRoot = Split-Path -Path $PSScriptRoot -Parent
    $historyPath = Join-Path $projectRoot 'source/resource/templateHistory.psd1'
}

Describe 'Template history' {
    #Releases it doesn't have yet are fine, as Build and Release regenerates it before each build
    It 'Should only have template versions a release had, each with the first release that had it' -Skip:(!$hasTags) -Because 'the clone has no release tags to check it against' {
        & (Join-Path $projectRoot 'ManualIntervention/Update-MFTemplateHistory.ps1') -Check -WarningAction SilentlyContinue | Should -BeTrue
    }

    It 'Should be a data file PowerShell can read, with a first and last release for each version of each template' {
        $history = Import-PowerShellDataFile -LiteralPath $historyPath
        $history.Count | Should -BeGreaterThan 0
        foreach($path in $history.Keys)
        {
            foreach($entry in $history[$path].GetEnumerator())
            {
                $entry.Key | Should -MatchExactly '^[0-9a-f]{64}$'
                @($entry.Value).Count | Should -Be 2
            }
        }
    }
}
