<#
    .SYNOPSIS
        Finds the Build and Release run that made a release, checks where it came from, and downloads what it made, on GitHub.

    .DESCRIPTION
        Simple Signing runs this first. Everything a run leaves agrees with itself, so a run of a changed Build and Release,
        from a branch nobody reviewed, would pass any check of its own files. So before anything is downloaded, this asks
        GitHub about the run, and stops unless:
          - it was Build and Release, in this repository, started in a way -AllowedEvent has, and it succeeded
          - the commit it ran on is part of a branch releases can come from: limitReleasesToBranches in
            moduleForgeConfig.xml, or the default branch when that isn't set. A run uses the workflow file on the commit
            it ran on, so this also shows the workflow was one that had been merged
          - the release's tag is on that same commit

        Build and Release can start Simple Signing as its last step, so a run that's still finishing is waited for.

        Then it downloads the package and release.json from the run's artifacts, not from the release page, as an artifact
        belongs to the run that made it, and a file on a release page can be replaced. What the release page says is
        returned too, for Test-MFSigningSource.ps1 to compare.

        Without -RunId or -Tag, it takes the newest release that isn't signed. Uses gh, which needs GH_TOKEN with
        actions: read and contents: read. Needs only PowerShell and gh: it does not import or depend on ModuleForge.

    .EXAMPLE
        $run = ./scripts/signing/Get-MFSigningRun.ps1 -RunId $env:RUN_ID -AllowedBranch 'main', 'release/*' -Destination $env:RUNNER_TEMP/source

        Checks the run, and downloads what it made.

    .OUTPUTS
        [PSCustomObject] - RunId, Branch, Commit, Tag, PackageFolder, IdentityPath, ReleaseNotes, AssetSHA256 and Tags

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #The Build and Release run that made the release
    [Parameter()]
    [string]$RunId,
    #The release's tag, such as v1.2.0, to find the run by when there's no run id
    [Parameter()]
    [string]$Tag,
    #The branches a release can come from, as limitReleasesToBranches has them, with * and ? as wildcards. The default branch when empty
    [Parameter()]
    [string[]]$AllowedBranch,
    #How the run may have been started. workflow_dispatch is by hand, or by the Release Handover. Add repository_dispatch
    #where another repository starts Build and Release. Nothing else is taken: both need write access, and a pull request doesn't
    [Parameter()]
    [ValidateSet('workflow_dispatch', 'repository_dispatch')]
    [string[]]$AllowedEvent = 'workflow_dispatch',
    #The Build and Release workflow's file name
    [Parameter()]
    [string]$Workflow = 'buildandrelease.yml',
    #A folder to download into
    [Parameter(Mandatory)]
    [string]$Destination,
    #How long to wait for a run that's still finishing
    [Parameter()]
    [ValidateRange(0, 60)]
    [int]$WaitMinutes = 10
)

if($RunId -and $RunId -notmatch '^\d+$'){ throw "RunId '$RunId' isn't a run id" }
if($Tag -and $Tag -notmatch '^v[0-9A-Za-z.+-]+$'){ throw "Tag '$Tag' isn't a release's tag, such as v1.2.0" }
if($Tag -like '*+*'){ throw "$Tag is signed already. Give the release it was signed from" }

$ask = {
    param([string]$Path, [string]$What)
    $answer = gh api "repos/{owner}/{repo}$Path" 2>&1
    if($LASTEXITCODE -ne 0){ throw "GitHub didn't give $What`: $($answer -join ' ')" }
    $answer -join "`n" | ConvertFrom-Json -AsHashtable
}
$repository = & $ask '' 'this repository''s details'
$tags = @(gh api --paginate 'repos/{owner}/{repo}/tags?per_page=100' --jq '.[].name')
if($LASTEXITCODE -ne 0){ throw 'GitHub didn''t give this repository''s tags' }
$semverTag = '^v?(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(-(0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*)(\.(0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*))*)?(\+[0-9a-zA-Z-]+(\.[0-9a-zA-Z-]+)*)?\z'
$tags = @($tags | Where-Object { $_ -cmatch $semverTag })

if(!$RunId)
{
    if(!$Tag)
    {
        $Tag = $tags | Where-Object { $_ -notlike '*+*' } | Sort-Object -Property { [semver]($_ -replace '^v', '') } -Descending | Select-Object -First 1
        if(!$Tag){ throw 'There''s no release to sign yet' }
        Write-Verbose "The newest release that isn't signed is $Tag"
    }
    #It looks in the runs on the tag's commit, and gives each a folder named for its id
    $found = & (Join-Path -Path $PSScriptRoot -ChildPath '../release-checks/Get-MFReleaseIdentity.ps1') -Tag $Tag -Workflow $Workflow -Destination (Join-Path -Path $Destination -ChildPath 'found')
    if(!$found){ throw "No Build and Release run with artifacts was found for $Tag. They're kept as long as the repository's retention setting says. Run Build and Release again, and sign that release" }
    $RunId = Split-Path -Path (Split-Path -Path $found -Parent) -Leaf
}

$giveUpAt = [DateTime]::UtcNow.AddMinutes($WaitMinutes)
$run = & $ask "/actions/runs/$RunId" "run $RunId"
while($run.status -ne 'completed' -and [DateTime]::UtcNow -lt $giveUpAt)
{
    Write-Verbose "Run $RunId is $($run.status). Looking again in 10 seconds"
    Start-Sleep -Seconds 10
    $run = & $ask "/actions/runs/$RunId" "run $RunId"
}

#Nothing is wrong with the run yet, so this is apart from the checks below
if($run.status -ne 'completed'){ throw "Run $RunId is still $($run.status) after $WaitMinutes minutes, so nothing was signed. The release itself isn't affected. A job after the one that starts Simple Signing can keep it going. Once run $RunId finishes, re-run this job" }

$problems = [Collections.Generic.List[string]]::new()
#GitHub can put @ and a branch after a workflow's path
if("$($run.path)" -notmatch "^\.github/workflows/$([regex]::Escape($Workflow))(@.*)?$"){ $problems.Add("it ran $($run.path), not Build and Release") }
if($run.event -notin $AllowedEvent){ $problems.Add("it was started by $($run.event), and only $($AllowedEvent -join ' or ') can release a version to sign. AllowedEvent, which simpleSigning.yml's check job gives Get-MFSigningRun.ps1, says which can") }
if("$($run.head_repository.id)" -ne "$($repository.id)"){ $problems.Add('it ran code from another repository') }
if($run.conclusion -ne 'success'){ $problems.Add("it ended as $($run.conclusion), not success. Re-run its failed jobs first") }

$allowed = @($AllowedBranch | Where-Object { $_ })
if(!$allowed){ $allowed = @($repository.default_branch) }
$branch = "$($run.head_branch)"
$commit = "$($run.head_sha)"
#-clike, as branch names are case-sensitive
if(!@($allowed | Where-Object { $branch -clike $_ }).Count)
{
    $problems.Add("it ran from $branch, and only $($allowed -join ', ') can release a version to sign. limitReleasesToBranches in moduleForgeConfig.xml says which can, and without it that's the default branch")
}elseif($commit -notmatch '^[0-9a-f]{40}$'){
    $problems.Add('GitHub gives no commit for it')
}else{
    #identical, or behind: the commit is one the branch already has
    $position = & $ask "/compare/$([uri]::EscapeDataString($branch))...$commit" "where $commit is on $branch"
    if($position.status -notin 'identical', 'behind'){ $problems.Add("it ran on $commit, which isn't part of $branch") }
}
if($problems.Count){ throw "Run $RunId can't be trusted to sign what it made:`n$(($problems | ForEach-Object { "- $_" }) -join "`n")" }
Write-Verbose "Run $RunId is Build and Release, from $commit on $branch"

$folders = @{}
foreach($artifact in 'release-package', 'release-identity')
{
    $folders[$artifact] = Join-Path -Path $Destination -ChildPath $artifact
    $null = New-Item -ItemType Directory -Path $folders[$artifact] -Force
    $output = gh run download $RunId --name $artifact --dir $folders[$artifact] 2>&1
    if($LASTEXITCODE -ne 0){ throw "Run $RunId has no $artifact artifact to download: $($output -join ' '). A dry run makes no release, and artifacts are only kept as long as the repository's retention setting says. Run Build and Release again, and sign that release" }
}
$identityPath = Join-Path -Path $folders['release-identity'] -ChildPath 'release.json'
$released = "$((Get-Content -LiteralPath $identityPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop).Tag)"
if($released -notmatch $semverTag){ throw "Run $RunId's release.json gives its tag as '$released', which isn't a release's" }
if($Tag -and $released -cne $Tag){ throw "Run $RunId released $released, not $Tag" }

$encoded = [uri]::EscapeDataString($released)
$tagged = & $ask "/commits/$encoded" "the commit tagged $released"
if($tagged.sha -cne $commit){ throw "$released is on $($tagged.sha), but run $RunId built $commit, so the tag has moved since, or the run didn't make that release" }
$page = & $ask "/releases/tags/$encoded" "the release page of $released"
if($page.draft){ throw "The release $released is a draft" }
#GitHub works each of these out itself when a file is uploaded
$assets = @{}
foreach($asset in $page.assets){ $assets[$asset.name] = "$($asset.digest)" -replace '^sha256:', '' }

[PSCustomObject]@{
    RunId = $RunId
    Branch = $branch
    Commit = $commit
    Tag = $released
    PackageFolder = $folders['release-package']
    IdentityPath = $identityPath
    ReleaseNotes = "$($page.body)"
    AssetSHA256 = $assets
    Tags = $tags
}
