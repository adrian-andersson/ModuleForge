function Find-MFRepeatedCode
{

    <#
        .SYNOPSIS
            Find the blocks of code in a function that are repeated, in it or anywhere else in the module, to move out and share.

        .DESCRIPTION
            Takes one function, and lists each block in it that's somewhere else too: one statement, or several in a row, that
            do the same thing whatever their variables and values. The one that would save the most code is first.

            For each, in this order:

            1. Move it into a private function, which each place calls. Needs has the variables it reads from the code around
               it, which are the new function's parameters, with any values that differ. Gives has those it sets that the rest
               of the function reads, which are what it returns.
            2. When it's only in this function, a loop, or a script block at the top of it, may be tidier than another function.
            3. Leave it, when the places are alike by chance and would change for different reasons.

            It's a place to look, not a verdict. Read each place before moving anything. A block that returns, or goes on to a
            loop's next item, needs its caller to do that part, and one that needs PSBoundParameters or PSCmdlet can't have
            its caller's.

            Small blocks aren't listed, and nor are those that name little, such as the rows of a table. Write-Verbose and
            Write-Debug messages are ignored.

            Reads the source without running it, so it works before a build, and on files git doesn't have yet. Files the
            build leaves out aren't read. To find whole functions that are alike, see Find-MFSimilarFunction.

        .EXAMPLE
            Find-MFRepeatedCode -Name New-ABCTask

            #### DESCRIPTION
            Lists the blocks of New-ABCTask that are repeated.

            #### OUTPUT
            Line Times Also                         Code
            ---- ----- ----                         ----
              77     3 {New-ABCNote, New-ABCReport} $config = Get-ABCConfig
             114     2 {New-ABCNote}                if($Link){

        .EXAMPLE
            Find-MFRepeatedCode -Name New-ABCTask -First 1 | Select-Object -ExpandProperty Places

            #### DESCRIPTION
            Gives everywhere the first block is, with its function, file and lines.

        .EXAMPLE
            'New-ABCTask', 'New-ABCNote' | Find-MFRepeatedCode -AsJson

            #### DESCRIPTION
            Looks in two functions, and returns one JSON array with a result for each, for a script or an AI assistant to
            read. Repeats is empty for a function with none.

        .OUTPUTS
            [PSCustomObject] - for each block, Function, the one named, Line and EndLine, where it is there, Times, how many
            places it's in, Also, the other functions it's in, Needs and Gives, variable names, Code, its first line, and
            Places, each with Function, Source, Path, Line and EndLine
            [string] - with -AsJson, an array with Function, Searched, how many functions were read, Found, how many blocks
            there are, and Repeats, the blocks, for each one named

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject], [string])]
    PARAM(
        #The function to look in, public or private
        [Parameter(Mandatory, Position = 0, ValueFromPipeline)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Name,
        #The most blocks to return for each function
        [Parameter()]
        [ValidateRange(1, 100)]
        [int]$First = 10,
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
        $functions = @(Get-MFSourceFunction -Root $root)
        $lists = @($functions | Get-MFStatementList -Id @{})
        write-verbose "Read $($functions.Count) functions in $root"
        $results = [Collections.Generic.List[object]]::new()
    }
    process{
        foreach($item in $Name)
        {
            $target = Select-MFSourceFunction -Name $item -Function $functions
            if(!$target){ continue }
            $blocks = @(Measure-MFRepeatedBlock -Name $target.Name -List $lists)
            $repeats = @($blocks | Select-Object -First $First | ForEach-Object {
                $here = $_.Places[0]
                $variables = Get-MFBlockVariable -Statement $here.Nodes -Function $here.Function.Ast
                [PSCustomObject][ordered]@{
                    Function = $target.Name
                    Line = $here.Nodes[0].Extent.StartLineNumber
                    EndLine = $here.Nodes[-1].Extent.EndLineNumber
                    Times = $_.Places.Count
                    Also = @($_.Places.Function.Name | Where-Object { $_ -ne $target.Name } | Select-Object -Unique)
                    Needs = $variables.Needs
                    Gives = $variables.Gives
                    Code = ($here.Nodes[0].Extent.Text -split '\r?\n', 2)[0]
                    Places = @($_.Places | ForEach-Object { [PSCustomObject][ordered]@{ Function = $_.Function.Name; Source = $_.Function.Source; Path = $_.Function.File; Line = $_.Nodes[0].Extent.StartLineNumber; EndLine = $_.Nodes[-1].Extent.EndLineNumber } })
                }
            })
            write-verbose "$($target.Name) has $($blocks.Count) blocks that are repeated"
            if($AsJson){ $results.Add([PSCustomObject][ordered]@{ Function = $target.Name; Searched = $functions.Count; Found = $blocks.Count; Repeats = $repeats }) }
            else{ foreach($repeat in $repeats){ Add-MFDefaultProperty -InputObject $repeat -Property 'Line', 'Times', 'Also', 'Code' } }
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