function Limit-MFReleaseNote
{
    <#
        .SYNOPSIS
            Shortens release notes to fit a module manifest, pointing to the full notes

        .DESCRIPTION
            The PowerShell Gallery refuses a package whose manifest has release notes over 10,600 characters, and a whole
            series' notes can be longer than that. Notes longer than -MaxLength are cut at the end of a line, and end with
            where to read them in full:
              - on GitHub, from a github.com project URI, the release's page, by its v-prefixed tag
              - otherwise the project URI, if there is one, or a note that the release has them

            Notes that fit are returned as they are. Only the manifest's copy is shortened: the GitHub release gets the
            notes in full from the workflow.

        .EXAMPLE
            Limit-MFReleaseNote -ReleaseNotes $changeLog -Version 1.5.0 -ProjectUri https://github.com/me/MyModule

            #### DESCRIPTION
            Notes of 15,000 characters are cut to under 2,000, ending with a link to the release.

            #### OUTPUT
            # Complete Series Change Log
            ...

            _Shortened to fit the module manifest. The full release notes: https://github.com/me/MyModule/releases/tag/v1.5.0_

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The release notes, as Markdown
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$ReleaseNotes,
        #The version being built, for the link to its release
        [Parameter(Mandatory)]
        [semver]$Version,
        #The project's URI, from its config, if it has one
        [Parameter()]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$ProjectUri,
        #The longest the notes can be, well under the PowerShell Gallery's 10,600, as a manifest isn't the place to read them
        [Parameter()]
        [ValidateRange(200, 10600)]
        [int]$MaxLength = 2000
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        if($ReleaseNotes.Length -le $MaxLength){ return $ReleaseNotes }

        $github = [regex]::Match("$ProjectUri", '^https://github\.com/[^/\s]+/[^/\s]+')
        $fullNotes = if($github.Success){
            "The full release notes: $($github.Value.TrimEnd('/') -replace '\.git$', '')/releases/tag/v$Version"
        }elseif($ProjectUri){
            "The full release notes are with the release: $ProjectUri"
        }else{
            'The full release notes are with the release'
        }
        $ending = "`n`n_Shortened to fit the module manifest. $($fullNotes)_"

        #Cut at the end of a line, so a bullet or heading isn't left half written
        $kept = $ReleaseNotes.Substring(0, $MaxLength - $ending.Length)
        $lastLine = $kept.LastIndexOf("`n")
        if($lastLine -gt 0){ $kept = $kept.Substring(0, $lastLine) }
        write-verbose "Release notes shortened from $($ReleaseNotes.Length) to $($kept.Length + $ending.Length) characters"
        "$($kept.TrimEnd())$ending"
    }
}
