[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $mockPsScriptRoot = $sourcePath

    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Read-MFProjectConfig.ps1'
        'ConvertTo-MFStartVersion.ps1'
        'Get-MFProjectRoot.ps1'
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateHash.ps1'
        'Get-MFTemplateStatus.ps1'
        'Get-MFTemplateUnreadSetting.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFProjectPlatform.ps1'
        'Get-MFChangeLogPrefix.ps1'
        'Get-MFProjectFacts.ps1'
        'Get-MFCheckSetting.ps1'
        'New-MFProject.ps1'
        'Compare-MFProjectDefault.ps1'
        'ConvertTo-MFConventionsBlock.ps1'
        'Get-MFProjectTemplate.ps1'
        'ConvertTo-MFSemver.ps1'
        'Get-MFGitVersionTag.ps1'
        'Get-MFGitCommit.ps1'
        'ConvertFrom-MFCommitMessage.ps1'
        'Get-MFNextRelease.ps1'
        'ConvertTo-MFJson.ps1'
        'Get-MFDefaultBranch.ps1'
        'Get-MFGitState.ps1'
        'Get-MFIgnoredOutput.ps1'
        'Get-MFCommandPrefix.ps1'
        'Test-MFVersionInRange.ps1'
        'Get-MFDependencyPinStatus.ps1'
        'Get-MFProjectDependencyPath.ps1'
        'Get-MFDependencyStatus.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
        'Get-MFMovedScript.ps1'
        'Get-MFOwnScript.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Get-MFProject'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $newProject = {
        param([string]$Name)
        $root = Join-Path $TestDrive $Name
        $null = New-Item -ItemType Directory -Path (Join-Path $root 'source/functions') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $root '.github/workflows') -Force
        [PSCustomObject]@{ moduleName = 'ProjectModule'; description = 'A project' } | Export-Clixml (Join-Path $root 'moduleForgeConfig.xml')
        $root
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFProject' {
    BeforeAll{
        Mock Get-MFNextRelease { [PSCustomObject]@{ Choice = 'Next Prerelease'; Summary = 'Next Prerelease. No new features or breaking changes since v1.0.0'; LastStable = 'v1.0.0'; Latest = 'v1.0.1-prev002'; Breaking = @(); Features = @() } }
        Mock Get-MFGitVersionTag { [PSCustomObject]@{ Tag = 'v1.0.1-prev002'; Version = [semver]'1.0.1-prev002' }; [PSCustomObject]@{ Tag = 'v1.0.0'; Version = [semver]'1.0.0' } }
        $root = & $newProject 'project'
        $subFolder = Join-Path $root 'source/functions'
        $project = Get-MFProject -ModulePath $subFolder
    }

    It 'Should find the project from a folder inside it' {
        $project.ModulePath | Should -Be $root
        $project.ModuleName | Should -Be 'ProjectModule'
    }

    It 'Should give the project''s facts, with defaults filled in' {
        $project.PreferredPublicFolder | Should -Be 'Functions'
        $project.Platforms | Should -Be @('GitHub')
        @($project.ChangeLogPrefixes).Count | Should -BeGreaterThan 0
    }

    It 'Should give the versions and the next release' {
        $project.LatestRelease | Should -Be 'v1.0.1-prev002'
        $project.LastStableRelease | Should -Be 'v1.0.0'
        $project.NextRelease | Should -BeLike 'Next Prerelease.*'
        $project.NextReleaseDetail.Choice | Should -Be 'Next Prerelease'
        $project.VersionTags.Tag | Should -Be @('v1.0.1-prev002', 'v1.0.0')
    }

    It 'Should give every field as JSON, with versions as text, with -AsJson' {
        $json = Get-MFProject -ModulePath $root -AsJson
        $json | Should -BeOfType [string]
        $read = $json | ConvertFrom-Json
        $read.ModuleName | Should -Be 'ProjectModule'
        $read.NextReleaseDetail.Choice | Should -Be 'Next Prerelease'
        $read.VersionTags[0].Version | Should -Be '1.0.1-prev002'
        @($read.TemplateDetail).Count | Should -Be @($project.TemplateDetail).Count
    }

    It 'Should summarise the templates, pointing to Update-MFProjectTemplate when some are missing' {
        $project.Templates | Should -BeLike '*missing. Update-MFProjectTemplate updates them'
        @($project.TemplateDetail).Count | Should -BeGreaterThan 0
    }

    It 'Should list only the templates that need a look, by their path in the project, as Get-MFProjectTemplate lists them all' {
        $mixed = & $newProject 'mixed'
        #One missing file put in place, so the project has a current one
        $missing = @(Get-MFProjectTemplate -ModulePath $mixed | Where-Object Status -eq 'Missing')[0]
        $null = New-Item -ItemType Directory -Path (Split-Path -Path $missing.FullPath -Parent) -Force
        Copy-Item -LiteralPath $missing.Source -Destination $missing.FullPath
        $all = @(Get-MFProjectTemplate -ModulePath $mixed)
        $all.Status | Should -Contain 'Current'
        $all.Status | Should -Contain 'NotEnabled'
        $needLook = @($all | Where-Object { $_.Status -notin 'Current', 'NotEnabled' })

        $mixedProject = Get-MFProject -ModulePath $mixed
        @($mixedProject.TemplateDetail).Count | Should -Be $needLook.Count
        $mixedProject.TemplateDetail.Status | Should -Not -Contain 'Current'
        $mixedProject.TemplateDetail.Status | Should -Not -Contain 'NotEnabled'
        $mixedProject.Templates | Should -BeLike '1 current, *'
        $mixedProject.TemplateDetail[0].PSObject.Properties.Name | Should -Be @('Path', 'Status', 'Version', 'Platform', 'Kind', 'Name', 'Note')
        $json = Get-MFProject -ModulePath $mixed -AsJson
        $json.Contains($missing.FullPath.Replace('\', '\\')) | Should -BeFalse -Because 'the JSON gives paths in the project, not where it is on this machine'
        $json.Contains($missing.Path) | Should -BeFalse -Because 'a current file is only counted'
    }

    It 'Should count .example files left from an earlier ModuleForge, pointing to Get-MFProjectTemplate' {
        $leftovers = & $newProject 'leftovers'
        Set-Content -LiteralPath (Join-Path $leftovers '.github/workflows/buildTest.yml.example') -Value 'name: old build test'
        $withLeftover = Get-MFProject -ModulePath $leftovers
        $withLeftover.Templates | Should -BeLike '*, 1 left from an earlier ModuleForge. Update-MFProjectTemplate updates them. Get-MFProjectTemplate says what to do with each one left'
        @($withLeftover.TemplateDetail.Where({ $_.Status -eq 'Leftover' })).Count | Should -Be 1
    }

    It 'Should still give the facts when git can''t read the history' {
        Mock Get-MFNextRelease { throw 'fatal: not a git repository' }
        $noGit = Get-MFProject -ModulePath (& $newProject 'noGit')
        $noGit.ModuleName | Should -Be 'ProjectModule'
        $noGit.NextRelease | Should -BeLike "Unknown, as git couldn't read the history*not a git repository*"
        $noGit.LatestRelease | Should -BeNullOrEmpty
        @($noGit.VersionTags).Count | Should -Be 0
    }
}

Describe 'Get-MFProject version tags' {
    BeforeAll{
        Mock Get-MFNextRelease { [PSCustomObject]@{ Choice = 'Next Prerelease'; Summary = 'Next Prerelease'; LastStable = 'v1.0.0'; Latest = 'v1.1.0-prev002'; Breaking = @(); Features = @() } }
        Mock Get-MFGitVersionTag { @(
            [PSCustomObject]@{ Tag = 'v1.1.0-prev002'; Version = [semver]'1.1.0-prev002' }
            [PSCustomObject]@{ Tag = 'v1.1.0-prev001'; Version = [semver]'1.1.0-prev001' }
            [PSCustomObject]@{ Tag = 'v1.0.0'; Version = [semver]'1.0.0' }
            [PSCustomObject]@{ Tag = 'v1.0.0-prev001'; Version = [semver]'1.0.0-prev001' }
            [PSCustomObject]@{ Tag = 'v0.9.0'; Version = [semver]'0.9.0' }
        ) }
        $root = & $newProject 'tags'
    }
    It 'Should list only the tags since the last stable release, and that release, saying how many there are in all' {
        $project = Get-MFProject -ModulePath $root
        $project.VersionTags.Tag | Should -Be @('v1.1.0-prev002', 'v1.1.0-prev001', 'v1.0.0')
        $project.VersionTagCount | Should -Be 5
    }
    It 'Should list every tag with -AllTags' {
        (Get-MFProject -ModulePath $root -AllTags).VersionTags.Tag | Should -Be @('v1.1.0-prev002', 'v1.1.0-prev001', 'v1.0.0', 'v1.0.0-prev001', 'v0.9.0')
    }
    It 'Should list every tag when there has been no stable release' {
        Mock Get-MFGitVersionTag { @(
            [PSCustomObject]@{ Tag = 'v0.1.0-prev002'; Version = [semver]'0.1.0-prev002' }
            [PSCustomObject]@{ Tag = 'v0.1.0-prev001'; Version = [semver]'0.1.0-prev001' }
        ) }
        (Get-MFProject -ModulePath $root).VersionTags.Tag | Should -Be @('v0.1.0-prev002', 'v0.1.0-prev001')
    }
}

Describe 'Get-MFProject git state and agent files' {
    BeforeAll{
        Mock Get-MFNextRelease { [PSCustomObject]@{ Choice = 'Next Prerelease'; Summary = 'Next Prerelease'; LastStable = 'v1.0.0'; Latest = 'v1.0.0'; Breaking = @(); Features = @() } }
        Mock Get-MFGitVersionTag { [PSCustomObject]@{ Tag = 'v1.0.0'; Version = [semver]'1.0.0' } }
    }
    It 'Should give the git state' {
        Mock Get-MFGitState { [PSCustomObject]@{ Branch = 'feat/thing'; DefaultBranch = 'main'; OnDefaultBranch = $false; Upstream = $null; Ahead = $null; Behind = $null; Staged = 1; Unstaged = 2; Untracked = 3 } }
        $git = (Get-MFProject -ModulePath (& $newProject 'gitState')).Git
        $git.Branch | Should -Be 'feat/thing'
        $git.Untracked | Should -Be 3
    }
    It 'Should give no git state, and still the rest, for a project that isn''t a repository' {
        Mock Get-MFGitState { throw 'not a git repository' }
        $project = Get-MFProject -ModulePath (& $newProject 'noRepository')
        $project.Git | Should -BeNullOrEmpty
        $project.ModuleName | Should -Be 'ProjectModule'
    }
    It 'Should say when there''s no AGENTS.md or CONVENTIONS.md' {
        $files = (Get-MFProject -ModulePath (& $newProject 'noAgentFiles')).AgentFiles
        $files.AgentsMd | Should -BeFalse
        $files.Conventions | Should -Be 'Missing'
    }
    It 'Should find AGENTS.md, and call a CONVENTIONS.md with no Project facts block the project''s own' {
        $root = & $newProject 'ownFiles'
        Set-Content -LiteralPath (Join-Path $root 'AGENTS.md') -Value '# Agents'
        Set-Content -LiteralPath (Join-Path $root 'CONVENTIONS.md') -Value '# Our conventions'
        $files = (Get-MFProject -ModulePath $root).AgentFiles
        $files.AgentsMd | Should -BeTrue
        $files.Conventions | Should -Be 'Own'
    }
    It 'Should give CONVENTIONS.md''s status as Current or Outdated when its Project facts block is ModuleForge''s' {
        $root = & $newProject 'factsBlock'
        Set-Content -LiteralPath (Join-Path $root 'CONVENTIONS.md') -Value '# Conventions'
        Mock Get-MFProjectTemplate { [PSCustomObject]@{ Path = 'CONVENTIONS.md'; Status = 'Outdated'; Kind = 'Conventions' } }
        (Get-MFProject -ModulePath $root).AgentFiles.Conventions | Should -Be 'Outdated'
    }
    It 'Should give both as JSON' {
        Mock Get-MFGitState { [PSCustomObject]@{ Branch = 'main'; DefaultBranch = 'main'; OnDefaultBranch = $true; Upstream = 'origin/main'; Ahead = 0; Behind = 0; Staged = 0; Unstaged = 0; Untracked = 0 } }
        $read = Get-MFProject -ModulePath (& $newProject 'json') -AsJson | ConvertFrom-Json
        $read.Git.OnDefaultBranch | Should -BeTrue
        $read.AgentFiles.Conventions | Should -Be 'Missing'
        $read.VersionTagCount | Should -Be 1
    }
    It 'Should give the fields its schema gives, which Get-MFVersion -Schema reports' {
        Mock Get-MFGitState { [PSCustomObject]@{ Branch = 'main'; DefaultBranch = 'main'; OnDefaultBranch = $true; Upstream = 'origin/main'; Ahead = 0; Behind = 0; Staged = 0; Unstaged = 0; Untracked = 0 } }
        Mock Get-MFIgnoredOutput { [PSCustomObject]@{ Build = $true; Coverage = $true } }
        $schema = (Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath 'resource/schemas/Get-MFProject.psd1')).Schema
        $root = & $newProject 'schema'
        Set-Content -LiteralPath (Join-Path $root 'BuildDependencies.psd1') -Value "@{ 'MFNotOnThisMachine' = @{ version = '1.0.0'; repository = 'PSGallery' } }"
        $read = Get-MFProject -ModulePath $root -AsJson | ConvertFrom-Json
        $because = 'a change to the output''s fields needs its schema updated, and its Version raised'
        @($read.PSObject.Properties.Name | Sort-Object) | Should -Be @($schema.properties.Keys | Sort-Object) -Because $because
        @($read.Git.PSObject.Properties.Name | Sort-Object) | Should -Be @($schema.properties.Git.properties.Keys | Sort-Object) -Because $because
        @($read.AgentFiles.PSObject.Properties.Name | Sort-Object) | Should -Be @($schema.properties.AgentFiles.properties.Keys | Sort-Object) -Because $because
        @($read.NextReleaseDetail.PSObject.Properties.Name | Sort-Object) | Should -Be @($schema.properties.NextReleaseDetail.properties.Keys | Sort-Object) -Because $because
        foreach($field in 'CommandPrefix', 'ModuleForgePinStatus', 'IgnoredOutputs', 'Repositories')
        {
            @($read.$field.PSObject.Properties.Name | Sort-Object) | Should -Be @($schema.properties.$field.properties.Keys | Sort-Object) -Because $because
        }
        @($read.Repositories.Feeds[0].PSObject.Properties.Name | Sort-Object) | Should -Be @($schema.properties.Repositories.properties.Feeds.items.properties.Keys | Sort-Object) -Because $because
        @($read.Dependencies[0].PSObject.Properties.Name | Sort-Object) | Should -Be @($schema.properties.Dependencies.items.properties.Keys | Sort-Object) -Because $because
    }
}

Describe 'Get-MFProject command prefix, the ModuleForge CI uses, and ignored outputs' {
    BeforeAll{
        Mock Get-MFNextRelease { [PSCustomObject]@{ Choice = 'Next Prerelease'; Summary = 'Next Prerelease'; LastStable = 'v1.0.0'; Latest = 'v1.0.0'; Breaking = @(); Features = @() } }
        Mock Get-MFGitVersionTag { [PSCustomObject]@{ Tag = 'v1.0.0'; Version = [semver]'1.0.0' } }
    }
    It 'Should give the command prefix' {
        $root = & $newProject 'prefix'
        foreach($function in 'Get-ABCReport', 'Set-ABCOwner'){ Set-Content -LiteralPath (Join-Path $root "source/functions/$function.ps1") -Value "function $function {}" }
        $prefix = (Get-MFProject -ModulePath $root).CommandPrefix
        $prefix.Shared | Should -Be 'ABC'
        $prefix.Setting | Should -BeNullOrEmpty
        $prefix.Functions | Should -Be 2
    }
    It 'Should say the ModuleForge CI uses is unknown when not run from the module' {
        $status = (Get-MFProject -ModulePath (& $newProject 'pinStatus')).ModuleForgePinStatus
        $status.Status | Should -Be 'Unknown'
        $status.Loaded | Should -BeNullOrEmpty
    }
    It 'Should give whether git ignores the build outputs' {
        Mock Get-MFIgnoredOutput { [PSCustomObject]@{ Build = $true; Coverage = $false } }
        $ignored = (Get-MFProject -ModulePath (& $newProject 'ignored')).IgnoredOutputs
        $ignored.Build | Should -BeTrue
        $ignored.Coverage | Should -BeFalse
    }
    It 'Should give the Default policy, with PSGallery and MAR, for a project with no BuildRepositories.psd1' {
        $repositories = (Get-MFProject -ModulePath (& $newProject 'noRepositories')).Repositories
        $repositories.Policy | Should -Be 'Default'
        $repositories.Declared | Should -BeFalse
        $repositories.Feeds.Name | Should -Be @('MAR', 'PSGallery')
        $repositories.Problems | Should -HaveCount 0
    }
    It 'Should give the policy, the feeds and what breaks the policy from the project''s files' {
        $root = & $newProject 'repositories'
        Set-Content -LiteralPath (Join-Path $root 'BuildRepositories.psd1') -Value "@{ Policy = 'Strict'; Feeds = @( @{ Name = 'Vetted'; Uri = 'https://registry.example.org'; Type = 'ContainerRegistry' } ) }"
        Set-Content -LiteralPath (Join-Path $root 'BuildDependencies.psd1') -Value "@{ 'ModuleForge' = @{ version = '1.6.0'; repository = 'PSGallery' }; 'ImportExcel' = @{ version = '7.8.10'; repository = 'PSGallery' } }"
        $repositories = (Get-MFProject -ModulePath $root).Repositories
        $repositories.Policy | Should -Be 'Strict'
        $repositories.Declared | Should -BeTrue
        $repositories.Feeds.Name | Should -Be @('Vetted', 'MAR', 'PSGallery')
        ($repositories.Feeds | Where-Object Name -eq 'PSGallery').UsedFor | Should -Be 'BuildTools'
        $repositories.Problems | Should -HaveCount 1
        $repositories.Problems[0] | Should -BeLike 'ImportExcel in BuildDependencies.psd1 comes from PSGallery*'
    }
    It 'Should give no dependencies for a project with no BuildDependencies.psd1' {
        (Get-MFProject -ModulePath (& $newProject 'noDependencies')).Dependencies | Should -HaveCount 0
    }
    It 'Should say which dependencies this machine has, counting the folder Install-MFProjectDependency saves to' {
        $root = & $newProject 'dependencies'
        $saved = Join-Path $TestDrive 'savedDependencies'
        foreach($version in '1.2.0', '3.0.0')
        {
            $folder = Join-Path $saved "MFSavedOnly/$version"
            $null = New-Item -ItemType Directory -Path $folder -Force
            Set-Content -LiteralPath (Join-Path $folder 'MFSavedOnly.psd1') -Value "@{ ModuleVersion = '$version' }"
        }
        Mock Get-MFProjectDependencyPath { $saved }
        Set-Content -LiteralPath (Join-Path $root 'BuildDependencies.psd1') -Value "@{ 'MFSavedOnly' = @{ version = '[1.0.0, 2.0.0)'; repository = 'PSGallery' }; 'MFNotOnThisMachine' = @{ version = '1.0.0'; repository = 'PSGallery' } }"
        $dependencies = (Get-MFProject -ModulePath $root).Dependencies
        $dependencies.Name | Should -Be @('MFNotOnThisMachine', 'MFSavedOnly')
        $dependencies[0].Status | Should -Be 'Missing'
        $dependencies[0].Installed | Should -BeNullOrEmpty
        $dependencies[1].Status | Should -Be 'Installed'
        $dependencies[1].Installed | Should -Be '1.2.0'
        $dependencies[1].Version | Should -Be '[1.0.0, 2.0.0)'
        $dependencies[1].BuildTool | Should -BeFalse
    }
    It 'Should audit the source only with -Audit' {
        $root = & $newProject 'audit'
        Set-Content -LiteralPath (Join-Path $root 'source/functions/Get-ABCReport.ps1') -Value 'function Get-ABCReport {}'
        Set-Content -LiteralPath (Join-Path $root 'source/functions/Get-ABCReport.txt') -Value 'notes'
        (Get-MFProject -ModulePath $root).Audit | Should -BeNullOrEmpty
        $audit = (Get-MFProject -ModulePath $root -Audit).Audit
        $audit.Name | Should -Be @('LeftOut', 'Untested', 'Uncalled', 'Undefined', 'Clash', 'TestSize', 'Similar')
        ($audit | Where-Object Name -eq 'LeftOut').Findings.Path | Should -Be 'source/functions/Get-ABCReport.txt'
        ($audit | Where-Object Name -eq 'Untested').Findings.Name | Should -Be 'Get-ABCReport'
        ($audit | Where-Object Name -eq 'Uncalled').Status | Should -Be 'Clean'
    }
    It 'Should give the audit''s fields its schema gives, as JSON' {
        Mock Get-MFIgnoredOutput { [PSCustomObject]@{ Build = $true; Coverage = $true } }
        $root = & $newProject 'auditJson'
        Set-Content -LiteralPath (Join-Path $root 'source/functions/Get-ABCReport.ps1') -Value 'function Get-ABCReport {}'
        $schema = (Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath 'resource/schemas/Get-MFProject.psd1')).Schema.properties.Audit
        $read = Get-MFProject -ModulePath $root -Audit -AsJson | ConvertFrom-Json
        @($read.Audit[0].PSObject.Properties.Name | Sort-Object) | Should -Be @($schema.items.properties.Keys | Sort-Object)
        $untested = $read.Audit | Where-Object Name -eq 'Untested'
        @($untested.Findings[0].PSObject.Properties.Name | Sort-Object) | Should -Be @($schema.items.properties.Findings.items.properties.Keys | Sort-Object)
    }
    It 'Should list the settings that check less than a new project''s, for one from before they were there' {
        $old = & $newProject 'olderDefaults'
        $differences = (Get-MFProject -ModulePath $old).DefaultDifferences
        $differences.Setting | Should -Be @('CoverageMustPass', 'FileCoverageMustPass', 'LimitReleasesToBranches')
        @($differences.Chosen | Sort-Object -Unique) | Should -Be @($false)
    }

    It 'Should give no ignored outputs, and still the rest, for a project that isn''t a repository' {
        Mock Get-MFIgnoredOutput { throw 'not in a git repository' }
        $project = Get-MFProject -ModulePath (& $newProject 'notIgnored')
        $project.IgnoredOutputs | Should -BeNullOrEmpty
        $project.ModuleName | Should -Be 'ProjectModule'
    }
}