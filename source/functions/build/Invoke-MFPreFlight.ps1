function Invoke-MFPreFlight
{
    <#
        .SYNOPSIS
            Runs the checks a pull request and a release will, locally, before you open the pull request.

        .DESCRIPTION
            Runs each check the project's pipelines run, from anywhere inside the project, and reports them together:
              ModuleForge    the ModuleForge doing the build, against the version BuildDependencies.psd1 pins for CI.
                             A Warning when CI would build with a different one, such as a prerelease the pin doesn't allow
              Templates      whether the workflows, scripts and Project Rules files are current, as Get-MFProjectTemplate
                             reports. A Warning when any are outdated or missing
              Commits        the branch's commits, since it left the default branch, or since the last release on the
                             default branch. A Warning for a subject with no prefix, or one the project doesn't know, as
                             it's left out of the release notes. A subject over 120 characters is noted in the Detail, as
                             it reads poorly as a line in the notes, without changing the status
              Tests          the project's own scripts/Invoke-MFPester.ps1, with code coverage, as the Pester pipeline runs it
              Lint           PSScriptAnalyzer, with the settings of the lint pipeline. Findings are advisory, as there
              ProjectRules   the project's own scripts/Invoke-MFProjectRules.ps1. Findings are advisory, as there
              Build          a local build with Invoke-MFBuildPreRelease, as 0.0.0-zprevNNN, never a version a release has
              BuildTest      the tests in buildTest/ against that build, as Build Test runs them against a release
              NextRelease    the Release choice to make in Build and Release, from the changes since the last stable
                             release: New Prerelease Series: major for a breaking change, minor for a new feature, or
                             Next Prerelease, when the series is already at that level, or the changes need neither
              ReleaseNotes   the next release's notes, with the title Build and Release gives them

            Each check except ReleaseNotes runs in a new PowerShell process, so tests, classes and earlier imports can't
            change the result, and your session is left as it was. -Skip leaves checks out.

            Returns one result for each check, as it finishes: its Status (Passed, Failed, Findings, Warning or Skipped), a
            Summary, and the Detail, such as the tests that failed, the commits to look at, or the release notes.
            -FailOnError then stops with an error when any check Failed, for a git hook or a script to act on.

        .EXAMPLE
            Invoke-MFPreFlight

            #### DESCRIPTION
            Every check, for the project in the current folder.

            #### OUTPUT
            Step         Status   Summary
            ----         ------   -------
            ModuleForge  Passed   1.5.0, in the [1.5.0, 2.0.0) BuildDependencies.psd1 pins for CI
            Templates    Passed   14 current, 1 changed by you
            Commits      Warning  1 of 3 commits since it left main would be left out of the release notes
            Tests        Passed   37 passed, 0 failed, coverage 97%
            Lint         Findings 0 errors, 3 warnings, 1 information, in 12 files
            ProjectRules Passed   ArrayAddition Clean, HelpExamples Clean
            Build        Passed   0.0.0-zprev004
            BuildTest    Passed   27 passed, 0 failed, against 0.0.0-zprev004
            NextRelease  Passed   Next Prerelease, carrying on v1.2.0-prev003, or Promote to Stable once it's tested. 2 new features since v1.1.0
            ReleaseNotes Passed   Prerelease Change Log since v1.2.0-prev003: 4 entries

        .EXAMPLE
            (Invoke-MFPreFlight -Skip Tests,Lint -ReleaseNotes Stable | Where-Object Step -eq 'ReleaseNotes').Detail

            #### DESCRIPTION
            The notes a Promote to Stable would give now, after checking the build.

            #### OUTPUT
            # Complete Series Change Log
            _Everything since v1.1.0, the last stable release._

            ## New Features
            ...

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #Root path of the module. Searches upward from the current working directory if not supplied
        [Parameter()]
        [alias('Path')]
        [string]$ModulePath,
        #Checks to leave out
        [Parameter()]
        [ValidateSet('ModuleForge','Templates','Commits','Tests','Lint','ProjectRules','Build','BuildTest','NextRelease','ReleaseNotes')]
        [string[]]$Skip,
        #The release notes to preview: a prerelease's, since the last release, or a stable release's, since the last stable one
        [Parameter()]
        [ValidateSet('Prerelease','Stable')]
        [string]$ReleaseNotes = 'Prerelease',
        #Stop with an error, after reporting every check, when any check Failed, for a git hook or a script to act on
        [switch]$FailOnError,
        #Name of the ModuleForge config file
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        #This ModuleForge, so the build in a new process uses the same one
        $moduleForge = $MyInvocation.MyCommand.Module
        $moduleForgeImport = if($moduleForge){ Join-Path -Path $moduleForge.ModuleBase -ChildPath 'ModuleForge.psd1' }else{ 'ModuleForge' }
        $moduleForgeVersion = if($moduleForge)
        {
            $prerelease = $moduleForge.PrivateData.PSData.Prerelease
            "$($moduleForge.Version)$(if($prerelease){ "-$prerelease" })"
        }

        $newResult = {
            param([string]$Step, [string]$Status, [string]$Summary, $Detail)
            $item = [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail }
            $item.PSObject.Members.Add([Management.Automation.PSMemberSet]::new('PSStandardMembers', [Management.Automation.PSMemberInfo[]]@(
                [Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]@('Step','Status','Summary'))
            )))
            $item
        }
        $quote = { param([string]$Text) "'$($Text -replace "'", "''")'" }
    }
    process{
        $getRootSplat = @{ConfigFile = $ConfigFile}
        if($ModulePath){$getRootSplat.ModulePath = $ModulePath}
        $root = Get-MFProjectRoot @getRootSplat
        write-verbose "Project root: $root"
        $steps = @('ModuleForge','Templates','Commits','Tests','Lint','ProjectRules','Build','BuildTest','NextRelease','ReleaseNotes').Where({ $_ -notin $Skip })
        $built = $null
        $failed = [Collections.Generic.List[string]]::new()

        #A commit's subject as the changelog reads it: <type>(<scope>)!: <message>
        $subjectPattern = '^(?<type>[A-Za-z]+)(?:\((?<scope>[^()]*)\))?(?<breaking>!)?\s*:\s*(?<message>\S.*?)\s*$'
        #The project's own prefixes, from its changeLogTypes, for the Commits check
        $projectTypes = (Import-Clixml -LiteralPath (Join-Path -Path $root -ChildPath $ConfigFile)).changeLogTypes
        $changeSplat = if($projectTypes -is [hashtable]){ @{ Change = $projectTypes } }else{ @{} }
        $knownPrefixes = @(Get-MFChangeLogPrefix @changeSplat -WarningAction SilentlyContinue | ForEach-Object { $_.Prefix })

        foreach($step in $steps)
        {
            Write-Progress -Activity 'Invoke-MFPreFlight' -Status $step -PercentComplete (100 * $steps.IndexOf($step) / $steps.Count)
            $stepResult = switch($step)
            {
                'Templates' {
                    $templates = @(Get-MFProjectTemplate -ModulePath $root -ConfigFile $ConfigFile)
                    $outdated = $templates.Where({ $_.Status -eq 'Outdated' }).Count
                    $missing = $templates.Where({ $_.Status -eq 'Missing' }).Count
                    $customised = $templates.Where({ $_.Status -eq 'Customised' }).Count
                    $current = $templates.Where({ $_.Status -eq 'Current' }).Count
                    $attention = @($templates.Where({ $_.Status -in 'Outdated','Missing','Customised' }) | ForEach-Object { "$($_.Path): $($_.Status)$(if($_.Version){ " ($($_.Version))" })" })
                    if($outdated -or $missing)
                    {
                        & $newResult $step 'Warning' "$outdated outdated, $missing missing, $customised changed by you. Update-MFProjectTemplate updates them" $attention
                    }else{
                        & $newResult $step 'Passed' "$current current, $customised changed by you" $attention
                    }
                }
                'Commits' {
                    try{
                        Push-Location -LiteralPath $root
                        #The branch's own commits, since it left the default branch. On the default branch, since the last release
                        $current = "$(git branch --show-current 2>$null)".Trim()
                        $default = "$(git symbolic-ref --short refs/remotes/origin/HEAD 2>$null)".Trim()
                        if(!$default){ $default = @('main','master').Where({ git rev-parse --verify --quiet "refs/heads/$_" 2>$null }, 'First')[0] }
                        $defaultName = $default -replace '^origin/', ''
                        $range = $null
                        $from = $null
                        if($default -and $current -and $current -ne $defaultName)
                        {
                            $base = "$(git merge-base HEAD $default 2>$null)".Trim()
                            if($base){ $range = "$base..HEAD"; $from = "since it left $defaultName" }
                        }
                        if(!$range)
                        {
                            $lastTag = @(Get-MFGitVersionTag -ErrorAction Stop)[0].Tag
                            $range = if($lastTag){ "$lastTag..HEAD" }
                            $from = if($lastTag){ "since $lastTag" }else{ 'since the first commit' }
                        }
                        $commits = @(Get-MFGitCommit -Range $range)
                        #Problems lose a commit from the release notes, so they're a Warning. Notes are only advice: a long
                        #subject reads poorly as a line in the notes, but nothing is lost, so it doesn't change the status
                        $problems = [Collections.Generic.List[string]]::new()
                        $notes = [Collections.Generic.List[string]]::new()
                        foreach($commit in $commits)
                        {
                            $subject = "$($commit.Subject)"
                            if($subject -notmatch $subjectPattern){ $problems.Add("$($commit.ShortHash) '$subject': no prefix, so it's left out of the release notes"); continue }
                            if($Matches.type.ToLower() -notin $knownPrefixes){ $problems.Add("$($commit.ShortHash) '$subject': $($Matches.type): isn't a prefix this project knows, so it's left out of the release notes. Get-MFGitPrefixHelp lists them"); continue }
                            if($subject.Length -gt 120){ $notes.Add("$($commit.ShortHash) '$subject': $($subject.Length) characters. 120 or fewer reads better as a line in the release notes, with the detail in the commit's body") }
                        }
                        $noteSummary = if($notes.Count){ ", and $($notes.Count) with a long subject" }
                        if(!$commits)
                        {
                            & $newResult $step 'Passed' "No commits $from"
                        }elseif($problems.Count){
                            & $newResult $step 'Warning' "$($problems.Count) of $($commits.Count) commits $from would be left out of the release notes$noteSummary" @($problems + $notes)
                        }else{
                            & $newResult $step 'Passed' "$($commits.Count) commits $from, each in the release notes$noteSummary" @($notes)
                        }
                    }catch{
                        & $newResult $step 'Skipped' "Couldn't read the commits, as git couldn't read the history: $($_.Exception.Message)"
                    }finally{
                        Pop-Location
                    }
                }
                'NextRelease' {
                    try{
                        Push-Location -LiteralPath $root
                        $tags = @(Get-MFGitVersionTag -ErrorAction Stop)
                        $latest = $tags[0]
                        $stable = $tags.Where({ !$_.Version.PreReleaseLabel }, 'First')[0]
                        $commits = @(Get-MFGitCommit -Range $(if($stable){ "$($stable.Tag)..HEAD" }))
                        #What the changes since the last stable release add up to. A skip-changelog commit, such as a fix to
                        #something new in this series, doesn't count, as it isn't a change to anything released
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
                            'Next Prerelease, for the first release'
                        }elseif($needs -and (!$seriesStarted -or $rank[$seriesLevel] -lt $rank[$needs])){
                            "New Prerelease Series: $needs"
                        }elseif($seriesStarted){
                            "Next Prerelease, carrying on $($latest.Tag), or Promote to Stable once it's tested"
                        }else{
                            'Next Prerelease'
                        }
                        $why = if($breaking){ "$breaking breaking change$(if($breaking -ne 1){ 's' }) $since" }elseif($features){ "$features new feature$(if($features -ne 1){ 's' }) $since" }else{ "no new features or breaking changes $since" }
                        & $newResult $step 'Passed' "$choice. $($why.Substring(0,1).ToUpper() + $why.Substring(1))" ([PSCustomObject]@{
                            Choice = $choice; LastStable = $stable.Tag; Latest = $latest.Tag
                            #The commits that decided it, so a choice that looks wrong can be traced to its commit
                            Breaking = @($breakingCommits | ForEach-Object { "$($_.ShortHash) $($_.Subject)" })
                            Features = @($featureCommits | ForEach-Object { "$($_.ShortHash) $($_.Subject)" })
                        })
                    }catch{
                        & $newResult $step 'Skipped' "Couldn't work it out, as git couldn't read the history: $($_.Exception.Message)"
                    }finally{
                        Pop-Location
                    }
                }
                'ModuleForge' {
                    $pinFile = Join-Path -Path $root -ChildPath 'BuildDependencies.psd1'
                    $pin = if(Test-Path -LiteralPath $pinFile){ (Import-PowerShellDataFile -LiteralPath $pinFile).ModuleForge }
                    if(!$moduleForgeVersion)
                    {
                        & $newResult $step 'Skipped' 'Not run from the ModuleForge module, so its version is unknown'
                    }elseif(!$pin -or !$pin.version){
                        & $newResult $step 'Passed' "$moduleForgeVersion. BuildDependencies.psd1 doesn't pin ModuleForge, so CI installs the latest"
                    }else{
                        $inRange = Test-MFVersionInRange -Version $moduleForgeVersion -Range $pin.version
                        $allowsPrerelease = "$($pin.prerelease)" -eq 'true'
                        if($inRange -eq $false)
                        {
                            & $newResult $step 'Warning' "$moduleForgeVersion, outside the $($pin.version) BuildDependencies.psd1 pins, so CI builds with another version"
                        }elseif(([semver]$moduleForgeVersion).PreReleaseLabel -and !$allowsPrerelease){
                            & $newResult $step 'Warning' "$moduleForgeVersion is a prerelease, and BuildDependencies.psd1 doesn't allow prereleases, so CI builds with the newest stable in $($pin.version)"
                        }else{
                            & $newResult $step 'Passed' "$moduleForgeVersion, in the $($pin.version) BuildDependencies.psd1 pins for CI"
                        }
                    }
                }
                'Tests' {
                    $script = Join-Path -Path $root -ChildPath 'scripts' -AdditionalChildPath 'Invoke-MFPester.ps1'
                    if(!(Test-Path -LiteralPath $script))
                    {
                        & $newResult $step 'Skipped' 'scripts/Invoke-MFPester.ps1 is missing. Update-MFProjectTemplate adds it'
                        continue
                    }
                    $run = Invoke-MFChildPowerShell -WorkingDirectory $root -Script @"
`$r = & $(& $quote $script) -Verbosity None
`$result = @{
    Passed = `$r.PassedCount; Failed = `$r.FailedCount; Result = "`$(`$r.Result)"; FailedContainers = `$r.FailedContainersCount
    Coverage = `$(if(`$r.CodeCoverage){ [math]::Round(`$r.CodeCoverage.CoveragePercent) })
    FailedTests = @(`$r.Failed | ForEach-Object { `$_.ExpandedPath }) + @(`$r.Containers | Where-Object Result -eq 'Failed' | ForEach-Object { "Container: `$(`$_.Item)" })
}
"@
                    if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; continue }
                    $summary = "$($run.Passed) passed, $($run.Failed) failed$(if($null -ne $run.Coverage){ ", coverage $($run.Coverage)%" })"
                    if($run.FailedContainers){ $summary += ", $($run.FailedContainers) test files failed outside a test" }
                    $status = if($run.Result -eq 'Passed' -and !$run.FailedContainers){ 'Passed' }else{ 'Failed' }
                    & $newResult $step $status $summary @($run.FailedTests)
                }
                'Lint' {
                    $run = Invoke-MFChildPowerShell -WorkingDirectory $root -Script @'
if(!(Get-Module -ListAvailable -Name PSScriptAnalyzer)){ $result = @{ NotAvailable = $true }; return }
$paths = @('functions','public','private' | ForEach-Object { Join-Path -Path 'source' -ChildPath $_ } | Where-Object { Test-Path $_ })
$files = @(if($paths){ Get-ChildItem -Recurse -Include '*.ps1' -Exclude '*.Tests.ps1' -Path $paths })
#The lint pipeline's settings, given explicitly, so a settings file in the project can't change them
$settings = @{ Severity = @('Error','Warning','Information'); ExcludeRules = @('PSAvoidTrailingWhitespace') }
$findings = @(foreach($file in $files){ Invoke-ScriptAnalyzer -Path $file.FullName -Settings $settings })
$result = @{
    Files = $files.Count
    Errors = @($findings | Where-Object Severity -eq 'Error').Count
    Warnings = @($findings | Where-Object Severity -eq 'Warning').Count
    Informations = @($findings | Where-Object Severity -eq 'Information').Count
    Top = @($findings | Group-Object -Property RuleName | Sort-Object -Property Count -Descending | Select-Object -First 5 | ForEach-Object { "$($_.Name): $($_.Count)" })
}
'@
                    if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; continue }
                    if($run.NotAvailable){ & $newResult $step 'Skipped' 'PSScriptAnalyzer isn''t installed. Install-PSResource PSScriptAnalyzer adds it'; continue }
                    $total = $run.Errors + $run.Warnings + $run.Informations
                    $status = if($total){ 'Findings' }else{ 'Passed' }
                    & $newResult $step $status "$($run.Errors) errors, $($run.Warnings) warnings, $($run.Informations) information, in $($run.Files) files" @($run.Top)
                }
                'ProjectRules' {
                    $script = Join-Path -Path $root -ChildPath 'scripts' -AdditionalChildPath 'Invoke-MFProjectRules.ps1'
                    if(!(Test-Path -LiteralPath $script))
                    {
                        & $newResult $step 'Skipped' 'scripts/Invoke-MFProjectRules.ps1 is missing. Update-MFProjectTemplate adds it'
                        continue
                    }
                    $run = Invoke-MFChildPowerShell -WorkingDirectory $root -Script @"
if(!(Get-Module -ListAvailable -Name PSScriptAnalyzer)){ `$result = @{ NotAvailable = `$true }; return }
`$r = & $(& $quote $script) -ProjectPath $(& $quote $root) 6>`$null
`$result = @{ HasRuleSets = [bool]`$r.HasRuleSets; RuleSets = @(`$r.RuleSets | ForEach-Object { @{ Name = `$_.Name; Status = "`$(`$_.Status)"; Findings = @(`$_.Findings).Count } }) }
"@
                    if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; continue }
                    if($run.NotAvailable){ & $newResult $step 'Skipped' 'PSScriptAnalyzer isn''t installed. Install-PSResource PSScriptAnalyzer adds it'; continue }
                    if(!$run.HasRuleSets){ & $newResult $step 'Skipped' 'The project has no Project Rules. Add-MFProjectRules adds them'; continue }
                    $sets = @($run.RuleSets)
                    $status = if($sets.Status -contains 'Failed'){ 'Failed' }elseif($sets.Where({ $_.Status -ne 'Clean' })){ 'Findings' }else{ 'Passed' }
                    $summary = ($sets | ForEach-Object { if($_.Status -eq 'Findings'){ "$($_.Name) $($_.Findings)" }else{ "$($_.Name) $($_.Status)" } }) -join ', '
                    & $newResult $step $status $summary $sets
                }
                'Build' {
                    $run = Invoke-MFChildPowerShell -WorkingDirectory $root -Script @"
Import-Module $(& $quote $moduleForgeImport) -Force
`$result = @{ Version = "`$(Invoke-MFBuildPreRelease -ModulePath $(& $quote $root) -ConfigFile $(& $quote $ConfigFile) 6>`$null)" }
"@
                    if($run.Error){ & $newResult $step 'Failed' "$($run.Error)"; continue }
                    $built = $run.Version
                    & $newResult $step 'Passed' $built
                }
                'BuildTest' {
                    $buildTestFolder = Join-Path -Path $root -ChildPath 'buildTest'
                    if(!(Test-Path -LiteralPath $buildTestFolder))
                    {
                        & $newResult $step 'Skipped' 'The project has no buildTest folder'
                        continue
                    }
                    if(!$built)
                    {
                        & $newResult $step 'Skipped' 'Needs the Build check, to test what it built'
                        continue
                    }
                    #The build folder first in PSModulePath, so the tests find the local build as Build Test finds the release
                    $run = Invoke-MFChildPowerShell -WorkingDirectory $root -Script @"
`$env:PSModulePath = $(& $quote (Join-Path -Path $root -ChildPath 'build')) + [IO.Path]::PathSeparator + `$env:PSModulePath
`$r = Invoke-Pester -Path $(& $quote $buildTestFolder) -PassThru -Output None
`$result = @{ Passed = `$r.PassedCount; Failed = `$r.FailedCount; Result = "`$(`$r.Result)"; FailedContainers = `$r.FailedContainersCount; FailedTests = @(`$r.Failed | ForEach-Object { `$_.ExpandedPath }) }
"@
                    if($run.Error){ & $newResult $step 'Failed' "Didn't run: $($run.Error)"; continue }
                    $status = if($run.Result -eq 'Passed' -and !$run.FailedContainers){ 'Passed' }else{ 'Failed' }
                    & $newResult $step $status "$($run.Passed) passed, $($run.Failed) failed, against $built" @($run.FailedTests)
                }
                'ReleaseNotes' {
                    try{
                        Push-Location -LiteralPath $root
                        $tags = @(Get-MFGitVersionTag -ErrorAction Stop)
                        if($ReleaseNotes -eq 'Stable')
                        {
                            $since = $tags.Where({ !$_.Version.PreReleaseLabel }, 'First')[0].Tag
                            $title = '# Complete Series Change Log'
                            $range = if($since){ "_Everything since $since, the last stable release._" }else{ '_Everything so far, as there has been no stable release._' }
                            $changeLog = Get-MFGitChangeLog -FromLastStable
                        }else{
                            $since = $tags[0].Tag
                            $title = '# Prerelease Change Log'
                            $range = if($since){ "_Changes since $since._" }else{ '_Everything so far, as there has been no release._' }
                            $changeLog = Get-MFGitChangeLog -FromLastTag
                        }
                        $body = (($changeLog -join "`n") -replace '^# Change Log\s*', '' -replace '^# No relevant commit messages to convert to changelog', '_No conventional commits in this range._')
                        $entries = @($body -split "`n" | Where-Object { $_ -match '^\s*- ' -and $_ -notmatch '^- \S+$' }).Count
                        $notes = "$title`n$range`n`n$body"
                        & $newResult $step 'Passed' "$($title.TrimStart('# ')) since $(if($since){ $since }else{ 'the first commit' }): $entries entries" $notes
                    }catch{
                        & $newResult $step 'Skipped' "No release notes, as git couldn't read the history: $($_.Exception.Message)"
                    }finally{
                        Pop-Location
                    }
                }
            }
            #Each result as its check finishes, and the failures kept for -FailOnError
            $stepResult
            if($stepResult.Status -eq 'Failed'){ $failed.Add($step) }
        }
        Write-Progress -Activity 'Invoke-MFPreFlight' -Completed
        if($FailOnError -and $failed.Count)
        {
            throw "Invoke-MFPreFlight: $($failed.Count) check$(if($failed.Count -ne 1){ 's' }) failed: $($failed -join ', ')"
        }
    }
}
