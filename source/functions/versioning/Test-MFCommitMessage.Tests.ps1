[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $WarningPreference = 'SilentlyContinue'
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #Dependencies by filename anywhere under source/, loaded in this order. Throws if a name is missing or found more than once
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFProjectRoot.ps1'
        'Get-MFChangeLogPrefix.ps1'
        'ConvertFrom-MFCommitMessage.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #A project with its own prefixes, and a folder that isn't a project, for the defaults
    $project = Join-Path $TestDrive 'project'
    $null = New-Item -ItemType Directory -Path $project
    @{ moduleName = 'Thing'; changeLogTypes = @{ ci = $true; docs = $false; security = 'Security Fixes' } } | Export-Clixml -LiteralPath (Join-Path $project 'moduleForgeConfig.xml')
    $elsewhere = Join-Path $TestDrive 'elsewhere'
    $null = New-Item -ItemType Directory -Path $elsewhere
}

Describe 'Test-MFCommitMessage' {

    It 'lists a known prefix under its heading, with its scope' {
        $result = Test-MFCommitMessage 'feat(Get-Thing): adds -Force' -ModulePath $elsewhere
        $result.Valid | Should -BeTrue
        $result.Outcome | Should -Be 'Listed'
        $result.Heading | Should -Be 'New Features'
        $result.Scope | Should -Be 'Get-Thing'
        $result.Reason | Should -Be 'Listed under New Features, in a Get-Thing bullet'
    }

    It 'leaves a known prefix out on purpose, and is still valid' {
        $result = Test-MFCommitMessage 'chore: tidy' -ModulePath $elsewhere
        $result.Valid | Should -BeTrue
        $result.Outcome | Should -Be 'LeftOut'
        $result.Heading | Should -BeNullOrEmpty
    }

    It 'lists a breaking change under Breaking Changes, whatever its prefix' {
        $result = Test-MFCommitMessage 'chore!: drops the old config' -ModulePath $elsewhere
        $result.Outcome | Should -Be 'Breaking'
        $result.Heading | Should -Be 'Breaking Changes'
        (Test-MFCommitMessage "fix: a`n`nBREAKING CHANGE: it's different" -ModulePath $elsewhere).Breaking | Should -BeTrue
    }

    It 'reads skip-changelog: true in the body as left out on purpose' {
        $result = Test-MFCommitMessage "feat: a`n`nskip-changelog: true" -ModulePath $elsewhere
        $result.Valid | Should -BeTrue
        $result.Outcome | Should -Be 'Skipped'
    }

    It 'is not valid with no prefix, and says how to fix it' {
        $result = Test-MFCommitMessage 'tidied things' -ModulePath $elsewhere
        $result.Valid | Should -BeFalse
        $result.Outcome | Should -Be 'NoPrefix'
        $result.Reason | Should -BeLike '*Start it with one*'
    }

    It 'suggests the prefix meant, for <Written>' -ForEach @(
        @{ Written = 'feature: adds -Force'; Expected = 'feat: adds -Force' }
        @{ Written = 'bugfix(Get-Thing): works again'; Expected = 'fix(Get-Thing): works again' }
        @{ Written = 'documentation: a page'; Expected = 'docs: a page' }
        @{ Written = 'refactoring: simpler'; Expected = 'refactor: simpler' }
    ) {
        $result = Test-MFCommitMessage $Written -ModulePath $elsewhere
        $result.Valid | Should -BeFalse
        $result.Outcome | Should -Be 'UnknownPrefix'
        $result.Suggestion | Should -Be $Expected
    }

    It 'makes no suggestion when nothing is close' {
        (Test-MFCommitMessage 'wibble: something' -ModulePath $elsewhere).Suggestion | Should -BeNullOrEmpty
    }

    It 'follows the project''s changeLogTypes' {
        (Test-MFCommitMessage 'ci: faster' -ModulePath $project).Heading | Should -Be 'CI and Pipeline Changes'
        (Test-MFCommitMessage 'docs: a page' -ModulePath $project).Outcome | Should -Be 'LeftOut'
        (Test-MFCommitMessage 'security: a fix' -ModulePath $project).Heading | Should -Be 'Security Fixes'
        (Test-MFCommitMessage 'security: a fix' -ModulePath $elsewhere).Outcome | Should -Be 'UnknownPrefix'
    }

    It 'notes a subject over 120 characters, and is still valid' {
        $result = Test-MFCommitMessage ('feat: ' + ('a' * 120)) -ModulePath $elsewhere
        $result.Valid | Should -BeTrue
        $result.Notes[0] | Should -BeLike '*126 characters*'
    }

    It 'checks each message from the pipeline, reading only the first line as the subject' {
        $results = @("feat: one`n`nA body line", 'oops' | Test-MFCommitMessage -ModulePath $elsewhere)
        $results.Count | Should -Be 2
        $results[0].Subject | Should -Be 'feat: one'
        $results.Valid | Should -Be @($true, $false)
    }
}
