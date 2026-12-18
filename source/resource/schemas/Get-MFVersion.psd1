#The shape of Get-MFVersion -AsJson, as JSON Schema. Get-MFVersion -Schema Get-MFVersion writes it out.
#Raise Version when a field is added, renamed or removed, or changes type. Get-MFVersion.Tests.ps1 checks the fields match
@{
    Version = 1
    Schema = @{
        '$schema' = 'https://json-schema.org/draft/2020-12/schema'
        title = 'Get-MFVersion -AsJson'
        description = 'The loaded ModuleForge: its version, what it can do, and the shape of each -AsJson output'
        type = 'object'
        properties = @{
            Name = @{ const = 'ModuleForge' }
            Version = @{ type = 'string', 'null'; description = 'With its prerelease label, such as 1.6.0-prev008. Null when not run from the module' }
            Features = @{ type = 'array'; items = @{ type = 'string' }; description = 'What this ModuleForge can do, such as TestScope.Affected. Check for one rather than a version' }
            OutputSchemas = @{ type = 'object'; additionalProperties = @{ type = 'integer' }; description = 'The version of each command''s -AsJson shape. Get-MFVersion -Schema <command> gives the shape' }
        }
    }
}
