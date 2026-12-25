#The shape of Find-MFSimilarFunction -AsJson, as JSON Schema. Get-MFVersion -Schema Find-MFSimilarFunction writes it out.
#Raise Version when a field is added, renamed or removed, or changes type. Find-MFSimilarFunction.Tests.ps1 checks the fields match
@{
    Version = 2
    Schema = @{
        '$schema' = 'https://json-schema.org/draft/2020-12/schema'
        title = 'Find-MFSimilarFunction -AsJson'
        description = 'The functions in the module that are like each one named, or that match each description. One for each, always an array'
        type = 'array'
        items = @{ anyOf = @(
            @{
                title = 'With -Name'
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
                        Parameters = @{ type = 'array'; items = @{ type = 'string' }; description = 'Each parameter with its type, and whether it''s mandatory' }
                        CalledBy = @{ type = 'integer'; description = 'How many of the module''s functions call it by name' }
                        Path = @{ type = 'string'; description = 'Its file, from the project root' }
                        Line = @{ type = 'integer'; description = 'The line of the file it starts on' }
                    } } }
                }
            }
            @{
                title = 'With -Text'
                type = 'object'
                properties = @{
                    Text = @{ type = 'string'; description = 'The description searched with' }
                    Searched = @{ type = 'integer'; description = 'How many functions were searched' }
                    Unmatched = @{ type = 'array'; items = @{ type = 'string' }; description = 'The words of it no function''s name or help has. Try others for these' }
                    Hint = @{ type = 'string'; description = 'What to try when nothing was found. Otherwise empty' }
                    Found = @{ type = 'array'; description = 'The functions that match, the best first. Empty when there are none'; items = @{ type = 'object'; properties = @{
                        Text = @{ type = 'string'; description = 'The description searched with' }
                        Function = @{ type = 'string' }
                        Source = @{ enum = 'Public', 'Private' }
                        Matched = @{ type = 'array'; items = @{ type = 'string' }; description = 'The words of the description it has' }
                        Summary = @{ type = 'string'; description = 'Its synopsis' }
                        Parameters = @{ type = 'array'; items = @{ type = 'string' }; description = 'Each parameter with its type, and whether it''s mandatory' }
                        CalledBy = @{ type = 'integer'; description = 'How many of the module''s functions call it by name' }
                        Path = @{ type = 'string'; description = 'Its file, from the project root' }
                        Line = @{ type = 'integer'; description = 'The line of the file it starts on' }
                    } } }
                }
            }
        ) }
    }
}