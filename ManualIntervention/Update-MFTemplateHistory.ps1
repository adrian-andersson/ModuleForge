#Writes source/resource/templateHistory.psd1: for each file ModuleForge copies into projects, the hash of every version of
#it ModuleForge has released, and the first and last releases that had it. Get-MFProjectTemplate reads it to tell an outdated copy
#of a template from a customised one.
#
#Build and Release runs it before each build, so every release ships the history of all the releases before it. The
#committed copy is for running ModuleForge from source, and can fall behind: refresh it whenever it's convenient with
#    ./ManualIntervention/Update-MFTemplateHistory.ps1
#-Check says whether every version in the file is right for the tags, as tests/TemplateHistory.Tests.ps1 checks.
#Releases it doesn't have yet are fine.
[CmdletBinding()]
param(
    #Say whether every version in the file is right for the tags, without writing it
    [switch]$Check
)

$repositoryRoot = Split-Path -Path $PSScriptRoot -Parent
$sourcePath = Join-Path -Path $repositoryRoot -ChildPath 'source'
foreach($name in 'ConvertTo-MFSemver','ConvertTo-MFTemplateProjectPath','Get-MFTemplateHash')
{
    . (Get-ChildItem -Path $sourcePath -Recurse -Filter "$name.ps1").FullName
}
$historyPath = Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'templateHistory.psd1'

Push-Location -Path $repositoryRoot
try{
    #Released versions only, oldest first, so each hash is recorded against the first version that had it
    $releases = @(git tag --list | ForEach-Object {
        $version = ConvertTo-MFSemver -InputObject $_
        if($version){ [PSCustomObject]@{ Tag = $_; Version = $version } }
    } | Sort-Object -Property Version)
    if(!$releases){ throw 'No release tags found. Fetch them with: git fetch --tags' }

    $history = @{}
    $blobHashes = @{}
    $blobFile = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfTemplateBlob-$([guid]::NewGuid().Guid)"
    try{
        #Each release's templates first, so every version's content can then be read in one git call
        $releaseFiles = @{}
        foreach($release in $releases)
        {
            #Each line: <mode> blob <object>`t<path>
            $releaseFiles[$release.Tag] = @(foreach($line in git ls-tree -r $release.Tag -- source/resource)
            {
                if($line -notmatch '^\d+ blob (?<object>[0-9a-f]+)\t(?<path>.+)$'){ continue }
                $mapped = ConvertTo-MFTemplateProjectPath -ResourcePath ($Matches.path -replace '^source/resource/', '')
                if($mapped){ [PSCustomObject]@{ Object = $Matches.object; ProjectPath = $mapped.ProjectPath; Optional = $mapped.Optional; Variant = $mapped.Variant } }
            })
        }

        #The same file at many releases is one object, so each is hashed once. One git call gives them all, as a call
        #for each takes most of the time: for each object, a line of <object> blob <size>, its content, then a line feed.
        #PowerShell 7.4 and newer keep a native command's bytes when redirecting to a file
        $objects = @($releaseFiles.Values | ForEach-Object { $_.Object } | Sort-Object -Unique)
        $batchFile = "$blobFile.batch"
        $objects | git cat-file --batch > $batchFile
        $bytes = [IO.File]::ReadAllBytes($batchFile)
        $at = 0
        while($at -lt $bytes.Length)
        {
            $lineEnd = [Array]::IndexOf($bytes, [byte]10, $at)
            $header = [Text.Encoding]::ASCII.GetString($bytes, $at, $lineEnd - $at)
            $object, $type, $size = $header -split ' '
            if($type -ne 'blob'){ throw "git gave '$header' where a template's content was expected" }
            $stream = [IO.File]::Create($blobFile)
            try{ $stream.Write($bytes, $lineEnd + 1, [int]$size) }finally{ $stream.Dispose() }
            $blobHashes[$object] = Get-MFTemplateHash -Path $blobFile
            $at = $lineEnd + 1 + [int]$size + 1
        }

        foreach($release in $releases)
        {
            $files = $releaseFiles[$release.Tag]
            foreach($file in $files)
            {
                $object = $file.Object
                #A .example beside a plain template for the same path is a second choice for it, such as the detailed pull
                #request template, so it keeps its own history, and an outdated copy is updated to the same choice
                $key = $file.ProjectPath
                if($file.Variant){ $key = "$key|$($file.Variant)" } #releaseModule.yml for another ReleaseBehaviour, for the same reason
                elseif($file.Optional -and $files.Where({ $_.ProjectPath -eq $file.ProjectPath -and !$_.Optional }, 'First')){ $key = "$key|alternative" }
                $mapped = [PSCustomObject]@{ ProjectPath = $key }

                if(!$blobHashes.ContainsKey($object)){ throw "git gave no content for $object, a template in $($release.Tag)" }
                $hash = $blobHashes[$object]
                if(!$history.ContainsKey($mapped.ProjectPath)){ $history[$mapped.ProjectPath] = @{} }
                #The first and last releases that had this version of the template. Releases are oldest first, so the
                #last one seen is the last that had it
                if($history[$mapped.ProjectPath].ContainsKey($hash))
                {
                    $history[$mapped.ProjectPath][$hash][1] = "$($release.Version)"
                }else{
                    $history[$mapped.ProjectPath][$hash] = @("$($release.Version)", "$($release.Version)")
                }
            }
        }
    }finally{
        Remove-Item -LiteralPath $blobFile, "$blobFile.batch" -ErrorAction Ignore
    }
}finally{
    Pop-Location
}

#Sorted, so the file only changes when the history does
$lines = [Collections.Generic.List[string]]::new()
$lines.Add('#Generated by ManualIntervention/Update-MFTemplateHistory.ps1, from the release tags. Do not edit by hand.')
$lines.Add('#For each path a project gets a template at, the hash of each released version of it, and the first and last releases that had it')
$lines.Add('@{')
foreach($projectPath in $history.Keys | Sort-Object)
{
    $lines.Add("    '$projectPath' = @{")
    foreach($entry in $history[$projectPath].GetEnumerator() | Sort-Object -Property @{ Expression = { [semver]$_.Value[0] } }, Key)
    {
        $lines.Add("        '$($entry.Key)' = '$($entry.Value[0])', '$($entry.Value[1])'")
    }
    $lines.Add('    }')
}
$lines.Add('}')
$text = ($lines -join "`r`n") + "`r`n"

if($Check)
{
    #Compares each template version and the first release that had it, not the last release, which only moves on as
    #releases leave a template as it was, and nothing reads. Versions from releases the file doesn't have yet are fine, as
    #Build and Release regenerates it. A version no release had, or recorded against the wrong first release, is not
    $describe = {
        param([hashtable]$History)
        @(foreach($path in $History.Keys){ foreach($hash in $History[$path].Keys){ "$path|$hash|$(@($History[$path][$hash])[0])" } }) | Sort-Object
    }
    $saved = if(Test-Path -LiteralPath $historyPath){ Import-PowerShellDataFile -LiteralPath $historyPath }else{ @{} }
    $differences = @(Compare-Object -ReferenceObject @(& $describe $history) -DifferenceObject @(& $describe $saved))
    #A loop, as .InputObject on an empty collection gives $null, which @() counts as one
    $wrong = @(foreach($difference in $differences){ if($difference.SideIndicator -eq '=>'){ $difference.InputObject } })
    $notYet = @($differences.Where({ $_.SideIndicator -eq '<=' })).Count
    if($notYet){ Write-Verbose "$notYet template versions from later releases aren't in $historyPath yet. Build and Release adds them" }
    if($wrong){ Write-Warning "$historyPath has template versions no release had, or the wrong first release for them: $($wrong -join ', '). Run ./ManualIntervention/Update-MFTemplateHistory.ps1" }
    return $wrong.Count -eq 0
}

[IO.File]::WriteAllText($historyPath, $text)
Write-Information "Wrote the history of $($history.Count) templates, across $($releases.Count) releases, to $historyPath" -InformationAction Continue
