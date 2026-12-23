#The shape of Invoke-MFPreFlight -AsJson, as JSON Schema. Get-MFVersion -Schema Invoke-MFPreFlight writes it out.
#Raise Version when a field is added, renamed or removed, or changes type. Invoke-MFPreFlight.Tests.ps1 checks the fields match
@{
    Version = 4
    Schema = @{
        '$schema' = 'https://json-schema.org/draft/2020-12/schema'
        title = 'Invoke-MFPreFlight -AsJson'
        description = 'One result for each check, in the order they ran'
        type = 'array'
        items = @{
            type = 'object'
            properties = @{
                Step = @{ enum = 'Snapshot', 'Git', 'ModuleForge', 'Templates', 'Commits', 'Tests', 'Lint', 'ProjectRules', 'Exceptions', 'Audit', 'Build', 'BuildTest', 'NextRelease', 'ReleaseNotes' }
                Status = @{ enum = 'Passed', 'Failed', 'Findings', 'Warning', 'Skipped'; description = 'Failed must be fixed. Findings and Warning are to report, or fix' }
                Duration = @{ type = 'string'; description = 'How long the check took, as hh:mm:ss' }
                Summary = @{ type = 'string' }
                Detail = @{ description = 'What the check found, such as failed tests with their file and line, or the release notes. Its shape depends on the check' }
                Suggestion = @{ type = 'string', 'null'; description = 'What to run or change next, when the check knows, such as Update-MFProjectTemplate. Null where it''s a judgement' }
            }
        }
    }
}
