function ConvertTo-MFCommentText
{
    <#
        .SYNOPSIS
            Makes a value safe to write inside a block comment, so it can't end the comment and become code.

        .DESCRIPTION
            Build-MFProject writes values it doesn't choose into the built module's header comment, such as the branch a
            CI run built from. A block comment ends at the first closing mark, a hash followed by a greater-than sign,
            wherever it is, and git allows a branch name that holds one. Everything after it would then be code in the
            module, run on import.

            This puts a space between the two characters, so they no longer end a comment, and turns line breaks into
            spaces, so a value stays on its own line of the header. The value still reads as it was. Nothing else in a
            comment is special: comments don't nest, so an opening mark inside one changes nothing.

            The manifest keeps the value exactly, as Format-MFManifestBlock writes it as an escaped string.

            This help never writes the closing mark itself, as it would end this comment too.

        .EXAMPLE
            ConvertTo-MFCommentText -Text 'feature/login'

            #### DESCRIPTION
            An ordinary value comes back as it was.

            #### OUTPUT
            feature/login

        .EXAMPLE
            ConvertTo-MFCommentText -Text $env:GITHUB_REF_NAME

            #### DESCRIPTION
            A branch name from the CI run, with any closing mark in it split by a space, so the header it's written
            into stays one comment.

        .OUTPUTS
            [string] - The text, on one line, with no closing mark in it

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The value to write into a comment. Anything is turned into text first, and nothing gives an empty string
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [object]$Text
    )
    process{
        $close = '#' + '>'
        #Line breaks first, so a hash at the end of one line and a greater-than sign at the start of the next can't meet afterwards
        $single = "$Text" -replace '[\r\n\u0085\u2028\u2029]+', ' '
        #One pass is enough: the space it adds can't make another closing mark
        $single.Replace($close, '# >')
    }
}
