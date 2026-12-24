<#
    .SYNOPSIS
        Downloads release.json, a release's identity, from the Build and Release run that made it, on GitHub.

    .DESCRIPTION
        Build and Release uploads release.json as the release-identity artifact of the run that made the release.
        The workflows after it, such as Build Test, Docs Update and the PSGallery release, use this to download it,
        then Test-MFReleaseIdentity.ps1 to check it, so they work on that exact release rather than the newest in
        the list, which can be another release when two runs are close together.

        With -RunId, it downloads from that run: a workflow started by Build and Release knows which run it was.

        With only -Tag, as when the PSGallery release is started by hand, it finds the run: the successful Build and
        Release runs on the tag's commit, newest first, until one has a release.json for that tag. A commit alone
        isn't enough, as Promote to Stable rebuilds the last prerelease's commit.

        Returns the path of release.json, or nothing, with a warning, when there's none to find: a run from before
        release.json, a dry run, or an artifact that has expired. Uses gh, which needs GH_TOKEN with actions: read.
        Needs only PowerShell and gh: it does not import or depend on ModuleForge.

    .EXAMPLE
        $path = ./scripts/release-checks/Get-MFReleaseIdentity.ps1 -RunId $env:RUN_ID -Destination $env:RUNNER_TEMP/release-identity

        Downloads release.json from the run that started this workflow, and returns its path.

    .EXAMPLE
        $path = ./scripts/release-checks/Get-MFReleaseIdentity.ps1 -Tag v1.2.0 -Destination $env:RUNNER_TEMP/release-identity

        Finds the Build and Release run that released v1.2.0, and downloads its release.json.

    .OUTPUTS
        [string] - the path of release.json, or nothing

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([string])]
PARAM(
    #The Build and Release run that made the release
    [Parameter()]
    [string]$RunId,
    #The release's tag, such as v1.2.0, to find the run by when there's no run id
    [Parameter()]
    [string]$Tag,
    #The Build and Release workflow's file name, to find runs by
    [Parameter()]
    [string]$Workflow = 'buildandrelease.yml',
    #A folder to download into. Each run gets a folder of its own inside it
    [Parameter(Mandatory)]
    [string]$Destination
)

if(!$RunId -and !$Tag){ throw 'Give -RunId, or -Tag to find the run by' }
if($RunId -and $RunId -notmatch '^\d+$'){ throw "RunId '$RunId' isn't a run id" }

$runIds = if($RunId){
    @($RunId)
}else{
    #The commit the tag is on, then that commit's successful runs, newest first
    $commit = gh api "repos/{owner}/{repo}/commits/$([uri]::EscapeDataString($Tag))" --jq '.sha' 2>$null
    if($LASTEXITCODE -ne 0 -or "$commit" -notmatch '^[0-9a-f]{40}$')
    {
        Write-Warning "No commit found for tag $Tag, so there's no release.json to find"
        return
    }
    @(gh run list --workflow $Workflow --commit "$commit" --status success --limit 20 --json databaseId --jq '.[].databaseId' 2>$null)
}

foreach($id in $runIds | Where-Object { "$_" -match '^\d+$' })
{
    $folder = Join-Path -Path $Destination -ChildPath "$id"
    $null = New-Item -ItemType Directory -Path $folder -Force
    $null = gh run download "$id" --name release-identity --dir $folder 2>&1
    $path = Join-Path -Path $folder -ChildPath 'release.json'
    if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $path))
    {
        Write-Verbose "Run $id has no release-identity artifact"
        continue
    }
    if(!$RunId)
    {
        #Promote to Stable rebuilds a prerelease's commit, so the same commit can have made several releases
        $found = try{ (Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -ErrorAction Stop).Tag }catch{ $null }
        if($found -cne $Tag)
        {
            Write-Verbose "Run $id released $found, not $Tag"
            continue
        }
    }
    Write-Verbose "release.json from run $id"
    return $path
}

$where = if($RunId){ "run $RunId" }else{ "the $Workflow runs on the commit tagged $Tag" }
Write-Warning "No release.json in $where. Build and Release writes it from ModuleForge 1.6.0, and its artifact expires with the repository's retention setting"
