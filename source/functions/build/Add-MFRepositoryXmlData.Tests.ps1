[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Reference Current Path
    $currentPath = $(get-location).path

    #Load This File
    $fileName = ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $functionName = 'Add-MFRepositoryXmlData'
    . $fileName
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #Its source dependencies: one cleans the repository URI, one repacks the package. Throws if one is missing or found more than once
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name 'ConvertTo-MFSafeUri.ps1', 'Compress-MFPackageFolder.ps1'
    $dependencies.ForEach{ . $_ }
    #The real command, for a mock to call once it has failed
    $realRepack = Get-Command -Name 'Compress-MFPackageFolder'

    #Create a working folder under the project root (consistent with the other tests). Keeping all file IO
    #inside the repo workspace is also safer on locked-down CI runners than reaching into the system temp path.
    $repoXmlTestPath = join-path -path $TestDrive -childPath 'repoXmlTest'
    if(test-path $repoXmlTestPath){ remove-item $repoXmlTestPath -Recurse -Force -ErrorAction Ignore }
    $null = new-item -ItemType Directory -Path $repoXmlTestPath

    #The nuspec namespace the function reads via $nuSpecXml.package.namespaceURI
    $nuspecNamespace = 'http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd'

    #Build a minimal but valid .nupkg - a zip holding a .nuspec plus a dummy payload file.
    #A .nupkg is just a zip, so we can synthesise one without NuGet present.
    $packSource = join-path $repoXmlTestPath 'packSource'
    $null = new-item -ItemType Directory -Path $packSource

    $nuspecXmlText = @"
<?xml version="1.0" encoding="utf-8"?>
<package xmlns="$nuspecNamespace">
  <metadata>
    <id>TestModule</id>
    <version>1.0.0</version>
    <authors>Pester</authors>
    <description>Synthetic package for testing Add-MFRepositoryXmlData</description>
  </metadata>
</package>
"@
    $nuspecXmlText | Out-File -FilePath (join-path $packSource 'TestModule.nuspec') -Encoding utf8
    'dummy payload content' | Out-File -FilePath (join-path $packSource 'TestModule.psm1') -Encoding utf8

    $nupkgPath = join-path $repoXmlTestPath 'TestModule.1.0.0.nupkg'
    Compress-Archive -Path (join-path $packSource '*') -DestinationPath $nupkgPath -Force

    #Act - inject the repository data. -Force avoids the interactive Read-Host on the extraction folder.
    #An explicit -ExtractionPath inside the sandbox keeps the function from touching the system temp path.
    $extractionPath = join-path $repoXmlTestPath 'extract'
    Add-MFRepositoryXmlData -RepositoryUri 'https://github.com/test/repo' -NugetPackagePath $nupkgPath -Branch 'main' -Commit 'abc123' -ExtractionPath $extractionPath -Force

    #Read the repacked nupkg back to verify the injection survived the unpack -> edit -> repack round-trip
    $verifyPath = join-path $repoXmlTestPath 'verify'
    Expand-Archive -Path $nupkgPath -DestinationPath $verifyPath -Force
    $repackedNuspecFile = Get-ChildItem $verifyPath -Filter '*.nuspec' -Recurse | Select-Object -First 1
    [xml]$repackedNuspec = Get-Content $repackedNuspecFile.FullName -Raw
    $repackedFileNames = (Get-ChildItem $verifyPath -Recurse -File).Name
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the script directly, not from the module' {
        ($PSCommandPath -replace '\.tests\.ps1$','.ps1') | should -be $fileName
        (get-command $functionName).source | should -BeNullOrEmpty
    }
}

Describe 'Add-MFRepositoryXmlData' {

    It 'Should inject a repository element into the nuspec metadata' {
        $repackedNuspec.package.metadata.repository | Should -Not -BeNullOrEmpty
    }

    It 'Should set the repository type to git' {
        $repackedNuspec.package.metadata.repository.type | Should -Be 'git'
    }

    It 'Should set the repository url' {
        $repackedNuspec.package.metadata.repository.url | Should -Be 'https://github.com/test/repo'
    }

    It 'Should set the branch attribute when supplied' {
        $repackedNuspec.package.metadata.repository.branch | Should -Be 'main'
    }

    It 'Should set the commit attribute when supplied' {
        $repackedNuspec.package.metadata.repository.commit | Should -Be 'abc123'
    }

    It 'Should preserve the original package payload through the repack' {
        $repackedFileNames | Should -Contain 'TestModule.psm1'
    }

    It 'Should keep the files whose names start with a dot, which Linux and macOS count as hidden' {
        #A package as Publish-PSResource makes one, with its own _rels/.rels, of a module that ships a dotfile
        $dotSource = join-path $repoXmlTestPath 'dotSource'
        $null = new-item -ItemType Directory -Path (join-path $dotSource '_rels'), (join-path $dotSource 'resource')
        Copy-Item -Path (join-path $packSource '*') -Destination $dotSource
        Set-Content -Path (join-path $dotSource '_rels/.rels') -Value '<Relationships />' -NoNewline
        Set-Content -Path (join-path $dotSource 'resource/.settings') -Value 'a dotfile' -NoNewline
        $dotPackage = join-path $repoXmlTestPath 'DotModule.1.0.0.nupkg'
        #Not Compress-Archive, which would leave them out of this package before the function ever saw it
        [System.IO.Compression.ZipFile]::CreateFromDirectory($dotSource, $dotPackage)

        Add-MFRepositoryXmlData -RepositoryUri 'https://github.com/test/repo' -NugetPackagePath $dotPackage -Force

        $zip = [System.IO.Compression.ZipFile]::OpenRead($dotPackage)
        try{ $entryNames = @($zip.Entries.FullName) }finally{ $zip.Dispose() }
        $entryNames | Should -Contain '_rels/.rels'
        $entryNames | Should -Contain 'resource/.settings'
        $entryNames | Should -Contain 'TestModule.psm1'
        $entryNames | Should -Contain 'TestModule.nuspec'
    }

    It 'Should never publish credentials in the repository url' {
        $tokenPackage = join-path $repoXmlTestPath 'TokenModule.1.0.0.nupkg'
        Compress-Archive -Path (join-path $packSource '*') -DestinationPath $tokenPackage -Force
        Add-MFRepositoryXmlData -RepositoryUri 'https://user:ghp_secret@github.com/test/repo.git' -NugetPackagePath $tokenPackage -ExtractionPath (join-path $repoXmlTestPath 'extractToken') -Force
        $tokenVerify = join-path $repoXmlTestPath 'verifyToken'
        Expand-Archive -Path $tokenPackage -DestinationPath $tokenVerify -Force
        [xml]$tokenNuspec = Get-Content (Get-ChildItem $tokenVerify -Filter '*.nuspec' -Recurse | Select-Object -First 1).FullName -Raw
        $tokenNuspec.package.metadata.repository.url | Should -Be 'https://github.com/test/repo'
    }

    It 'Should use a new temp folder by default, and never prompt, even when run twice' {
        Mock Read-Host { throw 'Prompted for input' }
        $defaultPackage = join-path $repoXmlTestPath 'DefaultModule.1.0.0.nupkg'
        Compress-Archive -Path (join-path $packSource '*') -DestinationPath $defaultPackage -Force
        $before = @(Get-ChildItem ([System.IO.Path]::GetTempPath()) -Directory -Filter 'mfRepack_*').Count
        { Add-MFRepositoryXmlData -RepositoryUri 'https://github.com/test/repo' -NugetPackagePath $defaultPackage } | Should -Not -Throw
        { Add-MFRepositoryXmlData -RepositoryUri 'https://github.com/test/repo' -NugetPackagePath $defaultPackage } | Should -Not -Throw
        Should -Invoke Read-Host -Times 0 -Exactly
        @(Get-ChildItem ([System.IO.Path]::GetTempPath()) -Directory -Filter 'mfRepack_*').Count | Should -Be $before
    }

    It 'Should repack without waiting when nothing holds the files' {
        Mock Start-Sleep {}
        $quickPackage = join-path $repoXmlTestPath 'QuickModule.1.0.0.nupkg'
        Compress-Archive -Path (join-path $packSource '*') -DestinationPath $quickPackage -Force
        Add-MFRepositoryXmlData -RepositoryUri 'https://github.com/test/repo' -NugetPackagePath $quickPackage -Force
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }

    It 'Should try the repack again, waiting longer each time, when something holds a file for a moment' {
        Mock Start-Sleep {}
        $tries = @{ Count = 0 }
        Mock Compress-MFPackageFolder {
            $tries.Count++
            if($tries.Count -lt 3){ throw [IO.IOException]::new('The file is being used by another process') }
            & $realRepack -Path $Path -DestinationPath $DestinationPath
        }
        $heldPackage = join-path $repoXmlTestPath 'HeldModule.1.0.0.nupkg'
        Compress-Archive -Path (join-path $packSource '*') -DestinationPath $heldPackage -Force
        Add-MFRepositoryXmlData -RepositoryUri 'https://github.com/test/repo' -NugetPackagePath $heldPackage -Force
        Should -Invoke Compress-MFPackageFolder -Times 3 -Exactly
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 1 }
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 2 }
        $heldVerify = join-path $repoXmlTestPath 'verifyHeld'
        Expand-Archive -Path $heldPackage -DestinationPath $heldVerify -Force
        [xml]$heldNuspec = Get-Content (Get-ChildItem $heldVerify -Filter '*.nuspec' -Recurse | Select-Object -First 1).FullName -Raw
        $heldNuspec.package.metadata.repository.url | Should -Be 'https://github.com/test/repo'
    }

    It 'Should give up with the error after 4 tries' {
        Mock Start-Sleep {}
        Mock Compress-MFPackageFolder { throw [IO.IOException]::new('The file is being used by another process') }
        $stuckPackage = join-path $repoXmlTestPath 'StuckModule.1.0.0.nupkg'
        Compress-Archive -Path (join-path $packSource '*') -DestinationPath $stuckPackage -Force
        { Add-MFRepositoryXmlData -RepositoryUri 'https://github.com/test/repo' -NugetPackagePath $stuckPackage -Force } | Should -Throw '*being used by another process*'
        Should -Invoke Compress-MFPackageFolder -Times 4 -Exactly
        Should -Invoke Start-Sleep -Times 3 -Exactly
    }

    It 'Should throw when the supplied file is not a .nupkg' {
        $notNupkg = join-path $repoXmlTestPath 'notapackage.txt'
        'not a package' | Out-File -FilePath $notNupkg
        { Add-MFRepositoryXmlData -RepositoryUri 'https://github.com/test/repo' -NugetPackagePath $notNupkg -Force } | Should -Throw '*not a .nupkg file*'
    }
}

AfterAll{
    remove-item $repoXmlTestPath -Recurse -Force -ErrorAction Ignore -ProgressAction SilentlyContinue
}
