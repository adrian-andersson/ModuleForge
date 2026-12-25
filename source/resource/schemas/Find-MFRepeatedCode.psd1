#The shape of Find-MFRepeatedCode -AsJson, as JSON Schema. Get-MFVersion -Schema Find-MFRepeatedCode writes it out.
#Raise Version when a field is added, renamed or removed, or changes type. Find-MFRepeatedCode.Tests.ps1 checks the fields match
@{
    Version = 1
    Schema = @{
        '$schema' = 'https://json-schema.org/draft/2020-12/schema'
        title = 'Find-MFRepeatedCode -AsJson'
        description = 'The blocks of code in each function named that are repeated, in it or elsewhere in the module. One for each function named, always an array'
        type = 'array'
        items = @{
            type = 'object'
            properties = @{
                Function = @{ type = 'string'; description = 'The function named' }
                Searched = @{ type = 'integer'; description = 'How many functions were read' }
                Found = @{ type = 'integer'; description = 'How many blocks are repeated. More than Repeats has when -First left some out' }
                Repeats = @{ type = 'array'; description = 'The blocks, the one that would save the most code first. Empty when there are none'; items = @{ type = 'object'; properties = @{
                    Function = @{ type = 'string'; description = 'The function named' }
                    Line = @{ type = 'integer'; description = 'The line of its file the block starts on' }
                    EndLine = @{ type = 'integer'; description = 'The line it ends on' }
                    Times = @{ type = 'integer'; description = 'How many places it''s in, this one included' }
                    Also = @{ type = 'array'; items = @{ type = 'string' }; description = 'The other functions it''s in. Empty when it''s only repeated in this one' }
                    Needs = @{ type = 'array'; items = @{ type = 'string' }; description = 'The variables it reads that are set outside it: the parameters of a function it''s moved to' }
                    Gives = @{ type = 'array'; items = @{ type = 'string' }; description = 'The variables it sets that the rest of the function reads: what a function it''s moved to returns' }
                    Code = @{ type = 'string'; description = 'Its first line' }
                    Places = @{ type = 'array'; description = 'Everywhere it is, those in the function named first'; items = @{ type = 'object'; properties = @{
                        Function = @{ type = 'string' }
                        Source = @{ enum = 'Public', 'Private' }
                        Path = @{ type = 'string'; description = 'The function''s file, from the project root' }
                        Line = @{ type = 'integer' }
                        EndLine = @{ type = 'integer' }
                    } } }
                } } }
            }
        }
    }
}