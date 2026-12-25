function Get-MFPreFlightSince
{
    <#
        .SYNOPSIS
            What -Since names, as the start of the changes -TestScope Changed and Affected look at

        .DESCRIPTION
            Returns Base, the commit or tree the changes are since, To, the tree they're up to, and From, how to say so.

            LastPass is the last run in which no check failed. Its files are kept as a git tree, so the changes are exact, with
            work committed since or not. Without one, or when git has cleared its files away, it's nothing, and the caller
            compares with where the branch began, as without -Since.

        .EXAMPLE
            Get-MFPreFlightSince -Since LastPass -Record $record -Tree $tree -ModulePath C:\Projects\MyModule

            #### OUTPUT
            Name  Value
            ----  -----
            Base  4b825dc642cb6eb9a060e54bf8d69288fbee4904
            To    9ae3f1c2d0b7a1e5c4d3b2a1908f7e6d5c4b3a29
            From  since the last pass, at 2026-12-25 14:02

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([hashtable])]
    PARAM(
        #LastPass, or a commit, branch or tag
        [Parameter(Mandatory)]
        [string]$Since,
        #The last pass, from Get-MFPreFlightRecord
        [Parameter()]
        [AllowNull()]
        [PSCustomObject]$Record,
        #The project's files now, from Get-MFWorkingTree
        [Parameter()]
        [AllowNull()]
        [PSCustomObject]$Tree,
        #The project's root folder, or a snapshot's
        [Parameter(Mandatory)]
        [string]$ModulePath
    )
    process{
        if($Since -ne 'LastPass')
        {
            $commit = "$(git -C $ModulePath rev-parse --verify --quiet "$Since^{commit}" 2>$null)".Trim()
            if(!$commit){ throw "-Since $Since isn't a commit, branch or tag in this repository. Give one that is, or LastPass" }
            return @{ Base = $commit; To = $null; From = "since $Since" }
        }
        if(!$Record -or !$Tree){ write-verbose 'No pass to compare with'; return }
        $null = git -C $ModulePath cat-file -e "$($Record.Tree)^{tree}" 2>$null
        if($LASTEXITCODE){ write-verbose 'git has cleared away the last pass''s files'; return }
        @{ Base = "$($Record.Tree)"; To = $Tree.Tree; From = "since the last pass, at $($Record.When)" }
    }
}
