function Get-MFNextRelease
{
    <#
        .SYNOPSIS
            Says which Release choice to make in Build and Release, from the changes since the last stable release

        .DESCRIPTION
            Reads the commits since the last stable release tag, or all of them when there's no stable release, and the
            choice they need:
              New Prerelease Series: major   a breaking change, by ! or a BREAKING CHANGE: line in the body
              New Prerelease Series: minor   a feat: commit
              Next Prerelease                anything else, or when the series already started is at that level
            With no version tag yet, it's Next Prerelease, naming the first version: the startVersion in the project's
            config, as X.0.0-prev001, or 1.0.0-prev001 for a config without one.
            A commit with skip-changelog: true doesn't count, as it isn't a change to anything released, such as a fix to
            something new in the series. Commits decide only what to suggest. Build and Release never reads them for the
            version.

            Returns the Choice, a Summary to show, the Breaking and Features commits that decided it, and the last stable
            and latest version tags. Throws when git can't read the history.

        .EXAMPLE
            Get-MFNextRelease -ModulePath C:\Projects\MyModule

            #### DESCRIPTION
            The next Release choice for the project in C:\Projects\MyModule.

            #### OUTPUT
            Choice     : New Prerelease Series: minor
            Summary    : New Prerelease Series: minor. 2 new features since v1.4.0
            Breaking   : {}
            Features   : {3f2a1b9 feat(Get-Thing): adds -Force, 8c1d2e4 feat: Get-Other}
            LastStable : v1.4.0
            Latest     : v1.4.0

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project root, which git reads the history of
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #Name of the ModuleForge config file, for the startVersion of the first release
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
        #A commit's subject as the changelog reads it: <type>(<scope>)!: <message>
        $subjectPattern = '^(?<type>[A-Za-z]+)(?:\((?<scope>[^()]*)\))?(?<breaking>!)?\s*:\s*(?<message>\S.*?)\s*$'
    }
    process{
        Push-Location -LiteralPath $ModulePath
        try{
            $tags = @(Get-MFGitVersionTag -ErrorAction Stop)
            $latest = $tags[0]
            $stable = $tags.Where({ !$_.Version.PreReleaseLabel }, 'First')[0]
            $commits = @(Get-MFGitCommit -Range $(if($stable){ "$($stable.Tag)..HEAD" }))
        }finally{
            Pop-Location
        }

        $counted = @($commits.Where({ "$($_.Body)" -notmatch '(?im)^skip-changelog:\s*true\s*$' }))
        $breakingCommits = @($counted.Where({ "$($_.Subject)" -match $subjectPattern -and ($Matches.breaking -or "$($_.Body)" -match '(?m)^BREAKING[ -]CHANGE:\s*\S') }))
        $featureCommits = @($counted.Where({ "$($_.Subject)" -match $subjectPattern -and $Matches.type -eq 'feat' }))
        $breaking = $breakingCommits.Count
        $features = $featureCommits.Count
        $since = if($stable){ "since $($stable.Tag)" }else{ 'so far' }
        $needs = if($breaking){ 'major' }elseif($features){ 'minor' }else{ $null }

        #A series already started at the level the changes need carries on with Next Prerelease
        $seriesStarted = $latest -and $latest.Version.PreReleaseLabel
        $seriesLevel = if(!$seriesStarted){ $null }
            elseif(!$stable -or $latest.Version.Major -gt $stable.Version.Major){ 'major' }
            elseif($latest.Version.Minor -gt $stable.Version.Minor){ 'minor' }
            else{ 'patch' }
        $rank = @{ patch = 0; minor = 1; major = 2 }
        $choice = if(!$latest){
            #The first release starts at the project's startVersion, as Build and Release does
            $configPath = Join-Path -Path $ModulePath -ChildPath $ConfigFile
            $projectConfig = if(Test-Path -LiteralPath $configPath){ Import-Clixml -LiteralPath $configPath }
            $startVersion = if($null -ne $projectConfig.startVersion){ [int]$projectConfig.startVersion }else{ 1 }
            "Next Prerelease, for the first release, v$startVersion.0.0-prev001"
        }elseif($needs -and (!$seriesStarted -or $rank[$seriesLevel] -lt $rank[$needs])){
            "New Prerelease Series: $needs"
        }elseif($seriesStarted){
            "Next Prerelease, carrying on $($latest.Tag), or Promote to Stable once it's tested"
        }else{
            'Next Prerelease'
        }
        $why = if($breaking){ "$breaking breaking change$(if($breaking -ne 1){ 's' }) $since" }elseif($features){ "$features new feature$(if($features -ne 1){ 's' }) $since" }else{ "no new features or breaking changes $since" }

        [PSCustomObject]@{
            Choice     = $choice
            Summary    = "$choice. $($why.Substring(0,1).ToUpper() + $why.Substring(1))"
            #The commits that decided it, so a choice that looks wrong can be traced to its commit
            Breaking   = @($breakingCommits | ForEach-Object { "$($_.ShortHash) $($_.Subject)" })
            Features   = @($featureCommits | ForEach-Object { "$($_.ShortHash) $($_.Subject)" })
            LastStable = $stable.Tag
            Latest     = $latest.Tag
        }
    }
}
