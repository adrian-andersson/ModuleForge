#The shape of Get-MFProject -AsJson, as JSON Schema. Get-MFVersion -Schema Get-MFProject writes it out.
#Raise Version when a field is added, renamed or removed, or changes type. Get-MFProject.Tests.ps1 checks the fields match
@{
    Version = 1
    Schema = @{
        '$schema' = 'https://json-schema.org/draft/2020-12/schema'
        title = 'Get-MFProject -AsJson'
        description = 'Where a ModuleForge project stands: its settings, versions, next release, templates, git state and agent files'
        type = 'object'
        properties = @{
            ModuleName = @{ type = 'string' }
            Description = @{ type = 'string', 'null' }
            MinimumPsVersion = @{ type = 'string', 'null' }
            ModulePath = @{ type = 'string'; description = 'The project''s root folder on this machine' }
            ExportFolders = @{ type = 'array'; items = @{ type = 'string' }; description = 'The folders under source whose functions are exported' }
            PreferredPublicFolder = @{ type = 'string' }
            PreferredTestFileLocation = @{ type = 'string'; description = 'SideBySide, beside each function, or a tests folder' }
            Platforms = @{ type = 'array'; items = @{ type = 'string' }; description = 'GitHub, AzureDevOps, or both' }
            OptionalWorkflows = @{ type = 'array'; items = @{ type = 'string' } }
            RuleSets = @{ type = 'array'; items = @{ type = 'string' }; description = 'The Project Rules sets the project has' }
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
            ModuleForgePin = @{ type = 'string', 'null'; description = 'The ModuleForge version range BuildDependencies.psd1 gives CI' }
            ModuleForgePinPrerelease = @{ type = 'boolean' }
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
        }
    }
}
