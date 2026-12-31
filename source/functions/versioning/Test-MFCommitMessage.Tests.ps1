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
        'Read-MFProjectConfig.ps1'
        'Get-MFProjectRoot.ps1'
        'Get-MFChangeLogPrefix.ps1'
        'ConvertFrom-MFCommitMessage.ps1'
        'Get-MFGitCommit.ps1'
        'ConvertTo-MFSemver.ps1'
        'Get-MFGitVersionTag.ps1'
        'Get-MFReleasedFunctionName.ps1'
        'ConvertTo-MFJson.ps1'
    )
    $dependencies.ForEach{ . $_ }
    . (join-path -path $projectRoot -childPath 'tests/fixtures/GitRepoFixture.ps1')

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

    It 'says what stops it being read as a prefix, for <Written>' -ForEach @(
        @{ Written = 'feat adds -Force'; Reason = 'There''s no colon after feat,*'; Expected = 'feat: adds -Force' }
        @{ Written = 'fix(Get-Thing) works again'; Reason = 'There''s no colon after fix(Get-Thing),*'; Expected = 'fix(Get-Thing): works again' }
        @{ Written = 'feat(Get-Thing)! drops -Old'; Reason = 'There''s no colon after feat(Get-Thing),*'; Expected = 'feat(Get-Thing)!: drops -Old' }
        @{ Written = 'feat (Get-Thing): adds -Force'; Reason = 'There''s a space between feat and its scope,*'; Expected = 'feat(Get-Thing): adds -Force' }
    ) {
        $result = Test-MFCommitMessage $Written -ModulePath $elsewhere
        $result.Valid | Should -BeFalse
        $result.Outcome | Should -Be 'NoPrefix'
        $result.Reason | Should -BeLike $Reason
        $result.Suggestion | Should -BeExactly $Expected
        #What it suggests is read as meant
        (Test-MFCommitMessage $result.Suggestion -ModulePath $elsewhere).Valid | Should -BeTrue
    }

    It 'makes no guess for <Written>, which only looks like a prefix' -ForEach @(
        @{ Written = 'features for everyone' }
        @{ Written = 'fix' }
        @{ Written = 'fixtures are smaller' }
    ) {
        $result = Test-MFCommitMessage $Written -ModulePath $elsewhere
        $result.Suggestion | Should -BeNullOrEmpty
        $result.Reason | Should -BeLike 'No prefix*'
    }

    It 'says what a revert does to the release notes, for <Written>' -ForEach @(
        @{ Written = 'revert: feat: adds -Force'; Outcome = 'UnknownPrefix' }
        @{ Written = 'Revert "feat: adds -Force"'; Outcome = 'NoPrefix' }
    ) {
        $result = Test-MFCommitMessage $Written -ModulePath $elsewhere
        $result.Valid | Should -BeFalse
        $result.Outcome | Should -Be $Outcome
        $result.Reason | Should -BeLike 'A revert has no heading of its own*the commit it undoes is still listed*'
    }

    It 'names the bullet <Bullet>' -ForEach @(
        @{ Scope = 'Update-Thing'; Bullet = 'an Update-Thing bullet' }
        @{ Scope = 'Get-Thing'; Bullet = 'a Get-Thing bullet' }
    ) {
        (Test-MFCommitMessage "feat($Scope): x" -ModulePath $elsewhere).Reason | Should -BeLike "*, in $Bullet"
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
        $results.Commit | Should -Be @($null, $null)
    }
}

Describe 'Test-MFCommitMessage -AsJson' {
    It 'gives one message as a JSON array of one' {
        $json = Test-MFCommitMessage 'feat(Get-Thing): adds -Force' -ModulePath $elsewhere -AsJson
        $json | Should -BeOfType [string]
        $json.TrimStart() | Should -BeLike '`[*'
        $read = @($json | ConvertFrom-Json)
        $read.Count | Should -Be 1
        $read[0].Outcome | Should -Be 'Listed'
        $read[0].Heading | Should -Be 'New Features'
        $read[0].Scope | Should -Be 'Get-Thing'
    }

    It 'gives every message from the pipeline in one array' {
        $json = @("feat: one`n`nA body line", 'oops') | Test-MFCommitMessage -ModulePath $elsewhere -AsJson
        @($json).Count | Should -Be 1 -Because 'it''s one JSON document, not one for each message'
        $read = @($json | ConvertFrom-Json)
        $read.Valid | Should -Be @($true, $false)
    }

    It 'gives the fields its schema gives, which Get-MFVersion -Schema reports' {
        $schema = (Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath 'resource/schemas/Test-MFCommitMessage.psd1')).Schema
        $read = @(Test-MFCommitMessage 'feature: adds -Force' -ModulePath $elsewhere -AsJson | ConvertFrom-Json)
        @($read[0].PSObject.Properties.Name | Sort-Object) | Should -Be @($schema.items.properties.Keys | Sort-Object) -Because 'a change to the output''s fields needs its schema updated, and its Version raised'
        $read[0].Outcome | Should -BeIn $schema.items.properties.Outcome.enum
    }
}

Describe 'Test-MFCommitMessage in a git repository' {
    BeforeAll{
        #A project released as v1.0.0 with Get-Old, and a branch that adds Get-New
        $configFile = Join-Path $TestDrive 'config.xml'
        @{ moduleName = 'Thing' } | Export-Clixml -LiteralPath $configFile
        $config = Get-Content -LiteralPath $configFile -Raw
        $history = @(
            @{ Message = 'feat(Get-Old): adds Get-Old'; Tag = 'v1.0.0'; Files = @{ 'moduleForgeConfig.xml' = $config; 'source/functions/Get-Old.ps1' = 'function Get-Old{}' } }
            @{ Message = 'feat(Get-New): adds Get-New'; Branch = 'feature'; Files = @{ 'source/functions/reports/Get-New.ps1' = 'function Get-New{}' } }
            @{ Message = 'fix(Get-New): handles an empty list' }
            @{ Message = 'fix(Get-Old): handles an empty list' }
            @{ Message = 'fix(buildandrelease): a workflow, not a function' }
            @{ Message = 'no prefix here' }
        )
        $repo = New-MFTestGitRepo -History $history -Checkout feature
        #A project with no release yet
        $unreleased = New-MFTestGitRepo -History @(
            @{ Message = 'feat(Get-First): adds Get-First'; Files = @{ 'moduleForgeConfig.xml' = $config; 'source/functions/Get-First.ps1' = 'function Get-First{}' } }
        )
    }

    AfterAll{
        Remove-Item -LiteralPath $repo, $unreleased -Recurse -Force -ErrorAction SilentlyContinue
    }

    Context '-Range' {
        BeforeAll{
            $results = @(Test-MFCommitMessage -Range main..HEAD -ModulePath $repo)
        }

        It 'checks every commit on the branch, newest first, with its short hash' {
            $results.Subject | Should -Be @(
                'no prefix here'
                'fix(buildandrelease): a workflow, not a function'
                'fix(Get-Old): handles an empty list'
                'fix(Get-New): handles an empty list'
                'feat(Get-New): adds Get-New'
            )
            $results.Commit | ForEach-Object { $_ | Should -Match '^[0-9a-f]{7,}$' }
        }

        It 'marks a commit with no prefix as not valid' {
            $results[0].Valid | Should -BeFalse
            $results[0].Outcome | Should -Be 'NoPrefix'
        }

        It 'suggests feat for a fix to a function the last release didn''t have, and is still valid' {
            $result = $results | Where-Object Subject -eq 'fix(Get-New): handles an empty list'
            $result.Valid | Should -BeTrue
            $result.Outcome | Should -Be 'Listed'
            $result.Suggestion | Should -Be 'feat(Get-New): handles an empty list'
            $result.Notes | Should -Contain 'Get-New didn''t exist at v1.0.0, the last release, so nobody has had it to need a fix: this is part of the feat that adds it'
        }

        It 'leaves a fix to a released function as it is' {
            $result = $results | Where-Object Subject -eq 'fix(Get-Old): handles an empty list'
            $result.Suggestion | Should -BeNullOrEmpty
            $result.Notes | Should -BeNullOrEmpty
        }

        It 'leaves a fix whose scope isn''t a function as it is' {
            ($results | Where-Object Subject -eq 'fix(buildandrelease): a workflow, not a function').Suggestion | Should -BeNullOrEmpty
        }

        It 'returns nothing for a range with no commits' {
            @(Test-MFCommitMessage -Range HEAD..HEAD -ModulePath $repo).Count | Should -Be 0
        }

        It 'gives an empty JSON array for a range with no commits, with -AsJson' {
            (Test-MFCommitMessage -Range HEAD..HEAD -ModulePath $repo -AsJson) -replace '\s' | Should -Be '[]'
        }

        It 'gives every commit in one JSON array, with -AsJson' {
            $read = @(Test-MFCommitMessage -Range main..HEAD -ModulePath $repo -AsJson | ConvertFrom-Json)
            $read.Subject | Should -Be $results.Subject
            $read.Commit | Should -Be $results.Commit
        }

        It 'throws for a range git can''t read' {
            { Test-MFCommitMessage -Range nothere..HEAD -ModulePath $repo } | Should -Throw '*Unable to read the git range*'
        }
    }

    Context 'One message' {
        It 'suggests feat for a fix to an unreleased function, as -Range does' {
            $result = Test-MFCommitMessage 'fix(Get-New): handles nothing' -ModulePath $repo
            $result.Suggestion | Should -Be 'feat(Get-New): handles nothing'
            $result.Commit | Should -BeNullOrEmpty
        }

        It 'suggests feat for a fix before the first release, saying there''s no version tag yet' {
            $result = Test-MFCommitMessage 'fix(Get-First): handles nothing' -ModulePath $unreleased
            $result.Suggestion | Should -Be 'feat(Get-First): handles nothing'
            $result.Notes | Should -Contain 'Get-First has never been released, as there''s no version tag yet, so nobody has had it to need a fix: this is part of the feat that adds it'
        }

        It 'leaves a fix to a function that isn''t in source/ as it is' {
            (Test-MFCommitMessage 'fix(Get-Nowhere): handles nothing' -ModulePath $repo).Suggestion | Should -BeNullOrEmpty
        }

        It 'leaves a fix alone outside a git repository' {
            $notGit = Join-Path $TestDrive 'notgit'
            $null = New-Item -ItemType Directory -Path (Join-Path $notGit 'source/functions') -Force
            Copy-Item -LiteralPath $configFile -Destination (Join-Path $notGit 'moduleForgeConfig.xml')
            Set-Content -LiteralPath (Join-Path $notGit 'source/functions/Get-Loose.ps1') -Value 'function Get-Loose{}'
            $result = Test-MFCommitMessage 'fix(Get-Loose): handles nothing' -ModulePath $notGit
            $result.Valid | Should -BeTrue
            $result.Suggestion | Should -BeNullOrEmpty
        }
    }
}
