#The shape of Get-MFProject -AsJson, as JSON Schema. Get-MFVersion -Schema Get-MFProject writes it out.
#Raise Version when a field is added, renamed or removed, or changes type. Get-MFProject.Tests.ps1 checks the fields match
@{
    Version = 9
    Schema = @{
        '$schema' = 'https://json-schema.org/draft/2020-12/schema'
        title = 'Get-MFProject -AsJson'
        description = 'Where a ModuleForge project stands: its settings, versions, next release, templates, git state, agent files, command prefix, the ModuleForge CI uses, and ignored outputs'
        type = 'object'
        properties = @{
            ModuleName = @{ type = 'string' }
            Description = @{ type = 'string', 'null' }
            MinimumPsVersion = @{ type = 'string', 'null' }
            ModulePath = @{ type = 'string'; description = 'The project''s root folder on this machine' }
            ExportFolders = @{ type = 'array'; items = @{ type = 'string' }; description = 'The folders under source whose functions are exported' }
            PreferredPublicFolder = @{ type = 'string' }
            PreferredTestFileLocation = @{ type = 'string'; description = 'SideBySide, beside each function, or a tests folder' }
            FunctionPrefix = @{ type = 'string', 'null'; description = 'Written into each function''s name by New-MFFunction, such as ABC in Get-ABCThing. Null for a project without one' }
            Platforms = @{ type = 'array'; items = @{ type = 'string' }; description = 'GitHub, AzureDevOps, or both' }
            OptionalWorkflows = @{ type = 'array'; items = @{ type = 'string' } }
            RuleSets = @{ type = 'array'; items = @{ type = 'string' }; description = 'The Project Rules sets the project has' }
            RemovedProjectRules = @{ type = 'array'; items = @{ type = 'string' }; description = 'The Project Rules sets Remove-MFProjectRules took out, which Add-MFProjectRules leaves out unless -RuleSet names one' }
            ChangeLogPrefixes = @{
                type = 'array'
                description = 'The commit prefixes the project knows, and whether each is listed in the release notes'
                items = @{ type = 'object'; properties = @{
                    Included = @{ type = 'boolean' }; Type = @{ type = 'string' }; Heading = @{ type = 'string' }
                    Example = @{ type = 'string', 'null' }; Prefix = @{ type = 'string' }
                } }
            }
            ChangelogAttribution = @{ type = 'boolean' }
            LimitReleasesToBranches = @{ type = 'array'; items = @{ type = 'string' }; description = 'The branches Build and Release releases from. Empty for any' }
            PublishStableToPSGallery = @{ type = 'boolean' }
            AllowPSGalleryPublishForPrivateRepo = @{ type = 'boolean' }
            AllowAZDTagRelease = @{ type = 'boolean' }
            ReleaseBehaviour = @{ type = 'string'; enum = 'NoSign', 'SimpleSign'; description = 'How Build and Release releases: as built, or signed with a code signing certificate first' }
            SignPrereleases = @{ type = 'boolean'; description = 'Whether prereleases are signed too, where ReleaseBehaviour signs' }
            StageBuilds = @{ type = 'boolean'; description = 'Whether a build replaces the last one in build/ only once it has worked' }
            PesterParallel = @{ type = 'boolean'; description = 'Whether test runs without coverage share the test files between several processes, one for each processor, up to 12' }
            ModuleForgePin = @{ type = 'string', 'null'; description = 'The ModuleForge version range BuildDependencies.psd1 gives CI' }
            ModuleForgePinPrerelease = @{ type = 'boolean' }
            PesterCoverageRunner = @{ type = 'string'; enum = 'Linux', 'Windows', 'None'; description = 'The runner that measures coverage and posts the Pester comment' }
            PesterAdditionalRunners = @{ type = 'array'; items = @{ type = 'string' }; description = 'The other runners the tests run on, without coverage' }
            PesterCoverageTestsMustPass = @{ type = 'boolean' }
            PesterAdditionalMustPass = @{ type = 'boolean' }
            CoverageTarget = @{ type = 'integer'; description = 'The total coverage to aim for, as a percent' }
            CoverageMustPass = @{ type = 'boolean' }
            FileCoverageTarget = @{ type = 'integer'; description = 'The coverage to aim for in each file, as a percent' }
            FileCoverageMustPass = @{ type = 'boolean' }
            NoFilesWithZeroCoverage = @{ type = 'boolean' }
            LintMustPass = @{ type = 'boolean'; description = 'Whether lint findings fail the lint check' }
            ProjectRulesMustPass = @{ type = 'array'; items = @{ type = 'string' }; description = 'The Project Rules sets whose findings fail the check. The rest are advisory' }
            CheckSettingsSet = @{ type = 'boolean'; description = 'Whether any setting for the checks is set: test runners, coverage or findings. When none is, each is what the pipelines did before they existed' }
            LatestRelease = @{ type = 'string', 'null'; description = 'The newest version tag' }
            LastStableRelease = @{ type = 'string', 'null' }
            NextRelease = @{ type = 'string'; description = 'The Release choice the changes need, with why, or Unknown when git can''t read the history' }
            NextReleaseDetail = @{
                type = 'object', 'null'
                properties = @{
                    Choice = @{ type = 'string' }; Summary = @{ type = 'string' }
                    Breaking = @{ type = 'array'; items = @{ type = 'string' } }; Features = @{ type = 'array'; items = @{ type = 'string' } }
                    LastStable = @{ type = 'string', 'null' }; Latest = @{ type = 'string', 'null' }
                }
            }
            VersionTags = @{
                type = 'array'
                description = 'The version tags since the last stable release, and that release, newest first. Every tag with -AllTags'
                items = @{ type = 'object'; properties = @{ Tag = @{ type = 'string' }; Version = @{ type = 'string' } } }
            }
            VersionTagCount = @{ type = 'integer'; description = 'How many version tags there are in all' }
            Templates = @{ type = 'string'; description = 'How many of the files ModuleForge manages are current, outdated, missing or changed' }
            TemplateDetail = @{
                type = 'array'
                description = 'Each managed file that isn''t current'
                items = @{ type = 'object'; properties = @{
                    Path = @{ type = 'string' }; Status = @{ type = 'string' }; Version = @{ type = 'string', 'null' }; Platform = @{ type = 'string', 'null' }
                    Kind = @{ type = 'string' }; Name = @{ type = 'string', 'null' }; Note = @{ type = 'string', 'null' }
                } }
            }
            Git = @{
                type = 'object', 'null'
                description = 'The git state, or null when the project isn''t a repository. Ahead and Behind are as of the last fetch'
                properties = @{
                    Branch = @{ type = 'string', 'null'; description = 'Null when HEAD is detached' }
                    DefaultBranch = @{ type = 'string', 'null' }; OnDefaultBranch = @{ type = 'boolean' }; Upstream = @{ type = 'string', 'null' }
                    Ahead = @{ type = 'integer', 'null' }; Behind = @{ type = 'integer', 'null' }
                    Staged = @{ type = 'integer' }; Unstaged = @{ type = 'integer' }; Untracked = @{ type = 'integer' }
                }
            }
            AgentFiles = @{
                type = 'object'
                properties = @{
                    AgentsMd = @{ type = 'boolean'; description = 'Whether AGENTS.md is at the project''s root' }
                    Conventions = @{ enum = 'Current', 'Outdated', 'Own', 'Missing'; description = 'CONVENTIONS.md: Current or Outdated with ModuleForge''s Project facts block, Own without one' }
                }
            }
            CommandPrefix = @{
                type = 'object'
                properties = @{
                    Prefix = @{ type = 'string', 'null'; description = 'The prefix callers see, such as ABC in Get-ABCThing. Null without one' }
                    Kind = @{ enum = 'Static', 'Dynamic', $null; description = 'Static is written into each function''s name, by FunctionPrefix or by hand. Dynamic is added at import, by DefaultCommandPrefix, so never written into a name' }
                    Setting = @{ type = 'string', 'null'; description = 'DefaultCommandPrefix from the settings, which the manifest adds to every exported name when the module is imported' }
                    Shared = @{ type = 'string', 'null'; description = 'The capitals every exported function''s noun starts with, written into the names, such as MF in Get-MFProject. Null with fewer than two exported functions, or none shared' }
                    Functions = @{ type = 'integer'; description = 'How many exported functions there are' }
                }
            }
            ModuleForgePinStatus = @{
                type = 'object'
                description = 'Whether CI builds with the ModuleForge running this, from BuildDependencies.psd1''s pin. PSGallery isn''t asked'
                properties = @{
                    Loaded = @{ type = 'string', 'null'; description = 'The ModuleForge running this, with its prerelease label. Null when not run from the module' }
                    Status = @{ enum = 'Passed', 'Warning', 'Unknown' }
                    Summary = @{ type = 'string' }
                }
            }
            DefaultDifferences = @{
                type = 'array'
                description = 'Each setting that checks less than a new project''s defaults do. An upgrade never changes a project''s settings. Empty for a new project'
                items = @{ type = 'object'; properties = @{
                    Setting = @{ type = 'string' }
                    Value = @{ description = 'What the project has, or what the setting means when it isn''t saved' }
                    NewProjectDefault = @{ description = 'What New-MFProject gives a new project' }
                    Chosen = @{ type = 'boolean'; description = 'Whether the project has saved the setting. When false, nobody has chosen it' }
                    Change = @{ type = 'string'; description = 'The Update-MFProject call that gives it the new project''s default' }
                } }
            }
            Audit = @{
                type = 'array', 'null'
                description = 'With -Audit, each check of scripts/Invoke-MFModuleAudit.ps1, with its findings. Null without -Audit'
                items = @{ type = 'object'; properties = @{
                    Name = @{ enum = 'LeftOut', 'Untested', 'Uncalled', 'Undefined', 'Clash', 'TestSize', 'Similar'; description = 'LeftOut: files the build leaves out. Untested: files with no test. Uncalled: private functions nothing calls. Undefined: commands the code calls that nothing provides. Clash: names that mean two things, such as a function defined twice. TestSize: tests at least 5 times as long as the code they test, as a hint. Similar: code repeated across functions, as a hint' }
                    Status = @{ enum = 'Clean', 'Findings', 'Hints'; description = 'Hints only for TestSize and Similar, which never give findings' }
                    Note = @{ type = 'string', 'null'; description = 'What to do about the findings. Only Similar has one' }
                    Justified = @{ type = 'array'; description = 'What''s so on purpose, by a suppression in the code, with its reason: repeated code, by MFAuditSimilar, and a function that replaces one of PowerShell''s commands, by MFAuditClash. Empty for the other checks'; items = @{ type = 'object'; properties = @{
                        Path = @{ type = 'string'; description = 'From the project root' }
                        Name = @{ type = 'string'; description = 'The functions' }
                        Reason = @{ type = 'string' }
                    } } }
                    Findings = @{ type = 'array'; items = @{ type = 'object'; properties = @{
                        Path = @{ type = 'string'; description = 'From the project root' }
                        Name = @{ type = 'string'; description = 'The file or function' }
                        Reason = @{ type = 'string' }
                    } } }
                } }
            }
            Repositories = @{
                type = 'object'
                description = 'The repository policy, the repositories a build may take modules from, and whether BuildRepositories.psd1 and BuildDependencies.psd1 keep to the policy''s rules'
                properties = @{
                    Policy = @{ enum = 'Default', 'Strict'; description = 'Default: everything may come from PSGallery. Strict: only the build tools may. SemiStrict, its name in ModuleForge 1.6, reads as Strict' }
                    Declared = @{ type = 'boolean'; description = 'Whether the project has a BuildRepositories.psd1. Without one the policy is Default, with no feeds of its own' }
                    Feeds = @{ type = 'array'; description = 'PSGallery, MAR and each feed BuildRepositories.psd1 declares, by priority, where lower wins'; items = @{ type = 'object'; properties = @{
                        Name = @{ type = 'string'; description = 'The repository name BuildDependencies.psd1 refers to' }
                        Uri = @{ type = 'string' }
                        Type = @{ enum = 'NuGet', 'ContainerRegistry' }
                        Priority = @{ type = 'integer' }
                        Kind = @{ enum = 'PSGallery', 'MAR', 'Declared' }
                        UsedFor = @{ enum = 'Everything', 'BuildTools'; description = 'What the policy lets a build take from it' }
                        Token = @{ type = 'string', 'null'; description = 'The name of the secret that holds its token, MF_FEED_TOKEN_1 to MF_FEED_TOKEN_5, never the token. Null when it needs no sign-in' }
                        Expires = @{ type = 'string', 'null'; description = 'The last day it can be used, as yyyy-MM-dd. Null when it has none' }
                    } } }
                    Problems = @{ type = 'array'; items = @{ type = 'string' }; description = 'Each rule the two files break, naming the feed or the dependency. A build fails on any' }
                    Warnings = @{ type = 'array'; items = @{ type = 'string' }; description = 'Such as a dependency that names no repository under the Default policy, or a feed that expires soon' }
                }
            }
            Dependencies = @{
                type = 'array'
                description = 'Each module BuildDependencies.psd1 lists, and whether this machine has it at a version its pin allows, on PSModulePath or where Install-MFProjectDependency saves this project''s'
                items = @{ type = 'object'; properties = @{
                    Name = @{ type = 'string' }
                    Version = @{ type = 'string', 'null'; description = 'The pin: a version or a NuGet range. Null when the entry pins none' }
                    Prerelease = @{ type = 'boolean'; description = 'Whether the entry has prerelease = ''true'', so a range allows prereleases' }
                    Repository = @{ type = 'string', 'null'; description = 'The repository the entry names. Null when it names none' }
                    Feed = @{ enum = 'PSGallery', 'MAR', 'Declared', 'Undeclared', 'Unnamed'; description = 'What that repository is: PSGallery, MAR, a feed BuildRepositories.psd1 declares, one it doesn''t, or none named' }
                    BuildTool = @{ type = 'boolean'; description = 'Whether it builds or tests the project, such as Pester, not something the module depends on' }
                    Status = @{ enum = 'Installed', 'OutsideRange', 'Missing', 'Unknown'; description = 'Installed: a version the pin allows is there. OutsideRange: it is there, at no version the pin allows. Missing: it isn''t there. Unknown: the pin can''t be read' }
                    Installed = @{ type = 'string', 'null'; description = 'The newest version there that the pin allows, or the newest of any when none is allowed. Null when Missing' }
                } }
            }
            IgnoredOutputs = @{
                type = 'object', 'null'
                description = 'Whether git ignores what builds and test runs write at the project''s root. Null when the project isn''t a repository'
                properties = @{
                    Build = @{ type = 'boolean'; description = 'build/' }
                    Coverage = @{ type = 'boolean'; description = 'coverage.xml' }
                }
            }
        }
    }
}
