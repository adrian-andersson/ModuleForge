# NOTE: This lives in the dedicated /tests folder as the scripts under test are resource templates,
# and neither source/resource nor its tests are discovered alongside functions. PackageSigning.Tests.ps1 tests the
# signing itself: these come before it, and decide what may be signed.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scripts = join-path -path $projectRoot -childPath 'source/resource/scripts'
    $copyScript = join-path -path $scripts -childPath 'signing/Copy-MFPackageVersion.ps1'
    $sourceScript = join-path -path $scripts -childPath 'signing/Test-MFSigningSource.ps1'
    $runScript = join-path -path $scripts -childPath 'signing/Get-MFSigningRun.ps1'

    $commit = 'ab' * 20
    $repository = 'https://github.com/owner/SignModule'
    $hashOf = { param([string]$Path) (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLower() }

    #A package as Build and Release makes it, with the files a .nupkg has of its own
    $propertyName = 'package/services/metadata/core-properties/0123.psmdcp'
    $moduleFiles = {
        param([string]$Version = '1.7.0', [string]$RunId = '42')
        $semver = [semver]$Version
        $label = if($semver.PreReleaseLabel){ "Prerelease = '$($semver.PreReleaseLabel)'" }else{ "# Prerelease = ''" }
        [ordered]@{
            'SignModule.psd1' = "#A comment, kept`n@{`n    RootModule = 'SignModule.psm1'`n    ModuleVersion = '$($semver.Major).$($semver.Minor).$($semver.Patch)' #And this one`n    PrivateData = @{`n        PSData = @{`n            # Tags = @()`n            $label`n            ReleaseNotes = '# Notes`nwith ModuleVersion = ''9.9.9'' and it''s quoted'`n        }`n        ModuleForge = @{`n            Version = '1.7.0'`n            Source = @{ Commit = '$commit'; RunId = '$RunId'; Repository = '$repository' }`n        }`n    }`n}`n"
            'SignModule.psm1' = "<#`nModule built with ModuleForge`n`tSource Commit: $commit`n`tSource RunId: $RunId`n#>`nfunction Get-Thing { 'caf$([char]0xE9)' }`n"
            'resource/data.txt' = 'data'
            'SignModule.nuspec' = "<package><metadata><id>SignModule</id><version>$Version</version><releaseNotes>&lt;version&gt;9.9.9</releaseNotes><tags>PSModule</tags></metadata></package>"
            '[Content_Types].xml' = '<Types />'
            '_rels/.rels' = '<Relationships />'
            $propertyName = "<coreProperties><version>$Version</version><keywords>PSModule</keywords></coreProperties>"
        }
    }
    $newPackage = {
        param([string]$Path, [Collections.IDictionary]$File, [switch]$Mark)
        $null = New-Item -ItemType Directory -Path (Split-Path -Path $Path -Parent) -Force
        Remove-Item -LiteralPath $Path -ErrorAction SilentlyContinue
        $zip = [IO.Compression.ZipFile]::Open($Path, 'Create')
        try{
            foreach($name in $File.Keys)
            {
                $stream = $zip.CreateEntry($name).Open()
                try{
                    [byte[]]$bytes = [Text.UTF8Encoding]::new([bool]$Mark).GetPreamble() + [Text.UTF8Encoding]::new($false).GetBytes($File[$name])
                    $stream.Write($bytes, 0, $bytes.Length)
                }finally{
                    $stream.Dispose()
                }
            }
        }finally{
            $zip.Dispose()
        }
    }
    #Each file in a package, as base64, so a byte order mark or a line ending that changed shows
    $readPackage = {
        param([string]$Path)
        $found = [ordered]@{}
        $zip = [IO.Compression.ZipFile]::OpenRead($Path)
        try{
            foreach($entry in $zip.Entries)
            {
                $memory = [IO.MemoryStream]::new()
                $stream = $entry.Open()
                try{ $stream.CopyTo($memory); $found[$entry.FullName] = [Convert]::ToBase64String($memory.ToArray()) }finally{ $stream.Dispose(); $memory.Dispose() }
            }
        }finally{
            $zip.Dispose()
        }
        $found
    }
    $textOf = { param([string]$Base64) [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Base64)) }
    $manifestOf = {
        param([string]$Path)
        $file = Join-Path $TestDrive "$([guid]::NewGuid().ToString('n')).psd1"
        [IO.File]::WriteAllText($file, (& $textOf (& $readPackage $Path)['SignModule.psd1']))
        Import-PowerShellDataFile -LiteralPath $file
    }

    #What a Build and Release run leaves: the package, release.json, bom.json and the change log, and release.json again
    $newRelease = {
        param([string]$Folder, [string]$Version = '1.7.0', [Collections.IDictionary]$File)
        if(!$File){ $File = & $moduleFiles $Version }
        $package = Join-Path $Folder "package/SignModule.$Version.nupkg"
        & $newPackage $package $File
        Set-Content -LiteralPath (Join-Path $Folder 'package/changelog.md') -Value '# Changes'
        $sbom = & (Join-Path $scripts 'signing/New-MFReleaseSbom.ps1') -PackagePath $package -ModuleName SignModule -Path (Join-Path $Folder 'package/bom.json')
        $sha = [Security.Cryptography.SHA256]
        $identitySplat = @{
            Path = Join-Path $Folder 'package/release.json'; SbomPath = $sbom.Path; ModuleName = 'SignModule'; Version = $Version; Commit = $commit
            PackageName = "SignModule.$Version.nupkg"; PackageSHA256 = & $hashOf $package; PackagePath = $package
            Psd1SHA256 = [Convert]::ToHexString($sha::HashData([Text.Encoding]::UTF8.GetBytes($File['SignModule.psd1'])))
            Psm1SHA256 = [Convert]::ToHexString($sha::HashData([Text.Encoding]::UTF8.GetBytes($File['SignModule.psm1'])))
            ChangeLogSHA256 = & $hashOf (Join-Path $Folder 'package/changelog.md'); Repository = $repository; RunId = '42'; RunAttempt = '1'
        }
        $identity = & (Join-Path $scripts 'signing/New-MFReleaseIdentity.ps1') @identitySplat
        $null = New-Item -ItemType Directory -Path (Join-Path $Folder 'identity') -Force
        Copy-Item -LiteralPath $identitySplat.Path -Destination (Join-Path $Folder 'identity')
        $assets = @{}
        foreach($name in "SignModule.$Version.nupkg", 'release.json', 'bom.json'){ $assets[$name] = & $hashOf (Join-Path $Folder "package/$name") }
        @{
            Folder = Join-Path $Folder 'package'; IdentityPath = Join-Path $Folder 'identity/release.json'; ModuleName = 'SignModule'; RunId = '42'; Commit = $commit
            ExistingTag = @('v1.6.0', "v$Version"); AssetSHA256 = $assets
            #As Build and Release writes them, with the space it leaves at the end of a line
            ReleaseNotes = "# Changes`n### $([char]::ConvertFromUtf32(0x1F510)) SHA256 Checksums`nSignModule.psd1: $($identity.Psd1SHA256) `nSignModule.psm1: $($identity.Psm1SHA256) `r`nEvery file, as one hash: $($identity.ContentSHA256)"
        }
    }
}

Describe 'Copy-MFPackageVersion' {
    BeforeEach{
        $folder = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $package = Join-Path $folder 'SignModule.1.7.0.nupkg'
        $copy = @{ PackagePath = $package; ModuleName = 'SignModule'; Version = '1.7.1'; SignedFrom = 'v1.7.0'; Destination = Join-Path $folder 'out' }
    }

    It 'gives a <From> package version <To>, in each place that has it' -ForEach @(
        @{ From = '1.7.0'; To = '1.7.1'; Number = '1.7.1'; Label = $null }
        @{ From = '1.7.0-prev003'; To = '1.7.0-prev004'; Number = '1.7.0'; Label = 'prev004' }
    ) {
        & $newPackage $package (& $moduleFiles $From)
        $copy.Version = $To
        $copy.SignedFrom = "v$From"
        $result = & $copyScript @copy
        Split-Path -Path $result.PackagePath -Leaf | Should -BeExactly "SignModule.$To.nupkg"
        $result.SHA256 | Should -Be (& $hashOf $result.PackagePath)
        $manifest = & $manifestOf $result.PackagePath
        $manifest.ModuleVersion | Should -BeExactly $Number
        $manifest.PrivateData.PSData.Prerelease | Should -Be $Label
        $manifest.PrivateData.PSData.Tags | Should -Be 'Signed'
        $manifest.PrivateData.ModuleForge.SignedFrom | Should -BeExactly "v$From"
        $files = & $readPackage $result.PackagePath
        & $textOf $files['SignModule.nuspec'] | Should -BeLike "*<version>$To</version>*<tags>PSModule Signed</tags>*"
        & $textOf $files[$propertyName] | Should -BeLike "*<version>$To</version><keywords>PSModule Signed</keywords>*"
    }

    It 'leaves everything else as it was, byte for byte, and the package it copied' {
        & $newPackage $package (& $moduleFiles) -Mark
        $original = & $hashOf $package
        $before = & $readPackage $package
        $result = & $copyScript @copy
        $after = & $readPackage $result.PackagePath
        & $hashOf $package | Should -Be $original
        @($after.Keys | Sort-Object) | Should -Be @($before.Keys | Sort-Object)
        $changed = @($after.Keys | Where-Object { $after[$_] -cne $before[$_] })
        $changed | Should -HaveCount 3
        $result.Changed | Sort-Object | Should -Be @($changed | Sort-Object)
        #In the manifest, only those lines, with its byte order mark kept
        $lines = { param([string]$Base64) (& $textOf $Base64) -split "`n" }
        $difference = Compare-Object (& $lines $before['SignModule.psd1']) (& $lines $after['SignModule.psd1'])
        @($difference | Where-Object SideIndicator -eq '=>').InputObject.Trim() | Should -Be "ModuleVersion = '1.7.1' #And this one", "Tags = @('Signed')", "SignedFrom = 'v1.7.0'"
        @($difference | Where-Object SideIndicator -eq '<=') | Should -HaveCount 1
        $after['SignModule.psd1'] | Should -Match '^77u'
    }

    It 'adds a byte order mark to a script with characters outside ASCII, so its signature reads the same everywhere' {
        & $newPackage $package (& $moduleFiles)
        $before = & $readPackage $package
        $result = & $copyScript @copy
        $after = & $readPackage $result.PackagePath
        $result.MarkAdded | Should -Be 'SignModule.psm1'
        $result.Changed | Should -Contain 'SignModule.psm1'
        [Convert]::ToHexString([Convert]::FromBase64String($after['SignModule.psm1'])) | Should -BeExactly "EFBBBF$([Convert]::ToHexString([Convert]::FromBase64String($before['SignModule.psm1'])))"
        #All ASCII, so it reads the same without one
        $after['SignModule.psd1'] | Should -Not -Match '^77u'
        $after['resource/data.txt'] | Should -BeExactly $before['resource/data.txt']
    }

    It 'adds one to a manifest that needs it, and to nothing that isn''t signed' {
        $files = & $moduleFiles
        $files['SignModule.psd1'] = $files['SignModule.psd1'].Replace('#A comment, kept', "#Ren$([char]0xE9)")
        $files['SignModule.psm1'] = $files['SignModule.psm1'].Replace([string][char]0xE9, 'e')
        $files['resource/data.txt'] = "caf$([char]0xE9)"
        & $newPackage $package $files
        $result = & $copyScript @copy
        $result.MarkAdded | Should -Be 'SignModule.psd1'
        $after = & $readPackage $result.PackagePath
        $after['SignModule.psd1'] | Should -Match '^77u'
        & $textOf $after['resource/data.txt'] | Should -BeExactly "caf$([char]0xE9)"
        (& $manifestOf $result.PackagePath).ModuleVersion | Should -Be '1.7.1'
    }

    It 'adds none to a file that has one' {
        & $newPackage $package (& $moduleFiles) -Mark
        (& $copyScript @copy).MarkAdded | Should -HaveCount 0
    }

    It 'stops when a script has characters outside ASCII and isn''t UTF-8' {
        & $newPackage $package (& $moduleFiles)
        $zip = [IO.Compression.ZipFile]::Open($package, 'Update')
        try{
            $zip.GetEntry('SignModule.psm1').Delete()
            $stream = $zip.CreateEntry('SignModule.psm1').Open()
            try{ $stream.Write([Text.Encoding]::Latin1.GetBytes("'caf$([char]0xE9)'")) }finally{ $stream.Dispose() }
        }finally{
            $zip.Dispose()
        }
        { & $copyScript @copy } | Should -Throw '*SignModule.psm1 has characters outside ASCII but isn''t UTF-8*'
        @(Get-ChildItem -Path $copy.Destination -File -ErrorAction Ignore) | Should -HaveCount 0
    }

    It 'makes the same files each time, so another job can check them' {
        & $newPackage $package (& $moduleFiles)
        $first = & $readPackage (& $copyScript @copy).PackagePath
        $copy.Destination = Join-Path $folder 'again'
        $second = & $readPackage (& $copyScript @copy).PackagePath
        foreach($name in $first.Keys){ $second[$name] | Should -BeExactly $first[$name] }
    }

    It 'adds Signed to the tags a module has' -ForEach @(
        @{ Tags = "Tags = @('One', 'it''s two')"; Expected = @('One', 'it''s two', 'Signed') }
        @{ Tags = "Tags = 'One', 'Two'"; Expected = @('One', 'Two', 'Signed') }
        @{ Tags = "Tags = 'One'"; Expected = @('One', 'Signed') }
        @{ Tags = 'Tags = @()'; Expected = @('Signed') }
    ) {
        $files = & $moduleFiles
        $files['SignModule.psd1'] = $files['SignModule.psd1'].Replace('# Tags = @()', $Tags)
        & $newPackage $package $files
        (& $manifestOf (& $copyScript @copy).PackagePath).PrivateData.PSData.Tags | Should -Be $Expected
    }

    It 'adds the tags where a package has none' {
        $files = & $moduleFiles
        $files['SignModule.nuspec'] = $files['SignModule.nuspec'].Replace('<tags>PSModule</tags>', '')
        & $newPackage $package $files
        & $textOf (& $readPackage (& $copyScript @copy).PackagePath)['SignModule.nuspec'] | Should -Match '<tags>Signed</tags>\s*</metadata>'
    }

    It 'stops, writing nothing, when <Name>' -ForEach @(
        @{ Name = 'a stable release would become a prerelease'; Version = '1.7.1-prev001'; Change = {}; Expected = '*isn''t a prerelease, and 1.7.1-prev001 is*' }
        @{ Name = 'the version isn''t one'; Version = '1.7.1.1'; Change = {}; Expected = '*isn''t a semantic version*' }
        @{ Name = 'the .nuspec has another version'; Version = '1.7.1'; Change = { $files['SignModule.nuspec'] = $files['SignModule.nuspec'].Replace('<version>1.7.0', '<version>1.6.0') }; Expected = '*doesn''t have <version>1.7.0</version> once*' }
        @{ Name = 'the .nuspec has two versions'; Version = '1.7.1'; Change = { $files['SignModule.nuspec'] = $files['SignModule.nuspec'].Replace('</metadata>', '<version>1.7.0</version></metadata>') }; Expected = '*doesn''t have <version>1.7.0</version> once*' }
        @{ Name = 'the manifest runs code'; Version = '1.7.1'; Change = { $files['SignModule.psd1'] = "@{ ModuleVersion = (Get-Date); PrivateData = @{ PSData = @{} } }" }; Expected = '*' }
        @{ Name = 'there''s no manifest'; Version = '1.7.1'; Change = { $files.Remove('SignModule.psd1') }; Expected = '*doesn''t have SignModule.psd1*' }
    ) {
        $files = & $moduleFiles
        . $Change
        & $newPackage $package $files
        $copy.Version = $Version
        { & $copyScript @copy } | Should -Throw $Expected
        @(Get-ChildItem -Path $copy.Destination -File -ErrorAction Ignore) | Should -HaveCount 0
    }
}

Describe 'Test-MFSigningSource' {
    BeforeEach{
        $folder = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $release = & $newRelease $folder
    }

    It 'passes what was released, and says what it checked' {
        $result = & $sourceScript @release -Tag 'v1.7.0' -FailOnProblem
        $result.Problems | Should -BeNullOrEmpty
        $result.Passed | Should -BeTrue
        foreach($item in 'Tag', 'EveryFile', 'ManifestSource', 'Header', 'Run', 'Artifacts', 'ReleasePage', 'ReleaseFiles', 'Newest'){ $result.Checked | Should -Contain $item }
        $result.Identity.Tag | Should -Be 'v1.7.0'
    }

    It 'gives the signed copy of <Version> the version <Expected>' -ForEach @(
        @{ Version = '1.7.0'; Expected = '1.7.1' }
        @{ Version = '2.0.9'; Expected = '2.0.10' }
        @{ Version = '1.7.0-prev003'; Expected = '1.7.0-prev004' }
        @{ Version = '1.7.0-prev099'; Expected = '1.7.0-prev100' }
        @{ Version = '1.7.0-rc.v009'; Expected = '1.7.0-rc.v010' }
    ) {
        $release = & $newRelease (Join-Path $folder 'other') -Version $Version
        (& $sourceScript @release -FailOnProblem).NextVersion | Should -BeExactly $Expected
    }

    It 'won''t sign one that isn''t the newest: <Newer>' -ForEach @(
        @{ Newer = 'v1.7.1' }
        @{ Newer = 'v1.8.0-prev001' }
        @{ Newer = 'v1.7.1-prev001' }
        @{ Newer = 'v1.8.0+signed' }
    ) {
        $release.ExistingTag += $Newer
        (& $sourceScript @release).Problems | Should -Be "$Newer is newer than v1.7.0, and only the newest release can be signed, as its signed copy takes the next version. Run Build and Release again, and sign that"
        { & $sourceScript @release -FailOnProblem } | Should -Throw '*v1.7.0 can''t be signed:*is newer than v1.7.0*'
    }

    It 'says so when it''s signed already' {
        $release.ExistingTag += 'v1.7.1+signed'
        (& $sourceScript @release).Problems | Should -Be 'v1.7.0 is signed already, as v1.7.1+signed'
    }

    It 'takes no notice of tags that aren''t versions, or of older ones' {
        $release.ExistingTag += 'v9', 'latest', 'v1.6.9+signed', 'v1.7.0-prev009'
        (& $sourceScript @release).Problems | Should -BeNullOrEmpty
    }

    It 'finds a package changed after it was released' {
        $files = & $moduleFiles
        $files['SignModule.psm1'] += "Get-Date`n"
        & $newPackage (Join-Path $release.Folder 'SignModule.1.7.0.nupkg') $files
        $problems = "$((& $sourceScript @release).Problems)"
        $problems | Should -Match 'SignModule\.psm1 has SHA256'
        $problems | Should -Match 'SignModule\.1\.7\.0\.nupkg has SHA256'
        $problems | Should -Match 'SignModule\.1\.7\.0\.nupkg on the release page'
    }

    It 'finds a file added to the package, taken out of it, or changed under resource/' {
        $files = & $moduleFiles
        $files.Remove('resource/data.txt')
        $files['resource/extra.ps1'] = 'extra'
        & $newPackage (Join-Path $release.Folder 'SignModule.1.7.0.nupkg') $files
        $problems = "$((& $sourceScript @release).Problems)"
        $problems | Should -Match 'resource/extra\.ps1 is in .* but isn''t in the release'
        $problems | Should -Match 'resource/data\.txt is in the release, but isn''t in'
    }

    It 'finds a package and release.json swapped together, by the release page and what the run said' {
        $other = & $newRelease (Join-Path $folder 'other') -File (& { $files = & $moduleFiles; $files['resource/data.txt'] = 'swapped'; $files })
        $release.Folder = $other.Folder
        $release.IdentityPath = $other.IdentityPath
        $problems = (& $sourceScript @release).Problems
        $problems | Should -Contain 'The release page doesn''t give the checksum release.json has for every file'
        "$problems" | Should -Match 'release\.json on the release page has SHA256'
    }

    It 'finds <Name>' -ForEach @(
        @{ Name = 'another run'; Change = { $release.RunId = '43' }; Expected = 'release.json says run 42 made it, but it came from run 43' }
        @{ Name = 'another commit'; Change = { $release.Commit = 'cd' * 20 }; Expected = "release.json says it was built from $('ab' * 20), but run 42 built $('cd' * 20)" }
        @{ Name = 'another module'; Change = { $release.ModuleName = 'Other' }; Expected = 'release.json is for SignModule, not Other' }
        @{ Name = 'a changed SBOM'; Change = { Add-Content -LiteralPath (Join-Path $release.Folder 'bom.json') -Value ' ' }; Expected = 'bom.json has SHA256 *, but release.json has *' }
        @{ Name = 'a missing change log'; Change = { Remove-Item -LiteralPath (Join-Path $release.Folder 'changelog.md') }; Expected = 'changelog.md has SHA256 none, as it''s missing*' }
        @{ Name = 'two release.json files that differ'; Change = { Add-Content -LiteralPath $release.IdentityPath -Value ' ' }; Expected = 'The release.json handed over with the package isn''t the one*' }
        @{ Name = 'a checksum that''s only mentioned in the change log'; Change = { $release.ReleaseNotes = $release.ReleaseNotes -replace '(?m)^SignModule\.psm1:', 'fix: SignModule.psm1:' }; Expected = 'The release page doesn''t give the checksum release.json has for the .psm1' }
        @{ Name = 'a file missing from the release page'; Change = { $release.AssetSHA256.Remove('bom.json') }; Expected = 'The release page has no bom.json' }
        @{ Name = 'a tag that''s gone'; Change = { $release.ExistingTag = @('v1.6.0') }; Expected = 'There''s no tag v1.7.0' }
    ) {
        . $Change
        @((& $sourceScript @release).Problems | Where-Object { $_ -like $Expected }) | Should -HaveCount 1
    }

    It 'won''t sign a signed copy, or a release from before each file was recorded' {
        $json = Get-Content -LiteralPath $release.IdentityPath -Raw | ConvertFrom-Json -AsHashtable
        $json.Files = $null
        $json.Signed = $true
        foreach($path in $release.IdentityPath, (Join-Path $release.Folder 'release.json')){ $json | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $path }
        $problems = (& $sourceScript @release).Problems
        $problems | Should -Contain 'v1.7.0 is signed already'
        "$problems" | Should -Match 'doesn''t list its files'
    }

    It 'stops at a package with a file outside the module' {
        $files = & $moduleFiles
        $files['../outside.ps1'] = 'x'
        & $newPackage (Join-Path $release.Folder 'SignModule.1.7.0.nupkg') $files
        { & $sourceScript @release } | Should -Throw '*outside the module*'
    }
}

Describe 'Get-MFSigningRun' {
    BeforeAll{
        #Stands in for gh, which may not be installed, and answers from $github, what GitHub says about this repository
        function gh
        {
            $ghCalls.Add(($args -join ' '))
            $global:LASTEXITCODE = 0
            $answer = switch -Wildcard ($args -join ' ')
            {
                'api --paginate repos/{owner}/{repo}/tags*' { return $github.Tags }
                'api repos/{owner}/{repo}/commits/* --jq .sha' { return $commit }
                'run list *' { return '42' }
                'run download *' {
                    if($args[4] -in $github.Artifacts){ if($args[4] -eq 'release-identity'){ "{ ""Tag"": ""$($github.Released)"" }" | Set-Content -LiteralPath (Join-Path $args[6] 'release.json') } }
                    else{ $global:LASTEXITCODE = 1; 'no artifact matches any of the names or patterns provided' }
                    return
                }
                'api repos/{owner}/{repo}' { $github.Repository }
                'api repos/{owner}/{repo}/actions/runs/*' { if($github.Runs.Count -gt 1){ $github.Runs.Dequeue() }else{ $github.Runs.Peek() } }
                'api repos/{owner}/{repo}/compare/*' { @{ status = $github.Position } }
                'api repos/{owner}/{repo}/commits/*' { @{ sha = $github.TagCommit } }
                'api repos/{owner}/{repo}/releases/tags/*' { $github.Page }
            }
            if($null -eq $answer){ $global:LASTEXITCODE = 1; 'HTTP 404' }else{ $answer | ConvertTo-Json -Depth 5 }
        }
        Mock -CommandName Start-Sleep -MockWith {}
    }

    BeforeEach{
        $ghCalls = [Collections.Generic.List[string]]::new()
        $goodRun = @{ status = 'completed'; conclusion = 'success'; event = 'workflow_dispatch'; path = '.github/workflows/buildandrelease.yml'; head_branch = 'main'; head_sha = $commit; head_repository = @{ id = 7 } }
        $github = @{
            Repository = @{ id = 7; default_branch = 'main' }
            Tags = 'v1.7.0-prev003', 'v1.7.0', 'v1.6.0', 'v1.6.1+signed', 'other'
            Runs = [Collections.Generic.Queue[object]]::new()
            Position = 'behind'
            TagCommit = $commit
            Released = 'v1.7.0'
            Artifacts = 'release-package', 'release-identity'
            Page = @{ draft = $false; body = 'notes'; assets = @(@{ name = 'release.json'; digest = "sha256:$('c1' * 32)" }) }
        }
        $github.Runs.Enqueue($goodRun)
        $destination = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
    }

    It 'returns what the run made, and what GitHub says about the release' {
        $result = & $runScript -RunId '42' -Destination $destination
        $result.RunId | Should -Be '42'
        $result.Tag | Should -Be 'v1.7.0'
        $result.Commit | Should -Be $commit
        $result.Branch | Should -Be 'main'
        $result.ReleaseNotes | Should -Be 'notes'
        $result.AssetSHA256['release.json'] | Should -Be ('c1' * 32)
        $result.Tags | Should -Be 'v1.7.0-prev003', 'v1.7.0', 'v1.6.0', 'v1.6.1+signed'
        Test-Path -LiteralPath $result.IdentityPath | Should -BeTrue
    }

    It 'finds the run from a tag, and takes the newest release that isn''t signed when it''s given nothing' {
        (& $runScript -Tag 'v1.7.0' -Destination $destination).RunId | Should -Be '42'
        $github.Tags += 'v1.7.1+signed'
        (& $runScript -Destination $destination).Tag | Should -Be 'v1.7.0'
        $ghCalls | Should -Contain 'api repos/{owner}/{repo}/commits/v1.7.0 --jq .sha'
    }

    It 'waits for a run that''s still finishing, as Build and Release starts signing as its last step' {
        $github.Runs.Clear()
        $github.Runs.Enqueue(@{ status = 'in_progress'; path = $goodRun.path })
        $github.Runs.Enqueue(@{ status = 'in_progress'; path = $goodRun.path })
        $github.Runs.Enqueue($goodRun)
        (& $runScript -RunId '42' -Destination $destination).Tag | Should -Be 'v1.7.0'
        Should -Invoke -CommandName Start-Sleep -Times 2 -Exactly
    }

    It 'won''t trust a run that <Name>, and downloads nothing from it' -ForEach @(
        @{ Name = 'is of another workflow'; Run = @{ path = '.github/workflows/evil.yml' }; Expected = '*ran .github/workflows/evil.yml, not Build and Release*' }
        @{ Name = 'is of a workflow with a longer name'; Run = @{ path = '.github/workflows/buildandrelease.yml.evil.yml' }; Expected = '*not Build and Release*' }
        @{ Name = 'was started by a pull request'; Run = @{ event = 'pull_request' }; Expected = '*started by pull_request*' }
        @{ Name = 'came from a fork'; Run = @{ head_repository = @{ id = 8 } }; Expected = '*code from another repository*' }
        @{ Name = 'failed'; Run = @{ conclusion = 'failure' }; Expected = '*ended as failure, not success*' }
        @{ Name = 'came from a branch nobody reviewed'; Run = @{ head_branch = 'feat/forged' }; Expected = '*ran from feat/forged, and only main can release a version to sign*' }
        @{ Name = 'came from a branch that differs only in case'; Run = @{ head_branch = 'Main' }; Expected = '*ran from Main*' }
    ) {
        foreach($key in $Run.Keys){ $goodRun[$key] = $Run[$key] }
        { & $runScript -RunId '42' -Destination $destination } | Should -Throw $Expected
        $ghCalls | Where-Object { $_ -like 'run download*' } | Should -BeNullOrEmpty
    }

    It 'won''t trust a commit that isn''t part of the branch the run names: <Position>' -ForEach @(
        @{ Position = 'ahead' }
        @{ Position = 'diverged' }
    ) {
        $github.Position = $Position
        { & $runScript -RunId '42' -Destination $destination } | Should -Throw "*which isn't part of main*"
        $ghCalls | Where-Object { $_ -like 'run download*' } | Should -BeNullOrEmpty
    }

    It 'takes the branches limitReleasesToBranches allows, wildcards included, in place of the default branch' {
        $goodRun.head_branch = 'release/1.7'
        (& $runScript -RunId '42' -AllowedBranch 'release/*' -Destination $destination).Branch | Should -Be 'release/1.7'
        $ghCalls | Should -Contain "api repos/{owner}/{repo}/compare/release%2F1.7...$commit"
        $goodRun.head_branch = 'main'
        { & $runScript -RunId '42' -AllowedBranch 'release/*' -Destination $destination } | Should -Throw '*only release/* can release*'
    }

    It 'takes a run another repository started only where -AllowedEvent says so, and never one a pull request did' {
        $goodRun.event = 'repository_dispatch'
        { & $runScript -RunId '42' -Destination $destination } | Should -Throw '*started by repository_dispatch, and only workflow_dispatch can release a version to sign*'
        (& $runScript -RunId '42' -AllowedEvent workflow_dispatch, repository_dispatch -Destination $destination).Tag | Should -Be 'v1.7.0'
        { & $runScript -RunId '42' -AllowedEvent pull_request -Destination $destination } | Should -Throw '*AllowedEvent*'
    }

    It 'gives up on a run that never finishes' {
        $goodRun.status = 'in_progress'
        { & $runScript -RunId '42' -WaitMinutes 0 -Destination $destination } | Should -Throw '*still in_progress after 0 minutes, so nothing was signed*re-run this job'
    }

    It 'stops when <Name>' -ForEach @(
        @{ Name = 'the tag has moved'; Change = { $github.TagCommit = 'cd' * 20 }; Expected = '*the tag has moved since*' }
        @{ Name = 'the run released another tag'; Change = { $github.Released = 'v1.6.0' }; Expected = '*Run 42 released v1.6.0, not v1.7.0*' }
        @{ Name = 'the run made no release'; Change = { $github.Artifacts = @('release-package') }; Expected = '*no release-identity artifact*dry run*' }
        @{ Name = 'the release is a draft'; Change = { $github.Page.draft = $true }; Expected = '*is a draft*' }
        @{ Name = 'there''s no release page'; Change = { $github.Page = $null }; Expected = '*GitHub didn''t give the release page of v1.7.0*' }
    ) {
        . $Change
        { & $runScript -RunId '42' -Tag 'v1.7.0' -Destination $destination } | Should -Throw $Expected
    }

    It 'refuses a tag or a run id that isn''t one, and a signed copy' {
        { & $runScript -RunId '4 2' -Destination $destination } | Should -Throw '*isn''t a run id*'
        { & $runScript -Tag '../x' -Destination $destination } | Should -Throw '*isn''t a release''s tag*'
        { & $runScript -Tag 'v1.6.1+signed' -Destination $destination } | Should -Throw '*is signed already*'
        $ghCalls | Should -BeNullOrEmpty
    }
}
