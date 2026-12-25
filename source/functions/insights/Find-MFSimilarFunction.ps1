function Find-MFSimilarFunction
{

    <#
        .SYNOPSIS
            Find the functions in the module that do something like the one named or described, so a new one doesn't repeat what's there.

        .DESCRIPTION
            Use -Text before writing a function, to see whether the module already has one. Use -Name once it's written,
            before committing it, to see whether it repeats another.

            -Text takes what the function should do, in plain words, and returns those whose names and help match it best,
            the best first. Words that few functions have count for more. It matches words, not meaning, so a function that
            describes the job another way is missed, and finding nothing doesn't mean there's nothing there. Search with two
            or three wordings, which -Text takes together, and read what each finds. Matched has the words each function
            was found by: one that only has a common word, such as file, is rarely what you're after.

            -Name compares a function with every other in the project's source: the commands each calls, their parameters, the
            members and types they use, the words in their strings, and their names and help. What few functions have counts
            for more than what most have. Variable names don't count.

            With -Name, only functions at or over -Threshold are returned, the most alike first. A function that calls the one named, or
            is called by it, is left out, as the two already share that code.

            It's a place to look, not a verdict. Two functions can score well for working on the same thing in different
            ways, such as an Export- and its Import-, and a rewrite that shares neither commands nor words scores low. Read
            the function it names, then either call it, move what they share into a private function, give one of them an
            extra parameter to do both, or keep both. For code that's copied, rather than alike, see the Similar check of
            Get-MFProject -Audit.

            Both give each function's parameters, and how many of the module's functions call it, so you can tell whether to
            call it without opening its file. CalledBy counts only calls that name the function, so 0 doesn't mean it's unused.

            Reads the source without running it, so it works before a build, and on files git doesn't have yet. Files the
            build leaves out aren't compared.

        .EXAMPLE
            Find-MFSimilarFunction -Text 'turn a title into a safe file name'

            #### DESCRIPTION
            Lists the functions whose names and help match the description best.

            #### OUTPUT
            Function             Source  CalledBy Summary
            --------             ------  -------- -------
            ConvertTo-ABCSlug    Private        6 Turn a title into a name that's safe for a file
            Get-ABCArticleTitle  Public         2 Read the title of an article from its file

        .EXAMPLE
            Find-MFSimilarFunction -Text 'mask credentials', 'remove passwords from text', 'redact secrets' -AsJson

            #### DESCRIPTION
            Searches with three wordings, and returns one JSON array with a result for each, for a script or an AI assistant
            to read. Unmatched has the words no function has, so try others for those.

        .EXAMPLE
            Find-MFSimilarFunction -Name Import-ABCWorkbook

            #### DESCRIPTION
            Lists the functions at least 25% like Import-ABCWorkbook.

            #### OUTPUT
            Verb   Function           Source Similarity
            ----   --------           ------ ----------
            Export Export-ABCWorkbook Public         75

        .EXAMPLE
            Find-MFSimilarFunction -Name Import-ABCWorkbook | Format-List -Property *

            #### DESCRIPTION
            Shows the rest too: what the two share, the other function's synopsis and parameters, how many functions call it,
            and its file and line.

        .EXAMPLE
            'Get-ABCThing', 'Set-ABCThing' | Find-MFSimilarFunction -Threshold 40 -AsJson

            #### DESCRIPTION
            Compares two functions, and returns one JSON array with a result for each, for a script or an AI assistant to
            read. Similar is empty for a function with nothing like it.

        .OUTPUTS
            [PSCustomObject] - for each function found, Function, Source (Public or Private), Summary, its synopsis,
            Parameters, one line each, CalledBy, how many of the module's functions call it, Path and Line. With -Name, also
            ComparedTo, the one named, Verb, Similarity, a percentage, and Shares, what counts for most of it. With -Text,
            also Text, the search, and Matched, the words of it the function has
            [string] - with -AsJson, an array with one result for each name or search. With -Name, Function, Compared, how
            many it was compared with, Threshold and Similar, the functions found. With -Text, Text, Searched, how many
            functions were searched, Unmatched, the words no function has, Hint, what to try when nothing was found, and
            Found, the functions

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(DefaultParameterSetName = 'Name')]
    [OutputType([PSCustomObject], [string])]
    PARAM(
        #The function to compare with the rest of the module's, public or private
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ParameterSetName = 'Name')]
        [ValidateNotNullOrEmpty()]
        [string[]]$Name,
        #What a function should do, in plain words, to find the ones that may do it already. Give several wordings of the same job to search with each
        [Parameter(Mandatory, ParameterSetName = 'Text')]
        [ValidateNotNullOrEmpty()]
        [string[]]$Text,
        #How alike a function has to be to be returned, as a percentage. Lower finds more, and more that isn't worth reading
        [Parameter(ParameterSetName = 'Name')]
        [ValidateRange(1, 100)]
        [int]$Threshold = 25,
        #The most functions to return for each name or search
        [Parameter()]
        [ValidateRange(1, 100)]
        [int]$First = 5,
        #Where to look for the project. The current folder by default
        [Parameter()]
        [string]$ModulePath = $(Get-Location).Path,
        #Return one JSON array, for a script or an AI assistant to read
        [Parameter()]
        [switch]$AsJson,
        #Name of the ModuleForge config file
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        $root = Get-MFProjectRoot -ModulePath $ModulePath -ConfigFile $ConfigFile -ErrorAction Stop
        $sourceFolder = Join-Path -Path $root -ChildPath 'source'
        $folders = [ordered]@{ functions = 'Public'; public = 'Public'; private = 'Private' }
        $functions = @(foreach($folder in $folders.Keys)
        {
            $path = Join-Path -Path $sourceFolder -ChildPath $folder
            if(!(Test-Path -LiteralPath $path)){ continue }
            Get-MFFolderItems -Path $path -PSScriptsOnly | ForEach-Object { Get-MFFunctionTerm -Path $_.Path -Source $folders[$folder] }
        })
        write-verbose "Read $($functions.Count) functions under $sourceFolder"
        $results = [Collections.Generic.List[object]]::new()
        #What helps decide whether to call a function, without opening its file
        $describe = {
            param($Function)
            [ordered]@{
                Summary = $Function.Summary
                Parameters = $Function.Parameters
                CalledBy = $functions.Where({ $_.Name -ne $Function.Name -and $_.Calls.Contains($Function.Name) }).Count
                Path = [IO.Path]::GetRelativePath($root, $Function.Path).Replace('\', '/')
                Line = $Function.Line
            }
        }
        #Shows only these fields by default, so a result fits in a table
        $showAsTable = {
            param($Result, [string[]]$Property)
            $Result.PSObject.Members.Add([Management.Automation.PSMemberSet]::new('PSStandardMembers', [Management.Automation.PSMemberInfo[]]@([Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', $Property))))
            $Result
        }
    }
    process{
        foreach($item in $Text)
        {
            $search = Measure-MFFunctionMatch -Text $item -Function $functions
            $found = @($search.Matches | Select-Object -First $First | ForEach-Object {
                [PSCustomObject]([ordered]@{ Text = $item; Function = $_.Function.Name; Source = $_.Function.Source; Matched = $_.Matched } + (& $describe $_.Function))
            })
            $hint = ''
            if(!$search.Words){ $hint = 'Every word in it is too short or too common to search for. Say what the function does, and to what' }
            elseif(!$found){ $hint = "No function's name or help has these words, which doesn't mean nothing does the job. Try other words for it" }
            if($AsJson)
            {
                $results.Add([PSCustomObject][ordered]@{ Text = $item; Searched = $functions.Count; Unmatched = $search.Unmatched; Hint = $hint; Found = $found })
                continue
            }
            if($hint){ Write-Warning "Nothing found for '$item'. $hint" }
            elseif($search.Unmatched){ write-verbose "No function's name or help has: $($search.Unmatched -join ', '). Try other words for those" }
            foreach($match in $found){ & $showAsTable $match 'Function', 'Source', 'CalledBy', 'Summary' }
        }
        foreach($item in $Name)
        {
            $target = $functions.Where({ $_.Name -eq $item }, 'First')[0]
            if(!$target)
            {
                Write-Error -Message "There's no function named $item in $sourceFolder's functions, public or private folder. Check its name, and that the build reads its file: a .skip.ps1 file, and one .mfignore lists, are left out" -Category ObjectNotFound -TargetObject $item
                continue
            }
            $similar = @(Measure-MFFunctionSimilarity -Name $target.Name -Function $functions | Where-Object { $_.Similarity -ge $Threshold } | Select-Object -First $First | ForEach-Object {
                [PSCustomObject]([ordered]@{
                    ComparedTo = $target.Name
                    Verb = ($_.Function.Name -split '-', 2)[0]
                    Function = $_.Function.Name
                    Source = $_.Function.Source
                    Similarity = $_.Similarity
                    Shares = $_.Shares
                } + (& $describe $_.Function))
            })
            if($AsJson)
            {
                $results.Add([PSCustomObject][ordered]@{ Function = $target.Name; Compared = $functions.Count - 1; Threshold = $Threshold; Similar = $similar })
                continue
            }
            if(!$similar){ write-verbose "None of the $($functions.Count - 1) others is $Threshold% like $($target.Name)" }
            foreach($match in $similar){ & $showAsTable $match 'Verb', 'Function', 'Source', 'Similarity' }
        }
    }
    end{
        if($AsJson)
        {
            write-verbose "$($results.Count) results as JSON"
            ConvertTo-MFJson -InputObject $results.ToArray()
        }
    }
}