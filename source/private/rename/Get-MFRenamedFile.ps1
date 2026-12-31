function Get-MFRenamedFile
{
    <#
        .SYNOPSIS
            Lists the files that are named for a function, and what each is called once it's renamed

        .DESCRIPTION
            The function's own file, when it has the function's name, and its tests, beside it or in the tests or buildTest
            folder. A file with several functions in it, called something else, keeps its name. Stops when a file with the new
            name is there already.

        .EXAMPLE
            Get-MFRenamedFile -Root $root -File source/functions/Get-Report.ps1 -Name Get-Report -NewName Get-Summary

            #### OUTPUT
            From                                  To
            ----                                  --
            source/functions/Get-Report.ps1       source/functions/Get-Summary.ps1
            source/functions/Get-Report.Tests.ps1 source/functions/Get-Summary.Tests.ps1

        .OUTPUTS
            [PSCustomObject] - From and To, from the project's root

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's root folder
        [Parameter(Mandatory)]
        [string]$Root,
        #The file the function is in, from the project's root
        [Parameter(Mandatory)]
        [string]$File,
        #The function's name now
        [Parameter(Mandatory)]
        [string]$Name,
        #Its new name
        [Parameter(Mandatory)]
        [string]$NewName
    )
    process{
        $folders = @('source', 'tests', 'buildTest').ForEach({ Join-Path -Path $Root -ChildPath $_ }).Where({ Test-Path -LiteralPath $_ })
        $files = @(Get-ChildItem -LiteralPath $folders -Recurse -File -Filter *.ps1)
        $tests = "^$([regex]::Escape($Name))(\.[\w-]+)*\.Tests\.ps1$"
        foreach($item in $files)
        {
            $from = [IO.Path]::GetRelativePath($Root, $item.FullName).Replace('\', '/')
            if($item.Name -notmatch $tests -and !($from -eq $File -and $item.BaseName -eq $Name)){ continue }
            $newFile = "$NewName$($item.Name.Substring($Name.Length))"
            Write-Verbose "$from becomes $newFile"
            $taken = @($files.Where({ $_.Name -eq $newFile -and $_.FullName -ne $item.FullName }))
            if($taken){ throw "There's a $newFile already, at $([IO.Path]::GetRelativePath($Root, $taken[0].FullName).Replace('\', '/')), so $from can't be called that" }
            [PSCustomObject]@{ From = $from; To = "$((Split-Path -Path $from -Parent).Replace('\', '/'))/$newFile" }
        }
    }
}
