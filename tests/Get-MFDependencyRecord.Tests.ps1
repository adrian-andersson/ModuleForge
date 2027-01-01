#pester:no-parallel group=PSResourceGet
#This file uses PSResourceGet's list of repositories, one file that every process shares and nothing locks
# NOTE: This lives in the dedicated /tests folder as the script under test is a resource template,
# and neither source/resource nor its tests are discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/Get-MFDependencyRecord.ps1'
    . (join-path -path $projectRoot -childPath 'tests/fixtures/DependencyFixture.ps1')

    #Not TestDrive, as the fixture is a real repository, removed in AfterAll
    $work = join-path -path ([IO.Path]::GetTempPath()) -childPath "mfRecord-$([guid]::NewGuid().Guid.Substring(0,8))"
    $fixture = New-MFDependencyFixture -Path $work
    $main = $fixture.Repository

    #Saved as a project would list them. MFFxBase is listed too, at 2.0.0, as PSResourceGet saves only one version of a
    #module that two others need differently, and MFFxNeedy without its dependency, which is in no repository
    $saved = join-path -path $work -childPath 'saved'
    $null = new-item -ItemType Directory -Path $saved
    $save = { PARAM([string]$Name, [string]$Version, [string]$Repository = $main, [string]$Path = $saved, [switch]$Alone)
        $splat = @{ Name = $Name; Repository = $Repository; Path = $Path; IncludeXml = $true; TrustRepository = $true; SkipDependencyCheck = $Alone; ErrorAction = 'Stop' }
        if($Version){ $splat.Version = $Version }
        Save-PSResource @splat
    }
    & $save MFFxTop
    & $save MFFxBase '2.0.0'
    #Each alone, as PSResourceGet 1.2.1, which comes with PowerShell 7.6, never finishes working out what two modules
    #that need each other need, and ends in a stack overflow
    & $save MFFxCycleA -Alone
    & $save MFFxCycleB -Alone
    & $save MFFxLoader
    & $save MFFxCompiled
    & $save MFFxNeedy -Alone
    & $save MFFxPre '1.0.0-prev001'

    $listed = 'MFFxTop', 'MFFxBase', 'MFFxCycleA', 'MFFxCycleB', 'MFFxLoader', 'MFFxCompiled', 'MFFxNeedy', 'MFFxPre'
    $expected = @{}
    foreach($name in $listed){ $expected[$name] = @{ Repository = $main; Uri = $fixture.RepositoryUri } }
    $record = & $scriptPath -Path $saved -Direct 'MFFxTop', 'MFFxNeedy' -Expected $expected
    $entry = { PARAM([string]$Key) $record.Entries | Where-Object { "$($_.Name)@$($_.Version)" -eq $Key } }
}

AfterAll{
    Remove-MFDependencyFixture -Fixture $fixture
}

Describe 'Get-MFDependencyRecord against the awkward fixture' {
    It 'Should give one entry for each module and version, however many need it' {
        $keys = $record.Entries | ForEach-Object { "$($_.Name)@$($_.Version)" }
        $keys | Sort-Object | Should -Be @(
            'MFFxAbsent@3.0.0', 'MFFxBase@1.0.0', 'MFFxBase@2.0.0', 'MFFxCompiled@1.0.0', 'MFFxCycleA@1.0.0', 'MFFxCycleB@1.0.0', 'MFFxLeft@1.0.0',
            'MFFxLoader@1.0.0', 'MFFxNeedy@1.0.0', 'MFFxPre@1.0.0-prev001', 'MFFxRight@1.0.0', 'MFFxShared@1.0.0', 'MFFxTop@1.0.0'
        )
    }

    It 'Should record a diamond as edges to one entry' {
        (& $entry 'MFFxTop@1.0.0').DependsOn | Should -Be @('MFFxLeft@1.0.0', 'MFFxRight@1.0.0')
        (& $entry 'MFFxLeft@1.0.0').DependsOn | Should -Contain 'MFFxShared@1.0.0'
        (& $entry 'MFFxRight@1.0.0').DependsOn | Should -Contain 'MFFxShared@1.0.0'
        @($record.Entries | Where-Object Name -eq 'MFFxShared') | Should -HaveCount 1
    }

    It 'Should record two versions of one module as two entries, each needed by the module that asked for it' {
        (& $entry 'MFFxLeft@1.0.0').DependsOn | Should -Contain 'MFFxBase@1.0.0'
        (& $entry 'MFFxRight@1.0.0').DependsOn | Should -Contain 'MFFxBase@2.0.0'
        (& $entry 'MFFxBase@1.0.0').ContentSHA256 | Should -Not -Be (& $entry 'MFFxBase@2.0.0').ContentSHA256
    }

    It 'Should record a cycle as two entries that each need the other' {
        (& $entry 'MFFxCycleA@1.0.0').DependsOn | Should -Be @('MFFxCycleB@1.0.0')
        (& $entry 'MFFxCycleB@1.0.0').DependsOn | Should -Be @('MFFxCycleA@1.0.0')
    }

    It 'Should record a compiled module with no .psm1 hash, and still a hash of its content' {
        $compiled = & $entry 'MFFxCompiled@1.0.0'
        $compiled.Psm1SHA256 | Should -BeExactly ''
        $compiled.Psd1SHA256 | Should -Match '^[0-9a-f]{64}$'
        $compiled.ContentSHA256 | Should -Match '^[0-9a-f]{64}$'
    }

    It 'Should list a dependency that is declared but not there, as not installed, with the version asked for' {
        $absent = & $entry 'MFFxAbsent@3.0.0'
        $absent.Installed | Should -BeFalse
        $absent.ContentSHA256 | Should -BeExactly ''
        (& $entry 'MFFxNeedy@1.0.0').DependsOn | Should -Be @('MFFxAbsent@3.0.0')
        (& $entry 'MFFxNeedy@1.0.0').Installed | Should -BeTrue
    }

    It 'Should give a prerelease its label' {
        (& $entry 'MFFxPre@1.0.0-prev001').Version | Should -Be '1.0.0-prev001'
    }

    It 'Should mark only the modules the project names as direct' {
        ($record.Entries | Where-Object Direct).Name | Sort-Object | Should -Be @('MFFxNeedy', 'MFFxTop')
    }

    It 'Should name the repository each module came from, and no address for a feed that is not PSGallery or MAR' {
        $record.Entries | Where-Object Installed | ForEach-Object { $_.Repository | Should -Be $main }
        $record.Entries.RepositoryUri | Sort-Object -Unique | Should -BeExactly ''
    }

    It 'Should find nothing wrong when every module came from where the project says' {
        $record.Problems | Should -HaveCount 0
    }
}

Describe 'Get-MFDependencyRecord content hash' {
    BeforeAll{
        #A copy to change, so the saved modules stay as they were for the other tests
        $copy = join-path -path $work -childPath 'copy'
        Copy-Item -LiteralPath $saved -Destination $copy -Recurse
        $loader = join-path -path $copy -childPath 'MFFxLoader/1.0.0'
        $hashOf = { ((& $scriptPath -Path $copy).Entries | Where-Object Name -eq 'MFFxLoader') }
        $before = & $hashOf
    }

    It 'Should be the hash of each file''s hash and path, in ordinal path order, as sha256sum lists them' {
        $files = Get-ChildItem -LiteralPath $loader -File -Recurse -Force | ForEach-Object { $_.FullName.Substring($loader.Length + 1).Replace('\', '/') } | Where-Object { $_ -ne 'PSGetModuleInfo.xml' }
        $files = [string[]]$files
        [Array]::Sort($files, [System.StringComparer]::Ordinal)
        $files | Should -Be @('MFFxLoader.psd1', 'MFFxLoader.psm1', 'lib/part.ps1')
        $text = (($files | ForEach-Object { "$((Get-FileHash -LiteralPath (join-path $loader $_) -Algorithm SHA256).Hash.ToLower())  $_" }) -join "`n") + "`n"
        $stream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($text))
        $before.ContentSHA256 | Should -BeExactly (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash.ToLower()
    }

    It 'Should not change when PSGetModuleInfo.xml does, as the install writes it' {
        Add-Content -LiteralPath (join-path $loader 'PSGetModuleInfo.xml') -Value '<!-- changed -->'
        (& $hashOf).ContentSHA256 | Should -BeExactly $before.ContentSHA256
    }

    It 'Should not change when the package''s .nuspec is left behind, as GitHub Packages'' are on Linux and not on Windows' {
        $now = (& $hashOf).ContentSHA256
        Set-Content -LiteralPath (join-path $loader 'MFFxLoader.nuspec') -Value '<package />'
        (& $hashOf).ContentSHA256 | Should -BeExactly $now
        #Only the package's own, at its root. Any other is one of the module's files
        Set-Content -LiteralPath (join-path $loader 'lib/MFFxLoader.nuspec') -Value '<package />'
        (& $hashOf).ContentSHA256 | Should -Not -Be $now
        Remove-Item -LiteralPath (join-path $loader 'lib/MFFxLoader.nuspec'), (join-path $loader 'MFFxLoader.nuspec')
    }

    It 'Should change when a file the .psm1 loads changes, though the .psm1''s own hash does not' {
        Add-Content -LiteralPath (join-path $loader 'lib/part.ps1') -Value '#changed'
        $after = & $hashOf
        $after.Psm1SHA256 | Should -BeExactly $before.Psm1SHA256
        $after.ContentSHA256 | Should -Not -Be $before.ContentSHA256
    }

    It 'Should change when a file is added' {
        $now = (& $hashOf).ContentSHA256
        Set-Content -LiteralPath (join-path $loader 'extra.txt') -Value 'new'
        (& $hashOf).ContentSHA256 | Should -Not -Be $now
    }
}

Describe 'Get-MFDependencyRecord and a file something else is holding' {
    BeforeAll{
        $heldModule = join-path -path $TestDrive -childPath 'MFFxHeld/1.0.0'
        $null = new-item -ItemType Directory -Path $heldModule -Force
        Set-Content -LiteralPath (join-path $heldModule 'MFFxHeld.psd1') -Value "@{ ModuleVersion = '1.0.0' }"
        Set-Content -LiteralPath (join-path $heldModule 'data.txt') -Value 'held'
        $expectedHash = (& $scriptPath -ModuleBase $heldModule).Entries[0].ContentSHA256
        #The real command, captured first, as a mock that calls it by name calls itself
        $realHash = Get-Command -Name Get-FileHash
    }
    BeforeEach{
        $reads = @{ Tried = 0 }
        Mock Start-Sleep {}
        Mock Get-FileHash {
            if("$LiteralPath" -like '*data.txt')
            {
                $reads.Tried++
                #As Get-FileHash does: returns nothing, unless its errors are asked to stop
                if($reads.Tried -le $Held)
                {
                    if($PesterBoundParameters.ErrorAction -eq 'Stop'){ throw 'The process cannot access the file' }
                    return
                }
            }
            & $realHash -LiteralPath $LiteralPath -Algorithm SHA256
        }
    }

    It 'Should try again, and give the same hash, when the file is let go' -ForEach @(@{ Held = 2 }) {
        (& $scriptPath -ModuleBase $heldModule).Entries[0].ContentSHA256 | Should -BeExactly $expectedHash
        $reads.Tried | Should -Be 3
    }

    It 'Should stop, naming the file, when it never is' -ForEach @(@{ Held = 9 }) {
        { & $scriptPath -ModuleBase $heldModule } | Should -Throw "Can't read *data.txt to record its hash, after 4 tries: The process cannot access the file*"
        $reads.Tried | Should -Be 4
    }
}

Describe 'Get-MFDependencyRecord where each module came from' {
    BeforeAll{
        #MFFxLeft from the right place, and the MFFxBase it needs from another repository, as a nested dependency never should
        $mixed = join-path -path $work -childPath 'mixed'
        $null = new-item -ItemType Directory -Path $mixed
        & $save MFFxLeft -Path $mixed -Alone
        & $save MFFxShared -Path $mixed -Alone
        & $save MFFxBase '1.0.0' -Repository $fixture.OtherRepository -Path $mixed -Alone
        $leftOnly = @{ MFFxLeft = @{ Repository = $main; Uri = $fixture.RepositoryUri } }
    }

    It 'Should name a dependency that came from another repository than the module that needs it' {
        $result = & $scriptPath -Path $mixed -Expected $leftOnly
        $result.Problems | Should -HaveCount 1
        $result.Problems[0] | Should -Be "MFFxBase 1.0.0 came from $($fixture.OtherRepository), not from the repository of MFFxLeft, which needs it"
    }

    It 'Should name a listed module that came from another repository than its entry names' {
        $result = & $scriptPath -Path $mixed -Expected ($leftOnly + @{ MFFxBase = @{ Repository = $main }; MFFxShared = @{ Repository = $main } })
        $result.Problems | Should -Be @("MFFxBase 1.0.0 came from $($fixture.OtherRepository), not $main, the repository it should come from")
    }

    It 'Should name a listed module from a repository of the right name at the wrong address, without giving the address' {
        $result = & $scriptPath -Path $mixed -Expected @{ MFFxLeft = @{ Repository = $main; Uri = 'https://elsewhere.example.org' }; MFFxBase = @{ Repository = $fixture.OtherRepository }; MFFxShared = @{ Repository = $main } }
        $result.Problems | Should -Be @("MFFxLeft 1.0.0 came from a repository called $main that isn't at the address expected for it")
    }

    It 'Should leave a listed module alone when its entry names no repository' {
        $result = & $scriptPath -Path $mixed -Expected @{ MFFxLeft = @{}; MFFxBase = @{}; MFFxShared = @{} }
        $result.Problems | Should -HaveCount 0
    }

    It 'Should name a module nothing lists or needs' {
        $result = & $scriptPath -Path $mixed -Expected @{ MFFxBase = @{ Repository = $fixture.OtherRepository }; MFFxShared = @{ Repository = $main } }
        $result.Problems | Should -Be @("MFFxLeft 1.0.0 is there, but the project doesn't list it and nothing there needs it")
    }

    It 'Should check nothing without -Expected' {
        (& $scriptPath -Path $mixed).Problems | Should -HaveCount 0
    }

    It 'Should fail with -FailOnProblem, naming each' {
        { & $scriptPath -Path $mixed -Expected $leftOnly -FailOnProblem } | Should -Throw "1 module didn't come from where the project says:*MFFxBase 1.0.0 came from*"
    }
}

Describe 'Get-MFDependencyRecord public feeds and module folders' {
    BeforeAll{
        #Hand-made, as the real feeds need the network. PSResourceGet writes the same fields
        $newFake = { PARAM([string]$Root, [string]$Name, [string]$Repository, [string]$Location)
            $folder = join-path -path $Root -childPath "$Name/1.2.3"
            $null = new-item -ItemType Directory -Path $folder -Force
            Set-Content -LiteralPath (join-path $folder "$Name.psd1") -Value "@{ ModuleVersion = '1.2.3' }"
            [PSCustomObject]@{ Name = $Name; Version = [version]'1.2.3'; Repository = $Repository; RepositorySourceLocation = $Location } | Export-Clixml -LiteralPath (join-path $folder 'PSGetModuleInfo.xml')
            $folder
        }
        $fakes = join-path -path $work -childPath 'fakes'
        $fromGallery = & $newFake $fakes 'FromGallery' 'PSGallery' 'https://www.PowerShellGallery.com/api/v2/'
        $null = & $newFake $fakes 'FromMar' 'MAR' 'https://mcr.microsoft.com'
        $null = & $newFake $fakes 'FromImposter' 'PSGallery' 'https://mirror.example.org/api/v2'
        $public = & $scriptPath -Path $fakes
    }

    It 'Should give PSGallery and MAR their addresses' {
        ($public.Entries | Where-Object Name -eq 'FromGallery').RepositoryUri | Should -BeExactly 'https://www.powershellgallery.com/api/v2'
        ($public.Entries | Where-Object Name -eq 'FromMar').RepositoryUri | Should -BeExactly 'https://mcr.microsoft.com'
    }

    It 'Should give no address to a repository called PSGallery that is somewhere else' {
        $imposter = $public.Entries | Where-Object Name -eq 'FromImposter'
        $imposter.Repository | Should -Be 'PSGallery'
        $imposter.RepositoryUri | Should -BeExactly ''
    }

    It 'Should record a module folder given by itself, such as an installed build tool' {
        $tool = & $scriptPath -ModuleBase $fromGallery
        $tool.Entries | Should -HaveCount 1
        $tool.Entries[0].Name | Should -Be 'FromGallery'
        $tool.Entries[0].Version | Should -Be '1.2.3'
    }

    It 'Should record a module with no record of where it came from, with an empty repository' {
        $bare = join-path -path $work -childPath 'bare/Plain/0.1.0'
        $null = new-item -ItemType Directory -Path $bare -Force
        Set-Content -LiteralPath (join-path $bare 'Plain.psd1') -Value "@{ ModuleVersion = '0.1.0' }"
        $result = & $scriptPath -Path (join-path $work 'bare')
        $result.Entries[0].Name | Should -Be 'Plain'
        $result.Entries[0].Repository | Should -BeExactly ''
    }
}

Describe 'Get-MFDependencyRecord and what a module says of itself' {
    BeforeAll{
        #A module folder as PSResourceGet leaves it, from a feed at this address. No address is one that came from no feed
        $addModule = {
            param([string]$Name, [string]$Manifest, [string]$Repository, [string]$Address)
            $folder = Join-Path $TestDrive "$([guid]::NewGuid().ToString('n'))/$Name/1.0.0"
            $null = New-Item -ItemType Directory -Path $folder -Force
            Set-Content -LiteralPath (Join-Path $folder "$Name.psd1") -Value $Manifest
            if($Repository){ [PSCustomObject]@{ Name = $Name; Version = '1.0.0'; Repository = $Repository; RepositorySourceLocation = $Address } | Export-Clixml -LiteralPath (Join-Path $folder 'PSGetModuleInfo.xml') }
            (& $scriptPath -ModuleBase $folder).Entries
        }
        $gallery = 'https://www.powershellgallery.com/api/v2'
    }

    It 'Should give the author and the licence''s address from the manifest' {
        $found = & $addModule 'Said' "@{ ModuleVersion = '1.0.0'; Author = 'A. Author'; PrivateData = @{ PSData = @{ LicenseUri = 'https://example.org/licence' } } }" 'PSGallery' $gallery
        $found.Author, $found.LicenseUri | Should -Be 'A. Author', 'https://example.org/licence'
    }

    It 'Should give neither when the manifest has neither' {
        $found = & $addModule 'Silent' "@{ ModuleVersion = '1.0.0' }" 'PSGallery' $gallery
        $found.Author, $found.LicenseUri | Should -BeExactly '', ''
    }

    It 'Should leave out the licence''s address, and keep the author, for a module from another feed, as the address can name an organisation' {
        $found = & $addModule 'Inside' "@{ ModuleVersion = '1.0.0'; Author = 'A. Author'; PrivateData = @{ PSData = @{ LicenseUri = 'https://git.example.org/team/licence' } } }" 'Vetted' 'https://registry.example.org'
        $found.Author, $found.LicenseUri | Should -BeExactly 'A. Author', ''
    }

    It 'Should keep it for a module no feed gave, such as one that ships with PowerShell' {
        (& $addModule 'Shipped' "@{ ModuleVersion = '1.0.0'; PrivateData = @{ PSData = @{ LicenseUri = 'https://example.org/licence' } } }").LicenseUri | Should -Be 'https://example.org/licence'
    }

    It 'Should leave out <Address>, which isn''t a web address to give out' -ForEach @(
        @{ Address = 'see LICENSE' }, @{ Address = 'file:///c/licence.txt' }, @{ Address = 'https://someone:word@example.org/licence' }
    ) {
        (& $addModule 'Odd' "@{ ModuleVersion = '1.0.0'; PrivateData = @{ PSData = @{ LicenseUri = '$Address' } } }" 'PSGallery' $gallery).LicenseUri | Should -BeExactly ''
    }
}
