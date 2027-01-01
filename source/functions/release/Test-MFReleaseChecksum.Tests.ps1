[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    #Load This File
    $functionName = 'Test-MFReleaseChecksum'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A module installed as Install-PSResource lays it out: <root>/<Name>/<Major.Minor.Patch>/<Name>.psd1 and .psm1
    $install = {
        param([string]$Root, [string]$Version, [string]$Name = 'TestModule', [string]$Psm1 = "function Get-Thing {} #$Version")
        $semver = [semver]$Version
        $folder = Join-Path -Path $Root -ChildPath "$Name/$($semver.Major).$($semver.Minor).$($semver.Patch)"
        $null = New-Item -ItemType Directory -Path $folder -Force
        $prerelease = if($semver.PreReleaseLabel){ "Prerelease = '$($semver.PreReleaseLabel)'" }
        Set-Content -LiteralPath (Join-Path $folder "$Name.psd1") -Value "@{`n    ModuleVersion = '$($semver.Major).$($semver.Minor).$($semver.Patch)'`n    RootModule = '$Name.psm1'`n    PrivateData = @{ PSData = @{ $prerelease } }`n}" -NoNewline
        Set-Content -LiteralPath (Join-Path $folder "$Name.psm1") -Value $Psm1 -NoNewline
        $folder
    }
    $hashOf = { param([string]$Path) (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLower() }
    #Release notes as Build and Release's Create GitHub Release step writes them
    $notesFor = {
        param([string]$Folder, [string]$Name = 'TestModule')
        $psd1 = & $hashOf (Join-Path $Folder "$Name.psd1")
        $psm1 = & $hashOf (Join-Path $Folder "$Name.psm1")
        $lock = [char]::ConvertFromUtf32(0x1F510)
        "# Change Log`n_Changes since v1.1.0 only._`n`n## New Features`n- Get-Thing`n### $lock SHA256 Checksums`n$Name.psd1: $psd1 `n$Name.psm1: $psm1"
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Test-MFReleaseChecksum' {
    BeforeEach{
        $root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('n'))
    }

    It 'passes, and gives the folder to publish, when the installed module matches its release notes' {
        $folder = & $install $root '1.2.0'
        $result = Test-MFReleaseChecksum -ModuleName TestModule -Version 'v1.2.0' -ReleaseNotes (& $notesFor $folder) -ModulePath $root
        $result.Passed | Should -BeTrue
        $result.ModuleBase | Should -Be $folder
        $result.Problems | Should -BeNullOrEmpty
        $result.Files.File | Should -Be @('TestModule.psd1', 'TestModule.psm1')
        $result.Files.Matched | Should -Be @($true, $true)
    }

    It 'picks the copy at the exact version, prerelease label included, among others' {
        $null = & $install $root '1.1.0'
        $prerelease = & $install (Join-Path $root 'other') '1.2.0-prev003'
        $stable = & $install $root '1.2.0'
        $result = Test-MFReleaseChecksum -ModuleName TestModule -Version '1.2.0-prev003' -ReleaseNotes (& $notesFor $prerelease) -ModulePath $root, (Join-Path $root 'other')
        $result.Passed | Should -BeTrue
        $result.ModuleBase | Should -Be $prerelease
        $result = Test-MFReleaseChecksum -ModuleName TestModule -Version '1.2.0' -ReleaseNotes (& $notesFor $stable) -ModulePath $root, (Join-Path $root 'other')
        $result.ModuleBase | Should -Be $stable
    }

    It 'fails, naming the file and both checksums, when an installed file has changed' {
        $folder = & $install $root '1.2.0'
        $notes = & $notesFor $folder
        Set-Content -LiteralPath (Join-Path $folder 'TestModule.psm1') -Value 'function Get-Thing { "changed" }' -NoNewline
        $changed = & $hashOf (Join-Path $folder 'TestModule.psm1')
        $result = Test-MFReleaseChecksum -ModuleName TestModule -Version '1.2.0' -ReleaseNotes $notes -ModulePath $root
        $result.Passed | Should -BeFalse
        $result.Files.Matched | Should -Be @($true, $false)
        $result.Problems | Should -HaveCount 1
        $result.Problems[0] | Should -BeLike "TestModule.psm1 has SHA256 $changed, but the release notes have *"
    }

    It 'throws with -FailOnProblem, saying nothing was published' {
        $folder = & $install $root '1.2.0'
        $notes = (& $notesFor $folder) -replace 'TestModule\.psd1: [0-9a-f]{64}', ('TestModule.psd1: ' + ('0' * 64))
        { Test-MFReleaseChecksum -ModuleName TestModule -Version '1.2.0' -ReleaseNotes $notes -ModulePath $root -FailOnProblem } | Should -Throw '*TestModule 1.2.0 doesn''t match its release, so nothing was published*TestModule.psd1 has SHA256*'
    }

    It 'fails when the release notes have no checksums' {
        $folder = & $install $root '1.2.0'
        $result = Test-MFReleaseChecksum -ModuleName TestModule -Version '1.2.0' -ReleaseNotes "# Change Log`n- Get-Thing" -ModulePath $root
        $result.Passed | Should -BeFalse
        $result.ModuleBase | Should -Be $folder
        $result.Problems | Should -Be @('The release notes have no SHA256 checksum for TestModule.psd1', 'The release notes have no SHA256 checksum for TestModule.psm1')
    }

    It 'fails when the release notes have two different checksums for one file' {
        $folder = & $install $root '1.2.0'
        $notes = (& $notesFor $folder) + "`nTestModule.psd1: $('a' * 64)"
        $result = Test-MFReleaseChecksum -ModuleName TestModule -Version '1.2.0' -ReleaseNotes $notes -ModulePath $root
        $result.Passed | Should -BeFalse
        $result.Problems | Should -Contain 'The release notes have 2 different SHA256 checksums for TestModule.psd1, so which is right isn''t clear'
    }

    It 'reads only checksum lines for this module, not another module''s or a longer name' {
        $folder = & $install $root '1.2.0'
        $notes = "OtherModule.psd1: $('b' * 64)`nTestModule.psd1.bak: $('c' * 64)`n" + (& $notesFor $folder)
        (Test-MFReleaseChecksum -ModuleName TestModule -Version '1.2.0' -ReleaseNotes $notes -ModulePath $root).Passed | Should -BeTrue
    }

    Context 'for a module with validators, whose .psm1 loads two more files' {
        BeforeEach{
            $folder = & $install $root '1.2.0'
            $notes = & $notesFor $folder
            foreach($name in 'TestModule.Types.ps1', 'TestModule.Main.ps1')
            {
                Set-Content -LiteralPath (Join-Path $folder $name) -Value "#$name" -NoNewline
                $notes += " `n$($name): $(& $hashOf (Join-Path $folder $name))"
            }
        }

        It 'checks those files too' {
            $result = Test-MFReleaseChecksum -ModuleName TestModule -Version '1.2.0' -ReleaseNotes $notes -ModulePath $root
            $result.Problems | Should -BeNullOrEmpty
            $result.Files.File | Should -Be 'TestModule.psd1', 'TestModule.psm1', 'TestModule.Main.ps1', 'TestModule.Types.ps1'
        }

        It 'fails when one <Name>' -ForEach @(
            @{ Name = 'changed'; Do = { Set-Content -LiteralPath (Join-Path $folder 'TestModule.Main.ps1') -Value '#changed' }; Expected = 'TestModule.Main.ps1 has SHA256 *, but the release notes have *' }
            @{ Name = 'is missing'; Do = { Remove-Item -LiteralPath (Join-Path $folder 'TestModule.Main.ps1') }; Expected = 'TestModule.Main.ps1 isn''t in *' }
            @{ Name = 'has no checksum'; Do = { $notes = $notes -replace '(?m)^TestModule\.Main\.ps1.*$', '' }; Expected = 'The release notes have no SHA256 checksum for TestModule.Main.ps1' }
        ) {
            . $Do
            $result = Test-MFReleaseChecksum -ModuleName TestModule -Version '1.2.0' -ReleaseNotes $notes -ModulePath $root
            $result.Problems | Should -HaveCount 1
            $result.Problems[0] | Should -BeLike $Expected
        }
    }

    It 'passes a module from before ModuleForge 1.7, whose notes have no checksum for its validators' {
        $folder = & $install $root '1.2.0'
        Set-Content -LiteralPath (Join-Path $folder 'TestModule.Validators.ps1') -Value 'class Old {}'
        (Test-MFReleaseChecksum -ModuleName TestModule -Version '1.2.0' -ReleaseNotes (& $notesFor $folder) -ModulePath $root).Passed | Should -BeTrue
    }

    It 'fails when no copy is installed at that version' {
        $folder = & $install $root '1.2.0'
        $result = Test-MFReleaseChecksum -ModuleName TestModule -Version '1.3.0' -ReleaseNotes (& $notesFor $folder) -ModulePath $root
        $result.Passed | Should -BeFalse
        $result.ModuleBase | Should -BeNullOrEmpty
        $result.Problems | Should -Be @("No installed TestModule at 1.3.0, in $root")
    }

    It 'fails, naming both, when two copies are installed at that version' {
        $first = & $install (Join-Path $root 'a') '1.2.0'
        $second = & $install (Join-Path $root 'b') '1.2.0'
        $result = Test-MFReleaseChecksum -ModuleName TestModule -Version '1.2.0' -ReleaseNotes (& $notesFor $first) -ModulePath (Join-Path $root 'a'), (Join-Path $root 'b')
        $result.Passed | Should -BeFalse
        $result.ModuleBase | Should -BeNullOrEmpty
        $result.Problems[0] | Should -Be "2 installed copies of TestModule at 1.2.0, so which to publish isn't clear: $first, $second"
    }

    It 'fails when a file the release notes name is missing' {
        $folder = & $install $root '1.2.0'
        $notes = & $notesFor $folder
        Remove-Item -LiteralPath (Join-Path $folder 'TestModule.psm1')
        $result = Test-MFReleaseChecksum -ModuleName TestModule -Version '1.2.0' -ReleaseNotes $notes -ModulePath $root
        $result.Passed | Should -BeFalse
        $result.Problems | Should -Be @("TestModule.psm1 isn't in $folder")
    }
}
