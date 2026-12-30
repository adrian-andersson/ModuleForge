[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFChangeLogPrefix.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'ConvertTo-MFConventionsBlock'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #Facts as Get-MFProjectFacts gives them, with any given changed
    $factsWith = {
        param([hashtable]$Change = @{})
        $facts = [ordered]@{
            ModuleName = 'BlockModule'; Description = 'Does things'; ModulePath = $TestDrive; MinimumPsVersion = '5.1'
            ExportFolders = @('functions'); PreferredPublicFolder = 'Functions'; PreferredTestFileLocation = 'SideBySide'
            Platforms = @('GitHub'); OptionalWorkflows = @('BuildTest'); RuleSets = @('CLM','HelpExamples')
            ChangeLogPrefixes = @(Get-MFChangeLogPrefix); ChangelogAttribution = $false; LimitReleasesToBranches = @()
            PublishStableToPSGallery = $false; AllowPSGalleryPublishForPrivateRepo = $false; AllowAZDTagRelease = $false; ReleaseBehaviour = 'NoSign'; SignPrereleases = $false
            ModuleForgePin = '[1.5.0, 2.0.0)'; ModuleForgePinPrerelease = $false
            PesterCoverageRunner = 'Linux'; PesterAdditionalRunners = @('Windows','macOS'); PesterCoverageTestsMustPass = $true
            PesterAdditionalMustPass = $true; CoverageTarget = 75; CoverageMustPass = $true; FileCoverageTarget = 75
            FileCoverageMustPass = $false; NoFilesWithZeroCoverage = $false; LintMustPass = $false; ProjectRulesMustPass = @(); CheckSettingsSet = $false
        }
        foreach($key in $Change.Keys){ $facts[$key] = $Change[$key] }
        [PSCustomObject]$facts
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'ConvertTo-MFConventionsBlock' {
    BeforeAll{
        $block = ConvertTo-MFConventionsBlock -Facts (& $factsWith)
    }

    It 'Should give the function prefix only when the project has one' {
        $block.Contains('| Function names |') | Should -BeFalse
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ FunctionPrefix = 'ABC' })).Contains('| Function names | Start with `ABC` after the hyphen, as in `Get-ABCThing`. `New-MFFunction` writes it in |') | Should -BeTrue
    }

    It 'Should start and end with the markers, so it can be found and replaced' {
        $block | Should -BeLike '<!-- moduleforge:start*'
        $block | Should -BeLike '*<!-- moduleforge:end -->'
        $block | Should -Not -Match "`r"
    }

    It 'Should give the project''s facts' {
        $block.Contains('| Module | `BlockModule`: Does things |') | Should -Be $true
        $block.Contains('| Exported functions | `source/functions` |') | Should -Be $true
        $block.Contains('| Tests | Beside each function') | Should -Be $true
        $block.Contains('| CI | GitHub Actions |') | Should -Be $true
        $block.Contains('with `BuildTest` |') | Should -Be $true
        $block.Contains('| Project Rules | `CLM`, `HelpExamples` |') | Should -Be $true
        $block.Contains('ModuleForge `[1.5.0, 2.0.0)`, from `BuildDependencies.psd1`') | Should -Be $true
    }

    It 'Should list the prefixes in the release notes, and the ones left out' {
        $block.Contains('| `feat:` | New Features |') | Should -Be $true
        $block.Contains('`chore:`, `ci:`, `test:` are left out') | Should -Be $true
    }

    It 'Should give the commands for each step' {
        foreach($command in 'Get-MFProject','New-MFFunction','Invoke-MFBuildPreRelease -Import','Invoke-MFPreFlight','Update-MFProjectTemplate'){ $block | Should -BeLike "*$command*" }
    }

    It 'Should say both export folders are in use, and which new functions go in' {
        $both = ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ ExportFolders = @('functions','public'); PreferredPublicFolder = 'Public' })
        $both.Contains('`source/functions`, `source/public`, both built and exported. New ones go in `source/public`') | Should -Be $true
    }

    It 'Should say how to add what''s missing, <Case>' -ForEach @(
        @{ Case = 'with no CI'; Change = @{ Platforms = @(); OptionalWorkflows = @() }; Expected = '| CI | None yet. `Add-MFGithubScaffold`' }
        @{ Case = 'with no Project Rules'; Change = @{ RuleSets = @() }; Expected = '| Project Rules | None. `Add-MFProjectRules` adds them |' }
        @{ Case = 'with no pin'; Change = @{ ModuleForgePin = $null }; Expected = 'The latest ModuleForge' }
    ) {
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith $Change)).Contains($Expected) | Should -BeTrue
    }

    It 'Should name the rule sets taken out only when there are some, so other projects keep the block they have' {
        $block.Contains('Taken out with') | Should -BeFalse
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ RemovedProjectRules = @('Complexity', 'Verbosity') })).Contains('| Project Rules | `CLM`, `HelpExamples`. Taken out with `Remove-MFProjectRules`, and left out unless asked for by name: `Complexity`, `Verbosity` |') | Should -BeTrue
    }

    It 'Should give the PowerShell the module runs on, and that building it needs 7.6' {
        $block.Contains('| Runs on | PowerShell 5.1 or newer, the manifest''s `PowerShellVersion`. Building and working on it needs PowerShell 7.6 or newer |') | Should -BeTrue
    }

    It 'Should leave out Runs on for a config without a minimum PowerShell version' {
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ MinimumPsVersion = $null })).Contains('| Runs on |') | Should -BeFalse
    }

    It 'Should mention attribution only when it''s on' {
        $block.Contains('names who wrote it') | Should -Be $false
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ ChangelogAttribution = $true })).Contains('names who wrote it') | Should -Be $true
    }

    It 'Should say what is signed only when Build and Release signs' {
        $block.Contains('| Signing |') | Should -BeFalse
        #On its own, the setting for prereleases does nothing
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ SignPrereleases = $true })).Contains('| Signing |') | Should -BeFalse
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ ReleaseBehaviour = 'SimpleSign' })).Contains('| Signing | Build and Release signs each stable release. Prereleases aren''t signed |') | Should -BeTrue
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ ReleaseBehaviour = 'SimpleSign'; SignPrereleases = $true })).Contains('| Signing | Build and Release signs every release, prereleases too |') | Should -BeTrue
    }

    It 'Should name the branches that can release only when they''re limited, so other projects keep the block they have' {
        $block.Contains('| Releases |') | Should -BeFalse
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ LimitReleasesToBranches = @('main', 'release/*') })).Contains('| Releases | Build and Release releases only from `main`, `release/*`, and stops on any other branch.') | Should -BeTrue
    }

    It 'Should say a stable release goes to PSGallery only when it does, and when only from a public repository' {
        $block.Contains('| PSGallery |') | Should -BeFalse
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ PublishStableToPSGallery = $true })).Contains('| PSGallery | Promote to Stable publishes the stable release to PSGallery, when the repository is public |') | Should -BeTrue
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ PublishStableToPSGallery = $true; AllowPSGalleryPublishForPrivateRepo = $true })).Contains('| PSGallery | Promote to Stable publishes the stable release to PSGallery |') | Should -BeTrue
    }

    It 'Should say the release tag releases on Azure DevOps only when it does' {
        $block.Contains('| Release Handover |') | Should -BeFalse
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ AllowAZDTagRelease = $true })).Contains('| Release Handover | On Azure DevOps, the `release` tag releases a pull request when it merges, put down to whoever completed it, as well as a 🚀 reply |') | Should -BeTrue
    }

    It 'Should give the test runners and coverage only once one is set, so other projects keep the block they have' {
        $block.Contains('| Pester runs on |') | Should -BeFalse
        $block.Contains('| Coverage |') | Should -BeFalse
        $set = ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ CheckSettingsSet = $true; CoverageTarget = 85 })
        $set.Contains('| Pester runs on | Linux, with coverage, where a failing test fails the check. Also Windows and macOS, where a failing test fails the check |') | Should -BeTrue
        $set.Contains('| Coverage | At least 85% in total, which fails the check when missed, and 75% in each file, which is a warning |') | Should -BeTrue
    }

    It 'Should say what a setting that''s off means, and leave the additional runners out when there are none' {
        $set = ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ CheckSettingsSet = $true; PesterAdditionalRunners = @(); PesterCoverageTestsMustPass = $false; CoverageMustPass = $false; FileCoverageMustPass = $true; NoFilesWithZeroCoverage = $true; PesterCoverageRunner = 'Windows' })
        $set.Contains('| Pester runs on | Windows, with coverage, where a failing test is a warning |') | Should -BeTrue
        $set.Contains('| Coverage | At least 75% in total, which is a warning when missed, and 75% in each file, which fails the check. A file no test reaches fails the check |') | Should -BeTrue
    }

    It 'Should say lint and Project Rules findings are advisory, unless the settings make them fail, naming those sets' {
        $block.Contains('| Findings |') | Should -BeFalse
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ CheckSettingsSet = $true })).Contains('| Findings | Lint findings are advisory. Project Rules findings are advisory |') | Should -BeTrue
        $set = ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ CheckSettingsSet = $true; LintMustPass = $true; ProjectRulesMustPass = @('SecretsScan','CrossPlatform') })
        $set.Contains('| Findings | Lint findings fail the check. Project Rules findings in `SecretsScan`, `CrossPlatform` fail the check, and the other sets'' are advisory |') | Should -BeTrue
    }

    It 'Should leave out coverage when no runner measures it' {
        $set = ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ CheckSettingsSet = $true; PesterCoverageRunner = 'None' })
        $set.Contains('| Pester runs on | No runner measures coverage. Also Windows and macOS, where a failing test fails the check |') | Should -BeTrue
        $set.Contains('| Coverage |') | Should -BeFalse
    }

    It 'Should give the same block for the same facts, so it only goes out of date when they change' {
        ConvertTo-MFConventionsBlock -Facts (& $factsWith) | Should -BeExactly $block
    }

    It 'Should put a description over several lines on one, so it doesn''t break the table' {
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ Description = "Does X.`r`n  Also Y." })).Contains('| Module | `BlockModule`: Does X. Also Y. |') | Should -BeTrue
    }

    It 'Should keep a | in the description from breaking the table' {
        (ConvertTo-MFConventionsBlock -Facts (& $factsWith @{ Description = 'In | out' })).Contains('In \| out') | Should -Be $true
    }
}
