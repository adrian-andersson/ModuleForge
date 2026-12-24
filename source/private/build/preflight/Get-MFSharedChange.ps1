function Get-MFSharedChange
{

    <#
        .SYNOPSIS
            Finds the changed files any test could depend on, so preflight's -TestScope Affected runs everything instead.

        .DESCRIPTION
            -TestScope Affected follows what uses each changed file under source. It can't follow a file nothing under
            source calls, such as a script the tests run through, so a change to one of these needs every test:
                - scripts/, which runs the tests and the rules
                - PSScriptAnalyzer/, the lint settings and Project Rules
                - the settings, moduleForgeConfig.xml
                - what the tests share, under tests/, which is any file there that isn't itself a test file

            Returns the ones changed or removed since the commit given, committed or not, relative to the project's root.
            A new file isn't returned, as only what's written for it uses it, and that has changed too.

        .EXAMPLE
            Get-MFSharedChange -ModulePath C:\Projects\MyModule -Since main

            #### DESCRIPTION
            The shared files changed since the branch left main.

            #### OUTPUT
            scripts/Invoke-MFPester.ps1

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The project's root folder
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #The commit, branch or tag the changes are since
        [Parameter(Mandatory)]
        [string]$Since,
        #The git tree of the project now, when Since is an earlier one. Without it, the files as they are
        [Parameter()]
        [string]$To,
        #The config file name
        [Parameter()]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    process{
        Write-Verbose "Finding shared files changed since $Since in $ModulePath"
        #Not added ones, and with a rename as the old name removed, so each is a file something could already have used
        git -C $ModulePath diff --name-only --relative --no-renames --diff-filter=a $Since @($To | Where-Object { $_ }) 2>$null | Where-Object {
            $_ -match '^(scripts|PSScriptAnalyzer)/' -or $_ -eq $ConfigFile -or ($_ -match '^tests/' -and $_ -notmatch '\.Tests\.ps1$')
        }
    }
}
