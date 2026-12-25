function Get-MFSearchWord
{

    <#
        .SYNOPSIS
            Split text into the words to compare it by, without common ones, plurals or verb endings.

        .DESCRIPTION
            Splits names too, so Get-ThingName is three words, and gives each word in lower case, as often as it's there.
            Words under three letters are left out, unless -ForSearch is used.

        .EXAMPLE
            Get-MFSearchWord -Text 'Reads the lines of a report', 'Get-ReportLine'

            #### DESCRIPTION
            Gives read, lin, report, get, report and line.

        .EXAMPLE
            Get-MFSearchWord -Text 'Find a page by its id' -ForSearch

            #### DESCRIPTION
            Gives find, pag and id. Pages gives pag too, so either finds the other.

        .OUTPUTS
            [string] - each word

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The text to split. Empty text has no words
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]]$Text,
        #Split it for searching. Keeps words of two letters, such as id, with digits, such as sha256, and in any alphabet, and
        #gives line, lines and lined as one word. Without it, terms are read as -Name's similarity scores were tuned on
        [Parameter()]
        [switch]$ForSearch
    )
    begin{
        #Words that say nothing about what a function does. Ones every function in the module has count for little anyway
        $commonWords = [Collections.Generic.HashSet[string]]::new([string[]]@('the','and','for','from','with','that','this','its','one','are','was','any','each','into','not','has','been','have','there','what','when','which','under','your','out','all','but','how','were','they','them','than','then','new','isn','aren','can','given'))
        $pattern = '[A-Za-z]{3,}'
        if($ForSearch)
        {
            $pattern = '\p{L}[\p{L}\p{N}]+'
            #The short ones, and those people ask questions with
            $commonWords.UnionWith([string[]]@('an','as','at','be','by','do','if','in','is','it','me','my','no','of','on','or','so','to','up','us','we','am','go','he','ll','re','ve','did','does','some','another','whether','without','would','should','could','will','who','where','while'))
        }
    }
    process{
        Write-Verbose "Splitting $($Text.Count) texts into words"
        foreach($item in $Text)
        {
            $spaced = $item -creplace '([a-z0-9])([A-Z])', '$1 $2'
            #A run of capitals ends where the next word starts, so PSGallery is ps and gallery
            if($ForSearch){ $spaced = $spaced -creplace '([A-Z]+)([A-Z][a-z])', '$1 $2' }
            foreach($match in [regex]::Matches($spaced, $pattern))
            {
                $word = $match.Value.ToLowerInvariant()
                if($commonWords.Contains($word)){ continue }
                $word = $word -replace '(ies)$', 'y' -replace '(?<=[a-z]{3})(ing|ed|es|s)$', ''
                #An e left on, and the doubled letter of mapping, would keep a word from matching its other forms
                if($ForSearch){ $word = $word -replace '(?<=[a-z]{3})i$', 'y' -replace '(?<=[a-z]{2})e$', '' -replace '(?<=[a-z]{2})([bdgmnprt])\1$', '$1' }
                $word
            }
        }
    }
}