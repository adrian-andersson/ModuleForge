function Get-MFGitPrefixHelp
{
<#
    .SYNOPSIS
        Displays a terminal friendly quick reference for ModuleForge commit prefixes.

    .DESCRIPTION
        Returns a short plain text summary of the commit prefix convention used by Get-MFGitChangeLog, including the commit format, the prefix list and the type of change each one is, examples, which Build and Release choice to pick, and common gotchas.
        Output is limited to ASCII and 80 columns so it reads well in any terminal. The full guide is at https://adrian-andersson.github.io/ModuleForge/commit-prefixes.html

    .EXAMPLE
        Get-MFGitPrefixHelp

        #### DESCRIPTION
        Show the full quick reference.

        #### OUTPUT
        ModuleForge commit prefixes
        Full guide: https://adrian-andersson.github.io/ModuleForge/commit-prefixes.html

        FORMAT
          <prefix>(<scope>)!: <what the change does, as the release notes will say it>
        ...

    .EXAMPLE
        Get-MFGitPrefixHelp -Section Gotchas

        #### DESCRIPTION
        Show only the gotchas section.

        #### OUTPUT
        ModuleForge commit prefixes
        Full guide: https://adrian-andersson.github.io/ModuleForge/commit-prefixes.html

        GOTCHAS
          Unknown prefixes are dropped without warning: feature:, bugfix:.
        ...

    .OUTPUTS
        [STRING] - Returns plain text that can be displayed or redirected to a file

    .NOTES
        Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #Section to display. Displays every section by default
        [Parameter()]
        #Increments is the old name for Release, kept so existing calls still work
        [ValidateSet('All','Format','Prefixes','Examples','Release','Increments','Gotchas')]
        [string]$Section = 'All'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        #The prefixes Get-MFGitChangeLog uses, from the same defaults, with the project's changeLogTypes when run in a project
        $projectTypes = $null
        try{
            $configPath = Join-Path -Path (Get-MFProjectRoot -ErrorAction Stop) -ChildPath 'moduleForgeConfig.xml'
            $projectTypes = (Import-Clixml -LiteralPath $configPath -ErrorAction Stop).changeLogTypes
        }catch{
            write-verbose "Not in a ModuleForge project, or its config can't be read, so showing the default prefixes: $($_.Exception.Message)"
        }
        $changeSplat = if($projectTypes -is [hashtable] -and $projectTypes.Count){ @{ Change = $projectTypes } }else{ @{} }
        $prefixes = @(Get-MFChangeLogPrefix @changeSplat | ForEach-Object {
            [PSCustomObject]@{Prefix = $_.Prefix; ChangeLog = $(if($_.Included){ $_.Heading }else{ '(excluded)' }); Type = $_.Type; Example = $_.Example}
        })
    }

    process{
        write-verbose 'Building help sections'
        $rowFormat = '  {0,-10}{1,-27}{2}'
        $sections = [ordered]@{
            Format = @(
                'FORMAT'
                '  <prefix>(<scope>)!: <what the change does, as the release notes will say it>'
                '  Describe the result, in the present tense. 120 characters or fewer reads best.'
                '  (<scope>) is optional, and lists the entry under a bullet for the scope.'
                '  ! is optional, and lists it first, under Breaking Changes.'
            )
            Prefixes = @(
                'PREFIXES'
                $($rowFormat -f 'Prefix','Changelog section','Type of change')
                $($rowFormat -f '------','-----------------','--------------')
                $($prefixes.foreach{$rowFormat -f "$($_.Prefix):",$_.ChangeLog,$_.Type})
                $(if($changeSplat.Count){ '  As changed by this project''s changeLogTypes, in moduleForgeConfig.xml.' })
            )
            Examples = @(
                'EXAMPLES'
                $($prefixes.where{$_.Example}.foreach{"  $($_.Prefix): $($_.Example)"})
                '  feat(Get-Thing): adds -Force, to skip the confirmation'
                '  fix(Get-Thing)!: returns objects, not strings'
            )
            Release = @(
                'RELEASE'
                '  Build and Release asks what you are releasing. The changes since the last'
                '  stable release say whether to start a new prerelease series:'
                '  Any breaking change            New Prerelease Series: major'
                '  One or more feat:              New Prerelease Series: minor'
                '  Anything else                  Next Prerelease'
                '  Start a series once, run Next Prerelease until it is ready, then'
                '  Promote to Stable. It rebuilds the last prerelease, so if anything has'
                '  merged since, build a Next Prerelease and test that first.'
            )
            Gotchas = @(
                'GOTCHAS'
                '  Unknown prefixes are dropped without warning: feature:, bugfix:.'
                '  (excluded) prefixes are known, but left out of the changelog. List one,'
                '    or add your own, for releases and docs, in moduleForgeConfig.xml:'
                '    Update-MFProject -ChangeLogTypes @{ ci = $true; security = ''Security'' }'
                '  Only the subject is shown. Two lines in the body are read:'
                '    BREAKING CHANGE: <note>  lists it under Breaking Changes, as ! does'
                '    skip-changelog: true     leaves it out of the changelog'
                '  Prefixes and ! do not choose the version. They only guide the release'
                '    you pick, so start a New Prerelease Series: major for a breaking change.'
                '  If only (excluded) commits exist, the changelog has no entries.'
                '  Get-MFGitChangeLog -ChangeLogTypes replaces all of these, for that call.'
            )
        }

        $selected = switch($Section){ 'All' { $sections.Keys } 'Increments' { 'Release' } default { $Section } }
        $output = @(
            'ModuleForge commit prefixes'
            'Full guide: https://adrian-andersson.github.io/ModuleForge/commit-prefixes.html'
            foreach($name in $selected){
                ''
                $sections[$name]
            }
        )

        write-verbose 'Converting to String'
        return $output -join "`n"
    }
}
