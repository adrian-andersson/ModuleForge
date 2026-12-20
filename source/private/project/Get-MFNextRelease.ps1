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
              Promote to Stable              a series already started, with nothing since its latest prerelease, once it's tested and nothing else is coming for the series
              No release needed              nothing since the latest version tag goes in the release notes, such as only chore or test
                                             commits, so ReleaseNeeded is false. In a series with such commits since its prerelease,
                                             no new prerelease is needed for the notes, but promoting needs a Next Prerelease first,
                                             so the stable release is built from code that was in a prerelease
            In a series with commits since its latest prerelease, Promote to Stable comes after a Next Prerelease, as
            Build and Release's Promote to Stable stops if anything has landed since the prerelease it promotes.
            With no version tag yet, it's Next Prerelease, naming the first version: the startVersion in the project's
            config, as X.0.0-prev001, or 1.0.0-prev001 for a config without one.
            A commit with skip-changelog: true doesn't count, as it isn't a change to anything released, such as a fix to
            something new in the series. Commits decide only what to suggest. Build and Release never reads them for the
            version.

            A commit goes in the release notes when it's a breaking change, or its prefix is one the project lists, from
            the defaults and changeLogTypes in the project's config. One with no prefix, or a prefix it doesn't know, doesn't.

            Returns the Choice, a Summary to show, ReleaseNeeded, the Breaking and Features commits that decided it, and the
            last stable and latest version tags. Throws when git can't read the history.

        .EXAMPLE
            Get-MFNextRelease -ModulePath C:\Projects\MyModule

            #### DESCRIPTION
            The next Release choice for the project in C:\Projects\MyModule.

            #### OUTPUT
            Choice        : New Prerelease Series: minor
            Summary       : New Prerelease Series: minor. 2 new features since v1.4.0
            ReleaseNeeded : True
            Breaking      : {}
            Features      : {3f2a1b9 feat(Get-Thing): adds -Force, 8c1d2e4 feat: Get-Other}
            LastStable    : v1.4.0
            Latest        : v1.4.0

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
    }
    process{
        Push-Location -LiteralPath $ModulePath
        try{
            $tags = @(Get-MFGitVersionTag -ErrorAction Stop)
            $latest = $tags[0]
            $stable = $tags.Where({ !$_.Version.PreReleaseLabel }, 'First')[0]
            $commits = @(Get-MFGitCommit -Range $(if($stable){ "$($stable.Tag)..HEAD" }))
            #Promote to Stable rebuilds the latest prerelease's commit, and stops if anything has landed since it
            $sinceLatestCommits = if($latest -and $latest.Version.PreReleaseLabel){ @(Get-MFGitCommit -Range "$($latest.Tag)..HEAD") }else{ $commits }
            $sinceLatest = @($sinceLatestCommits).Count
        }finally{
            Pop-Location
        }

        #Each commit with how the changelog reads it. A skip-changelog commit doesn't count
        $counted = @($commits | ForEach-Object { [PSCustomObject]@{ Commit = $_; Read = ConvertFrom-MFCommitMessage -Subject "$($_.Subject)" -Body "$($_.Body)" } } | Where-Object { !$_.Read.Skipped })
        $breakingCommits = @($counted.Where({ $_.Read.Breaking }).ForEach({ $_.Commit }))
        $featureCommits = @($counted.Where({ $_.Read.Prefix -eq 'feat' }).ForEach({ $_.Commit }))
        $breaking = $breakingCommits.Count
        $features = $featureCommits.Count
        $since = if($stable){ "since $($stable.Tag)" }else{ 'so far' }
        $needs = if($breaking){ 'major' }elseif($features){ 'minor' }else{ $null }

        #Whether anything since the latest version tag goes in the release notes, with the project's own prefixes
        $configPath = Join-Path -Path $ModulePath -ChildPath $ConfigFile
        $projectConfig = if(Test-Path -LiteralPath $configPath){ Read-MFProjectConfig -Path $configPath }
        $changeSplat = if($projectConfig.changeLogTypes -is [hashtable] -and $projectConfig.changeLogTypes.Count){ @{ Change = $projectConfig.changeLogTypes } }else{ @{} }
        $listedPrefixes = @(Get-MFChangeLogPrefix @changeSplat -WarningAction SilentlyContinue | Where-Object { $_.Included } | ForEach-Object { $_.Prefix })
        $listedSinceLatest = @($sinceLatestCommits | Where-Object {
            $read = ConvertFrom-MFCommitMessage -Subject "$($_.Subject)" -Body "$($_.Body)"
            !$read.Skipped -and ($read.Breaking -or ($read.HasPrefix -and $read.Prefix -in $listedPrefixes))
        }).Count

        #A series already started at the level the changes need carries on with Next Prerelease
        $seriesStarted = $latest -and $latest.Version.PreReleaseLabel
        $seriesLevel = if(!$seriesStarted){ $null }
            elseif(!$stable -or $latest.Version.Major -gt $stable.Version.Major){ 'major' }
            elseif($latest.Version.Minor -gt $stable.Version.Minor){ 'minor' }
            else{ 'patch' }
        $rank = @{ patch = 0; minor = 1; major = 2 }
        $choice = if(!$latest){
            #The first release starts at the project's startVersion, as Build and Release does
            $startVersion = (ConvertTo-MFStartVersion -StartVersion $projectConfig.startVersion).Version
            "Next Prerelease, for the first release, v$startVersion-prev001"
        }elseif($needs -and (!$seriesStarted -or $rank[$seriesLevel] -lt $rank[$needs])){
            "New Prerelease Series: $needs"
        }elseif($seriesStarted -and !$sinceLatest){
            #Nothing since the prerelease, so a Next Prerelease would build the same code again
            "Promote to Stable once $($latest.Tag) is tested and nothing else is coming for the series, as nothing has landed since it"
        }elseif(!$listedSinceLatest -and $seriesStarted){
            #Something landed, but nothing a prerelease would add to the notes. Promote to Stable stops for it, and a stable
            #release should be built from code that was in a prerelease, so promoting needs a Next Prerelease first
            "No new prerelease needed for the release notes, as nothing since $($latest.Tag) goes in them. To promote, run a Next Prerelease first, test and inspect, and then promote to stable release so the stable release is built from code that was in a prerelease"
        }elseif(!$listedSinceLatest){
            "No release needed, as nothing since $($latest.Tag) goes in the release notes"
        }elseif($seriesStarted){
            "Next Prerelease, carrying on $($latest.Tag), then Promote to Stable once it's tested and nothing else is coming for the series"
        }else{
            'Next Prerelease'
        }
        $why = if($breaking){ "$breaking breaking change$(if($breaking -ne 1){ 's' }) $since" }elseif($features){ "$features new feature$(if($features -ne 1){ 's' }) $since" }else{ "no new features or breaking changes $since" }

        [PSCustomObject]@{
            Choice        = $choice
            Summary       = "$choice. $($why.Substring(0,1).ToUpper() + $why.Substring(1))"
            #False when nothing since the latest version tag goes in the release notes, so a caller needn't read the text. In a
            #series, Choice says promoting still needs a Next Prerelease first
            ReleaseNeeded = [bool]($listedSinceLatest -or !$latest -or ($seriesStarted -and !$sinceLatest) -or ($needs -and (!$seriesStarted -or $rank[$seriesLevel] -lt $rank[$needs])))
            #The commits that decided it, so a choice that looks wrong can be traced to its commit
            Breaking      = @($breakingCommits | ForEach-Object { "$($_.ShortHash) $($_.Subject)" })
            Features      = @($featureCommits | ForEach-Object { "$($_.ShortHash) $($_.Subject)" })
            LastStable    = $stable.Tag
            Latest        = $latest.Tag
        }
    }
}
