#The shape of Test-MFCommitMessage -AsJson, as JSON Schema. Get-MFVersion -Schema Test-MFCommitMessage writes it out.
#Raise Version when a field is added, renamed or removed, or changes type. Test-MFCommitMessage.Tests.ps1 checks the fields match
@{
    Version = 1
    Schema = @{
        '$schema' = 'https://json-schema.org/draft/2020-12/schema'
        title = 'Test-MFCommitMessage -AsJson'
        description = 'How the release notes read each commit message: whether they list it, and under which heading. One for each message or commit, always an array'
        type = 'array'
        items = @{
            type = 'object'
            properties = @{
                Valid = @{ type = 'boolean'; description = 'False only for a mistake: no prefix, or one the project doesn''t know' }
                Subject = @{ type = 'string' }
                Outcome = @{ enum = 'Listed', 'Breaking', 'LeftOut', 'Skipped', 'NoPrefix', 'UnknownPrefix' }
                Heading = @{ type = 'string', 'null'; description = 'The release notes heading it''s listed under' }
                Prefix = @{ type = 'string', 'null' }
                Scope = @{ type = 'string', 'null' }
                Breaking = @{ type = 'boolean' }
                Reason = @{ type = 'string' }
                Suggestion = @{ type = 'string', 'null'; description = 'A subject to use instead, such as with the prefix meant, or feat for a fix to a function no release has had' }
                Notes = @{ type = 'array'; items = @{ type = 'string' }; description = 'Things to consider that don''t make it invalid, such as a subject over 120 characters' }
                Commit = @{ type = 'string', 'null'; description = 'The commit''s short hash, with -Range' }
            }
        }
    }
}
