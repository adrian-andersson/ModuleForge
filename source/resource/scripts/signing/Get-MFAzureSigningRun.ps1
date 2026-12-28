<#
    .SYNOPSIS
        Finds the Build and Release run that made a release, checks where it came from, and downloads what it made, on Azure DevOps.

    .DESCRIPTION
        Get-MFSigningRun.ps1 for Azure DevOps. Simple Signing runs this first. Everything a run leaves agrees with itself, so
        a run of a changed Build and Release, from a branch nobody reviewed, would pass any check of its own files. So
        before anything is downloaded, this asks Azure DevOps and git about the run, and stops unless:
          - its pipeline ran .azuredevops/pipelines/buildAndRelease.yml from this repository, as the pipeline was set up
            at the time, it was started by hand or by the Release Handover, and it succeeded
          - the commit it ran on is part of a branch releases can come from: limitReleasesToBranches in
            moduleForgeConfig.xml, or the default branch when that isn't set. A run uses the pipeline file on the commit
            it ran on, so this also shows the file was one that had been merged
          - the release's tag is on that same commit

        Build and Release can start Simple Signing as its last step, so a run that's still finishing is waited for. That
        has to be the run's last job too: with one parallel job, one after it can't start until this gives up.

        Then it downloads the package and release.json from the run's artifacts.

        Without -RunId or -Tag, it takes the newest release that isn't signed. Run it from a checkout with every branch,
        commit and tag, fetchDepth: 0 and fetchTags: true, as it asks git about those. It needs System.AccessToken as
        SYSTEM_ACCESSTOKEN, and Azure DevOps' own variables. Needs only PowerShell and git: it does not import or depend
        on ModuleForge.

    .EXAMPLE
        $run = ./scripts/signing/Get-MFAzureSigningRun.ps1 -RunId $env:RUN_ID -AllowedBranch 'main', 'release/*' -Destination $env:AGENT_TEMPDIRECTORY/source

        Checks the run, and downloads what it made.

    .OUTPUTS
        [PSCustomObject] - RunId, Branch, Commit, Tag, PackageFolder, IdentityPath and Tags

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #The Build and Release run that made the release: its build id
    [Parameter()]
    [string]$RunId,
    #The release's tag, such as v1.2.0, to find the run by when there's no run id
    [Parameter()]
    [string]$Tag,
    #The branches a release can come from, as limitReleasesToBranches has them, with * and ? as wildcards. The default branch when empty
    [Parameter()]
    [string[]]$AllowedBranch,
    #The branch Simple Signing runs from, as Build.SourceBranch gives it, such as refs/heads/main, which has to be one of those too
    [Parameter()]
    [string]$RunningFrom = $env:BUILD_SOURCEBRANCH,
    #The Build and Release pipeline's file
    [Parameter()]
    [string]$PipelineFile = '.azuredevops/pipelines/buildAndRelease.yml',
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
foreach($name in 'SYSTEM_ACCESSTOKEN', 'SYSTEM_COLLECTIONURI', 'SYSTEM_TEAMPROJECTID', 'BUILD_REPOSITORY_ID'){ if(![Environment]::GetEnvironmentVariable($name)){ throw "$name isn't set. Run this in an Azure DevOps pipeline, and give the step SYSTEM_ACCESSTOKEN" } }

$project = "$($env:SYSTEM_COLLECTIONURI.TrimEnd('/'))/$($env:SYSTEM_TEAMPROJECTID)"
$headers = @{ Authorization = "Bearer $env:SYSTEM_ACCESSTOKEN" }
$ask = {
    param([string]$Path, [string]$What)
    try{
        Invoke-RestMethod -Uri "$project/_apis/$Path$(if($Path.Contains('?')){ '&' }else{ '?' })api-version=7.1" -Headers $headers -ErrorAction Stop
    }catch{
        throw "Azure DevOps didn't give $What`: $($_.Exception.Message)"
    }
}
#The pipeline that runs this repository's Build and Release file, from what Azure DevOps says of a pipeline
$isBuildAndRelease = { param($Definition) "$($Definition.process.yamlFilename)".TrimStart('/') -ceq $PipelineFile -and "$($Definition.repository.id)" -eq $env:BUILD_REPOSITORY_ID }

$allowed = @($AllowedBranch | Where-Object { $_ })
if(!$allowed)
{
    $default = "$((& $ask "git/repositories/$($env:BUILD_REPOSITORY_ID)" 'this repository''s details').defaultBranch)" -replace '^refs/heads/', ''
    if(!$default){ throw 'Azure DevOps gives no default branch for this repository' }
    $allowed = @($default)
}
#The branch's name, when it's one that can release. A pull request or a tag never is. -clike, as branch names are case-sensitive
$allowedName = { param([string]$Ref) if($Ref.StartsWith('refs/heads/')){ $name = $Ref.Substring(11); if(@($allowed | Where-Object { $name -clike $_ }).Count){ $name } } }
if(!(& $allowedName $RunningFrom)){ throw "Simple Signing can't run from $RunningFrom. Run it from $($allowed -join ', ')" }

$semverTag = '^v?(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(-(0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*)(\.(0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*))*)?(\+[0-9a-zA-Z-]+(\.[0-9a-zA-Z-]+)*)?\z'
$tags = @(git tag --list | Where-Object { $_ -cmatch $semverTag })
if($LASTEXITCODE -ne 0){ throw 'git didn''t give this repository''s tags' }
$commitOf = { param([string]$Name) $found = git rev-parse --verify --quiet "refs/tags/$Name^{commit}"; if($LASTEXITCODE -eq 0){ "$found" } }

if(!$RunId)
{
    if(!$Tag)
    {
        $Tag = $tags | Where-Object { $_ -notlike '*+*' } | Sort-Object -Property { [semver]($_ -replace '^v', '') } -Descending | Select-Object -First 1
        if(!$Tag){ throw 'There''s no release to sign yet' }
        Write-Verbose "The newest release that isn't signed is $Tag"
    }
    $tagCommit = & $commitOf $Tag
    if(!$tagCommit){ throw "There's no tag $Tag" }
    $definitions = @((& $ask "build/definitions?repositoryId=$($env:BUILD_REPOSITORY_ID)&repositoryType=TfsGit&includeAllProperties=true" 'this project''s pipelines').value | Where-Object { & $isBuildAndRelease $_ })
    if(!$definitions){ throw "No pipeline in this project runs $PipelineFile from this repository" }
    #Build and Release names its run after the version. Only a run on the tag's commit can be the one that made it
    $builds = @((& $ask "build/builds?definitions=$($definitions.id -join ',')&buildNumber=$([uri]::EscapeDataString($Tag))" "the runs named $Tag").value | Where-Object { $_.sourceVersion -ceq $tagCommit } | Sort-Object -Property { [long]$_.id } -Descending)
    $build = @($builds | Where-Object { $_.result -eq 'succeeded' }) + $builds | Select-Object -First 1
    if(!$build){ throw "No Build and Release run was found for $Tag. They're kept as long as the project's retention setting says. Run Build and Release again, and sign that release" }
    $RunId = "$($build.id)"
}

$giveUpAt = [DateTime]::UtcNow.AddMinutes($WaitMinutes)
$run = & $ask "build/builds/$RunId" "run $RunId"
while($run.status -ne 'completed' -and [DateTime]::UtcNow -lt $giveUpAt)
{
    Write-Verbose "Run $RunId is $($run.status). Looking again in 10 seconds"
    Start-Sleep -Seconds 10
    $run = & $ask "build/builds/$RunId" "run $RunId"
}

#Nothing is wrong with the run yet, so this is apart from the checks below
if($run.status -ne 'completed'){ throw "Run $RunId is still $($run.status) after $WaitMinutes minutes, so nothing was signed. The release itself isn't affected. With one parallel job, run $RunId may be waiting for the agent this run has: that happens when it has a job after the one that starts Simple Signing. Once run $RunId finishes, rerun this job" }

$problems = [Collections.Generic.List[string]]::new()
#At the revision the run used, as a pipeline can be pointed at another file, then back again
$definition = & $ask "build/definitions/$($run.definition.id)?revision=$($run.definition.revision)" "the pipeline run $RunId ran"
if(!(& $isBuildAndRelease $definition)){ $problems.Add("its pipeline ran $($definition.process.yamlFilename), from $($definition.repository.name), not this repository's Build and Release") }
if("$($run.repository.id)" -ne $env:BUILD_REPOSITORY_ID){ $problems.Add('it ran code from another repository') }
if($run.reason -ne 'manual'){ $problems.Add("it was started by $($run.reason), and Build and Release is only started by hand or by the Release Handover") }
if($run.result -ne 'succeeded'){ $problems.Add("it ended as $($run.result), not succeeded. Rerun its failed jobs first") }

$commit = "$($run.sourceVersion)"
$branch = & $allowedName "$($run.sourceBranch)"
if(!$branch)
{
    $problems.Add("it ran from $($run.sourceBranch), and only $($allowed -join ', ') can release a version to sign. limitReleasesToBranches in moduleForgeConfig.xml says which can, and without it that's the default branch")
}elseif($commit -notmatch '^[0-9a-f]{40}$'){
    $problems.Add('Azure DevOps gives no commit for it')
}else{
    #Exit code 0 only when the branch already has the commit. A branch or commit that isn't here gives another code
    git merge-base --is-ancestor $commit "refs/remotes/origin/$branch" 2>$null
    if($LASTEXITCODE -ne 0){ $problems.Add("it ran on $commit, which isn't part of $branch") }
}
if($problems.Count){ throw "Run $RunId can't be trusted to sign what it made:`n$(($problems | ForEach-Object { "- $_" }) -join "`n")" }
Write-Verbose "Run $RunId is Build and Release, from $commit on $branch"

$folders = @{}
foreach($artifact in 'release-package', 'release-identity')
{
    $folder = Join-Path -Path $Destination -ChildPath $artifact
    $null = New-Item -ItemType Directory -Path $folder -Force
    $zipPath = Join-Path -Path $Destination -ChildPath "$artifact.zip"
    try{
        $details = Invoke-RestMethod -Uri "$project/_apis/build/builds/$RunId/artifacts?artifactName=$artifact&api-version=7.1" -Headers $headers -ErrorAction Stop
        Invoke-WebRequest -Uri $details.resource.downloadUrl -Headers $headers -OutFile $zipPath -ErrorAction Stop
        Expand-Archive -LiteralPath $zipPath -DestinationPath $folder -Force
    }catch{
        throw "Run $RunId has no $artifact artifact to download: $($_.Exception.Message) A dry run makes no release, and runs are only kept as long as the project's retention setting says. Run Build and Release again, and sign that release"
    }
    #Azure DevOps puts an artifact's files in a folder named for it
    $inside = Join-Path -Path $folder -ChildPath $artifact
    $folders[$artifact] = if(Test-Path -LiteralPath $inside -PathType Container){ $inside }else{ $folder }
}
$identityPath = Join-Path -Path $folders['release-identity'] -ChildPath 'release.json'
$released = "$((Get-Content -LiteralPath $identityPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop).Tag)"
if($released -notmatch $semverTag){ throw "Run $RunId's release.json gives its tag as '$released', which isn't a release's" }
if($Tag -and $released -cne $Tag){ throw "Run $RunId released $released, not $Tag" }

$tagCommit = & $commitOf $released
if($tagCommit -cne $commit){ throw "$released is on $(if($tagCommit){ $tagCommit }else{ 'no commit, as there''s no such tag' }), but run $RunId built $commit, so the tag has moved since, or the run didn't make that release" }

[PSCustomObject]@{
    RunId = $RunId
    Branch = $branch
    Commit = $commit
    Tag = $released
    PackageFolder = $folders['release-package']
    IdentityPath = $identityPath
    Tags = $tags
}
