#The shape of Get-MFProjectTemplate -AsJson, as JSON Schema. Get-MFVersion -Schema Get-MFProjectTemplate writes it out.
#Raise Version when a field is added, renamed or removed, or changes type. Get-MFProjectTemplate.Tests.ps1 checks the fields match
@{
    Version = 2
    Schema = @{
        '$schema' = 'https://json-schema.org/draft/2020-12/schema'
        title = 'Get-MFProjectTemplate -AsJson'
        description = 'Each file ModuleForge manages in the project, and whether it''s current'
        type = 'array'
        items = @{
            type = 'object'
            properties = @{
                Path = @{ type = 'string'; description = 'Where it is in the project' }
                Status = @{ type = 'string'; description = 'Such as Current, Outdated, Missing, Customised, Moved, Leftover, Merge or NotEnabled' }
                Version = @{ type = 'string', 'null'; description = 'The ModuleForge release an outdated or customised file came from, when it can tell' }
                Platform = @{ type = 'string', 'null' }
                Kind = @{ type = 'string'; description = 'Such as Workflow, Script or Conventions' }
                Name = @{ type = 'string', 'null' }
                FullPath = @{ type = 'string'; description = 'Where it is on this machine' }
                Source = @{ type = 'string', 'null'; description = 'The template it comes from, in the installed ModuleForge' }
                MovedTo = @{ type = 'string', 'null'; description = 'For a Moved script, its new path in the project' }
                Removable = @{ type = 'boolean'; description = 'Whether it''s an unchanged script nothing calls any more, so Update-MFProjectTemplate deletes it' }
                Block = @{ type = 'string', 'null' }
                Note = @{ type = 'string', 'null'; description = 'What to do about it, when there''s something to do' }
            }
        }
    }
}
