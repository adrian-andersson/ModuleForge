function ConvertFrom-MFCommitMessage
{
    <#
        .SYNOPSIS
            Reads a commit message as the changelog does: its prefix, scope, message, and whether it's breaking or skipped

        .DESCRIPTION
            The one place ModuleForge reads a commit message, for the changelog, the next Release choice, Invoke-MFPreFlight's
            Commits check and Test-MFCommitMessage.

              - The subject is read as <prefix>(<scope>)!: <message>, where the scope and ! are optional
              - A ! after the prefix, or a BREAKING CHANGE: line in the body, makes it breaking
              - A skip-changelog: true line in the body leaves it out of the changelog on purpose

            A subject with no prefix has HasPrefix $false, and no Prefix, Scope or Message. Whether a prefix is one the
            project lists is for the caller, from Get-MFChangeLogPrefix.

        .EXAMPLE
            ConvertFrom-MFCommitMessage -Subject 'feat(Get-Thing)!: output is an object' -Body 'BREAKING CHANGE: was a string'

            #### DESCRIPTION
            Reads a breaking change to Get-Thing.

            #### OUTPUT
            HasPrefix : True
            Prefix    : feat
            Scope     : Get-Thing
            Message   : output is an object
            Breaking  : True
            Skipped   : False

        .OUTPUTS
            [PSCustomObject] - HasPrefix, Prefix (lower case), Scope, Message, Breaking and Skipped

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The commit's subject, its first line
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [AllowEmptyString()]
        [string]$Subject,
        #The rest of the commit message, read for BREAKING CHANGE: and skip-changelog: true lines
        [Parameter(ValueFromPipelineByPropertyName)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Body
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
        $subjectPattern = '^(?<type>[A-Za-z]+)(?:\((?<scope>[^()]*)\))?(?<breaking>!)?\s*:\s*(?<message>\S.*?)\s*$'
    }
    process{
        $hasPrefix = $Subject -match $subjectPattern
        [PSCustomObject]@{
            HasPrefix = $hasPrefix
            Prefix    = if($hasPrefix){ $Matches.type.ToLowerInvariant() }
            Scope     = if($hasPrefix){ "$($Matches.scope)".Trim() }
            Message   = if($hasPrefix){ $Matches.message }
            Breaking  = $hasPrefix -and ([bool]$Matches.breaking -or "$Body" -match '(?m)^BREAKING[ -]CHANGE:\s*\S')
            Skipped   = "$Body" -match '(?im)^skip-changelog:\s*true\s*$'
        }
    }
}
