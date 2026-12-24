function Find-MFSimilarFunction
{

    <#
        .SYNOPSIS
            Find the functions in the module that do something like the one named, so a new one doesn't repeat what's there.

        .DESCRIPTION
            Compares a function with every other in the project's source: the commands each calls, their parameters, the
            members and types they use, the words in their strings, and their names and help. What few functions have counts
            for more than what most have. Variable names don't count. Run it once a new function is written, before
            committing it.

            Only functions at or over -Threshold are returned, the most alike first. A function that calls the one named, or
            is called by it, is left out, as the two already share that code.

            It's a place to look, not a verdict. Two functions can score well for working on the same thing in different
            ways, such as an Export- and its Import-, and a rewrite that shares neither commands nor words scores low. Read
            the function it names, then either call it, move what they share into a private function, give one of them an
            extra parameter to do both, or keep both. For code that's copied, rather than alike, see the Similar check of
            Get-MFProject -Audit.

            Reads the source without running it, so it works before a build, and on files git doesn't have yet. Files the
            build leaves out aren't compared.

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
            Shows the rest too: what the two share, the other function's synopsis, and its file.

        .EXAMPLE
            'Get-ABCThing', 'Set-ABCThing' | Find-MFSimilarFunction -Threshold 40 -AsJson

            #### DESCRIPTION
            Compares two functions, and returns one JSON array with a result for each, for a script or an AI assistant to
            read. Similar is empty for a function with nothing like it.

        .OUTPUTS
            [PSCustomObject] - for each function found, ComparedTo, the one named, Verb, Function, Source (Public or
            Private), Similarity, a percentage, Shares, what counts for most of it, Summary, its synopsis, and Path
            [string] - with -AsJson, an array with Function, Compared, how many it was compared with, Threshold and Similar,
            the functions found, for each one named

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject], [string])]
    PARAM(
        #The function to compare with the rest of the module's, public or private
        [Parameter(Mandatory, Position = 0, ValueFromPipeline)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Name,
        #How alike a function has to be to be returned, as a percentage. Lower finds more, and more that isn't worth reading
        [Parameter()]
        [ValidateRange(1, 100)]
        [int]$Threshold = 25,
        #The most functions to return for each one named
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
    }
    process{
        foreach($item in $Name)
        {
            $target = $functions.Where({ $_.Name -eq $item }, 'First')[0]
            if(!$target)
            {
                Write-Error -Message "There's no function named $item in $sourceFolder's functions, public or private folder. Check its name, and that the build reads its file: a .skip.ps1 file, and one .mfignore lists, are left out" -Category ObjectNotFound -TargetObject $item
                continue
            }
            $similar = @(Measure-MFFunctionSimilarity -Name $target.Name -Function $functions | Where-Object { $_.Similarity -ge $Threshold } | Select-Object -First $First | ForEach-Object {
                [PSCustomObject][ordered]@{
                    ComparedTo = $target.Name
                    Verb = ($_.Function.Name -split '-', 2)[0]
                    Function = $_.Function.Name
                    Source = $_.Function.Source
                    Similarity = $_.Similarity
                    Shares = $_.Shares
                    Summary = $_.Function.Summary
                    Path = [IO.Path]::GetRelativePath($root, $_.Function.Path).Replace('\', '/')
                }
            })
            if($AsJson)
            {
                $results.Add([PSCustomObject][ordered]@{ Function = $target.Name; Compared = $functions.Count - 1; Threshold = $Threshold; Similar = $similar })
                continue
            }
            if(!$similar){ write-verbose "None of the $($functions.Count - 1) others is $Threshold% like $($target.Name)" }
            foreach($found in $similar)
            {
                #Four of the eight, so it shows as a table
                $found.PSObject.Members.Add([Management.Automation.PSMemberSet]::new('PSStandardMembers', [Management.Automation.PSMemberInfo[]]@(
                    [Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]@('Verb', 'Function', 'Source', 'Similarity'))
                )))
                $found
            }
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