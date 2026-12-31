# NOTE: This lives in the dedicated /tests folder as the scripts under test are resource templates,
# and neither source/resource nor its tests are discovered alongside functions. PackageSigning.Tests.ps1 tests the
# signing itself, which comes after it.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scripts = join-path -path $projectRoot -childPath 'source/resource/scripts'
    $prepareScript = join-path -path $scripts -childPath 'signing/Initialize-MFPackageSigning.ps1'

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
}

Describe 'Initialize-MFPackageSigning' {
    BeforeEach{
        $folder = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $package = Join-Path $folder 'SignModule.1.7.0.nupkg'
        $copy = @{ PackagePath = $package; ModuleName = 'SignModule'; Destination = Join-Path $folder 'out' }
    }

    It 'keeps the name and version of <Version>, and adds a Signed tag in each place that has tags' -ForEach @(
        @{ Version = '1.7.0'; Number = '1.7.0'; Label = $null }
        @{ Version = '1.7.0-prev003'; Number = '1.7.0'; Label = 'prev003' }
    ) {
        $copy.PackagePath = $package = Join-Path $folder "SignModule.$Version.nupkg"
        & $newPackage $package (& $moduleFiles $Version)
        $result = & $prepareScript @copy
        Split-Path -Path $result.PackagePath -Leaf | Should -BeExactly "SignModule.$Version.nupkg"
        $result.SHA256 | Should -Be (& $hashOf $result.PackagePath)
        $manifest = & $manifestOf $result.PackagePath
        $manifest.ModuleVersion | Should -BeExactly $Number
        $manifest.PrivateData.PSData.Prerelease | Should -Be $Label
        $manifest.PrivateData.PSData.Tags | Should -Be 'Signed'
        $files = & $readPackage $result.PackagePath
        & $textOf $files['SignModule.nuspec'] | Should -BeLike "*<version>$Version</version>*<tags>PSModule Signed</tags>*"
        & $textOf $files[$propertyName] | Should -BeLike "*<version>$Version</version><keywords>PSModule Signed</keywords>*"
    }

    It 'adds no second tag to a module that''s tagged Signed itself' {
        $files = & $moduleFiles
        $files['SignModule.psd1'] = $files['SignModule.psd1'].Replace('# Tags = @()', "Tags = 'Signed', 'One'")
        $files['SignModule.nuspec'] = $files['SignModule.nuspec'].Replace('<tags>PSModule</tags>', '<tags>PSModule Signed One</tags>')
        & $newPackage $package $files
        $result = & $prepareScript @copy
        (& $manifestOf $result.PackagePath).PrivateData.PSData.Tags | Should -Be 'Signed', 'One'
        & $textOf (& $readPackage $result.PackagePath)['SignModule.nuspec'] | Should -BeLike '*<tags>PSModule Signed One</tags>*'
    }

    It 'leaves everything else as it was, byte for byte, and the package it copied' {
        & $newPackage $package (& $moduleFiles) -Mark
        $original = & $hashOf $package
        $before = & $readPackage $package
        $result = & $prepareScript @copy
        $after = & $readPackage $result.PackagePath
        & $hashOf $package | Should -Be $original
        @($after.Keys | Sort-Object) | Should -Be @($before.Keys | Sort-Object)
        $changed = @($after.Keys | Where-Object { $after[$_] -cne $before[$_] })
        $changed | Should -HaveCount 3
        $result.Changed | Sort-Object | Should -Be @($changed | Sort-Object)
        #In the manifest, only those lines, with its byte order mark kept
        $lines = { param([string]$Base64) (& $textOf $Base64) -split "`n" }
        $difference = Compare-Object (& $lines $before['SignModule.psd1']) (& $lines $after['SignModule.psd1'])
        @($difference | Where-Object SideIndicator -eq '=>').InputObject.Trim() | Should -Be "Tags = @('Signed')"
        @($difference | Where-Object SideIndicator -eq '<=') | Should -HaveCount 0
        $after['SignModule.psd1'] | Should -Match '^77u'
    }

    It 'adds a byte order mark to a script with characters outside ASCII, so its signature reads the same everywhere' {
        & $newPackage $package (& $moduleFiles)
        $before = & $readPackage $package
        $result = & $prepareScript @copy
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
        $result = & $prepareScript @copy
        $result.MarkAdded | Should -Be 'SignModule.psd1'
        $after = & $readPackage $result.PackagePath
        $after['SignModule.psd1'] | Should -Match '^77u'
        & $textOf $after['resource/data.txt'] | Should -BeExactly "caf$([char]0xE9)"
        (& $manifestOf $result.PackagePath).ModuleVersion | Should -Be '1.7.0'
    }

    It 'adds none to a file that has one' {
        & $newPackage $package (& $moduleFiles) -Mark
        (& $prepareScript @copy).MarkAdded | Should -HaveCount 0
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
        { & $prepareScript @copy } | Should -Throw '*SignModule.psm1 has characters outside ASCII but isn''t UTF-8*'
        @(Get-ChildItem -Path $copy.Destination -File -ErrorAction Ignore) | Should -HaveCount 0
    }

    It 'makes the same files each time, so another job can check them' {
        & $newPackage $package (& $moduleFiles)
        $first = & $readPackage (& $prepareScript @copy).PackagePath
        $copy.Destination = Join-Path $folder 'again'
        $second = & $readPackage (& $prepareScript @copy).PackagePath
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
        (& $manifestOf (& $prepareScript @copy).PackagePath).PrivateData.PSData.Tags | Should -Be $Expected
    }

    It 'adds the tags where a package has none' {
        $files = & $moduleFiles
        $files['SignModule.nuspec'] = $files['SignModule.nuspec'].Replace('<tags>PSModule</tags>', '')
        & $newPackage $package $files
        & $textOf (& $readPackage (& $prepareScript @copy).PackagePath)['SignModule.nuspec'] | Should -Match '<tags>Signed</tags>\s*</metadata>'
    }

    It 'stops, writing nothing, when <Name>' -ForEach @(
        @{ Name = 'the manifest runs code'; Change = { $files['SignModule.psd1'] = "@{ ModuleVersion = (Get-Date); PrivateData = @{ PSData = @{} } }" }; Expected = '*' }
        @{ Name = 'the manifest has nowhere for tags'; Change = { $files['SignModule.psd1'] = "@{ ModuleVersion = '1.7.0' }" }; Expected = '*has no PrivateData.PSData*' }
        @{ Name = 'there''s no manifest'; Change = { $files.Remove('SignModule.psd1') }; Expected = '*doesn''t have SignModule.psd1*' }
    ) {
        $files = & $moduleFiles
        . $Change
        & $newPackage $package $files
        { & $prepareScript @copy } | Should -Throw $Expected
        @(Get-ChildItem -Path $copy.Destination -File -ErrorAction Ignore) | Should -HaveCount 0
    }

    It 'won''t write over the package it was given' {
        & $newPackage $package (& $moduleFiles)
        $original = & $hashOf $package
        $copy.Destination = $folder
        { & $prepareScript @copy } | Should -Throw '*would replace the package*'
        & $hashOf $package | Should -Be $original
    }
}
