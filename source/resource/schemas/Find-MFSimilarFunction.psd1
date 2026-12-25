#The shape of Find-MFSimilarFunction -AsJson, as JSON Schema. Get-MFVersion -Schema Find-MFSimilarFunction writes it out.
#Raise Version when a field is added, renamed or removed, or changes type. Find-MFSimilarFunction.Tests.ps1 checks the fields match
@{
    Version = 1
    Schema = @{
        '$schema' = 'https://json-schema.org/draft/2020-12/schema'
        title = 'Find-MFSimilarFunction -AsJson'
        description = 'The functions in the module that are like each one named. One for each function named, always an array'
        type = 'array'
        items = @{
            type = 'object'
            properties = @{
                Function = @{ type = 'string'; description = 'The function named' }
                Compared = @{ type = 'integer'; description = 'How many others it was compared with' }
                Threshold = @{ type = 'integer'; description = 'The lowest Similarity listed' }
                Similar = @{ type = 'array'; description = 'The functions at or over the threshold, the most alike first. Empty when there are none'; items = @{ type = 'object'; properties = @{
                    ComparedTo = @{ type = 'string'; description = 'The function named' }
                    Verb = @{ type = 'string' }
                    Function = @{ type = 'string' }
                    Source = @{ enum = 'Public', 'Private' }
                    Similarity = @{ type = 'integer'; description = 'How alike they are, as a percentage' }
                    Shares = @{ type = 'array'; items = @{ type = 'string' }; description = 'What counts for most of it, such as a command, a -Parameter, a .member, a [type] or a word' }
                    Summary = @{ type = 'string'; description = 'Its synopsis' }
                    Path = @{ type = 'string'; description = 'Its file, from the project root' }
                } } }
            }
        }
    }
}