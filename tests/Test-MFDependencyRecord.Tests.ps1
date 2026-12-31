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
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $scriptPath = join-path -path $sourcePath -childPath 'resource/scripts/release-checks/Test-MFDependencyRecord.ps1'

    $entry = {
        param([string]$Name, [string]$Version, [string]$Content = "content-$Name-$Version", [string]$Repository = 'PSGallery', [bool]$Installed = $true)
        [ordered]@{ Name = $Name; Version = $Version; Repository = $Repository; ContentSHA256 = if($Installed){ $Content }; DependsOn = @(); Direct = $true; Installed = $Installed }
    }
    #A package whose manifest holds a record of these entries, written as Add-MFDependencyRecord writes one
    $newPackage = {
        param([string]$Name, [object[]]$Dependencies = @(), [object[]]$BuildToolDependencies = @(), [string]$Section)
        $writeList = {
            param([string]$Key, [object[]]$Entries)
            "            $Key = @("
            foreach($item in $Entries)
            {
                '                @{'
                foreach($field in $item.Keys)
                {
                    $value = $item[$field]
                    if($value -is [bool]){ "                    $field = `$$("$value".ToLower())" }
                    elseif($value -is [array]){ "                    $field = @()" }
                    elseif($value){ "                    $field = '$value'" }
                }
                '                }'
            }
            '            )'
        }
        if(!$Section)
        {
            $Section = @(
                '        ModuleForge = @{'
                "            Version = '1.6.0'"
                & $writeList 'Dependencies' $Dependencies
                & $writeList 'BuildToolDependencies' $BuildToolDependencies
                '        }'
            ) -join "`n"
        }
        $pack = join-path -path $TestDrive -childPath "$Name-pack"
        $null = new-item -ItemType Directory -Path $pack -Force
        Set-Content -LiteralPath (join-path $pack 'TestModule.psd1') -Value "@{`n    ModuleVersion = '1.2.0'`n    PrivateData = @{`n$Section`n    }`n}"
        Set-Content -LiteralPath (join-path $pack 'TestModule.nuspec') -Value '<?xml version="1.0" encoding="utf-8"?><package xmlns="http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd"><metadata><id>TestModule</id><version>1.2.0</version></metadata></package>'
        $package = join-path -path $TestDrive -childPath "$Name.nupkg"
        [System.IO.Compression.ZipFile]::CreateFromDirectory($pack, $package)
        $package
    }
    $newSetup = {
        param([object[]]$Dependencies = @(), [object[]]$BuildToolDependencies = @(), $SchemaVersion = 1)
        $path = join-path -path $TestDrive -childPath "$(New-Guid).json"
        [ordered]@{ SchemaVersion = $SchemaVersion; Dependencies = $Dependencies; BuildToolDependencies = $BuildToolDependencies } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $path -Encoding utf8
        $path
    }
}

Describe 'Test-MFDependencyRecord' {
    Context 'when what was saved is what the record has' {
        BeforeAll{
            $dependencies = @((& $entry 'Top' '1.0.0'), (& $entry 'Base' '1.0.0'), (& $entry 'Base' '2.0.0'), (& $entry 'Absent' '3.0.0' -Installed $false))
            $tools = @((& $entry 'Pester' '6.3.0'))
            $package = & $newPackage 'same' -Dependencies $dependencies -BuildToolDependencies $tools
            $result = & $scriptPath -PackagePath $package -SetupFile (& $newSetup -Dependencies $dependencies -BuildToolDependencies $tools) -FailOnProblem
        }
        It 'Should find no problems or warnings' {
            $result.Problems | Should -HaveCount 0
            $result.Warnings | Should -HaveCount 0
        }
        It 'Should count every entry of both lists, two versions of one module and one never installed included' {
            $result.Recorded | Should -BeTrue
            $result.Compared | Should -Be 5
            $result.Matched | Should -Be 5
            $result.Module | Should -Be 'TestModule'
        }
    }

    Context 'when a dependency differs' {
        BeforeAll{
            $recordedEntries = @((& $entry 'Top' '1.0.0'), (& $entry 'Left' '1.0.0'), (& $entry 'Ranged' '1.1.0'), (& $entry 'Skipped' '1.0.0' -Installed $false))
            $package = & $newPackage 'differs' -Dependencies $recordedEntries
        }
        It 'Should name a module whose content changed between the two jobs' {
            $saved = @((& $entry 'Top' '1.0.0' -Content 'another'), $recordedEntries[1], $recordedEntries[2], $recordedEntries[3])
            $result = & $scriptPath -PackagePath $package -SetupFile (& $newSetup -Dependencies $saved)
            $result.Problems | Should -Be "Top@1.0.0 isn't what the module was built with: its content is another here, and content-Top-1.0.0 in the record"
            $result.Compared | Should -Be 4
            $result.Matched | Should -Be 3
        }
        It 'Should name a module that came from another repository' {
            $saved = @($recordedEntries[0], (& $entry 'Left' '1.0.0' -Repository 'Elsewhere'), $recordedEntries[2], $recordedEntries[3])
            (& $scriptPath -PackagePath $package -SetupFile (& $newSetup -Dependencies $saved)).Problems | Should -Be 'Left@1.0.0 came from PSGallery when the module was built, and from Elsewhere here'
        }
        It 'Should name both versions when a range gave a newer one here' {
            $saved = @($recordedEntries[0], $recordedEntries[1], (& $entry 'Ranged' '1.2.0'), $recordedEntries[3])
            (& $scriptPath -PackagePath $package -SetupFile (& $newSetup -Dependencies $saved)).Problems | Should -Be @(
                "Ranged@1.1.0 is in the record's Dependencies, and wasn't saved here, where Ranged is 1.2.0"
                "Ranged@1.2.0 was saved here, and isn't in the record's Dependencies"
            )
        }
        It 'Should name a module the record has and this job never saved' {
            $saved = @($recordedEntries[0], $recordedEntries[2], $recordedEntries[3])
            (& $scriptPath -PackagePath $package -SetupFile (& $newSetup -Dependencies $saved)).Problems | Should -Be "Left@1.0.0 is in the record's Dependencies, and wasn't saved here"
        }
        It 'Should name a module that was only declared when built, and is installed here' {
            $saved = @($recordedEntries[0], $recordedEntries[1], $recordedEntries[2], (& $entry 'Skipped' '1.0.0'))
            (& $scriptPath -PackagePath $package -SetupFile (& $newSetup -Dependencies $saved)).Problems | Should -Be 'Skipped@1.0.0 was declared, and not installed, when the module was built, and is installed here'
        }
        It 'Should throw with -FailOnProblem, naming each' {
            $saved = @((& $entry 'Top' '1.0.0' -Content 'another'), $recordedEntries[2], $recordedEntries[3])
            $thrown = { & $scriptPath -PackagePath $package -SetupFile (& $newSetup -Dependencies $saved) -FailOnProblem } | Should -Throw "*isn't what differs.nupkg was built with*" -PassThru
            "$thrown" | Should -BeLike "*Top@1.0.0 isn't what the module was built with*"
            "$thrown" | Should -BeLike "*Left@1.0.0 is in the record's Dependencies*"
        }
    }

    Context 'when a build tool differs' {
        It 'Should warn, and not fail, as build tools come from the runner' {
            $dependencies = @((& $entry 'Top' '1.0.0'))
            $package = & $newPackage 'tools' -Dependencies $dependencies -BuildToolDependencies @((& $entry 'Pester' '6.3.0'), (& $entry 'Microsoft.PowerShell.PSResourceGet' '1.3.1'))
            $setupFile = & $newSetup -Dependencies $dependencies -BuildToolDependencies @((& $entry 'Pester' '6.3.0' -Content 'another'), (& $entry 'Microsoft.PowerShell.PSResourceGet' '1.4.0'))
            $result = & $scriptPath -PackagePath $package -SetupFile $setupFile -FailOnProblem
            $result.Problems | Should -HaveCount 0
            $result.Warnings | Should -Be @(
                "Pester@6.3.0 isn't what the module was built with: its content is another here, and content-Pester-6.3.0 in the record"
                "Microsoft.PowerShell.PSResourceGet@1.3.1 is in the record's BuildToolDependencies, and wasn't saved here, where Microsoft.PowerShell.PSResourceGet is 1.4.0"
                "Microsoft.PowerShell.PSResourceGet@1.4.0 was saved here, and isn't in the record's BuildToolDependencies"
            )
        }
    }

    Context 'when it was built on another system, as a signed release is' {
        It 'Should <Outcome> for <Name>, <Case>' -ForEach @(
            @{ Outcome = 'not warn'; Name = 'Microsoft.PowerShell.PSResourceGet'; Case = 'which came with PowerShell'; Repository = ''; BuiltOn = 'Unix'; Warnings = 0; Compared = 1 }
            @{ Outcome = 'warn'; Name = 'Microsoft.PowerShell.PSResourceGet'; Case = 'when both are the same system'; Repository = ''; BuiltOn = 'Win32NT'; Warnings = 1; Compared = 2 }
            @{ Outcome = 'warn'; Name = 'Pester'; Case = 'which came from a repository'; Repository = 'PSGallery'; BuiltOn = 'Unix'; Warnings = 1; Compared = 2 }
        ) {
            $dependencies = @((& $entry 'Top' '1.0.0'))
            $section = "        ModuleForge = @{`n            Dependencies = @( @{ Name = 'Top'; Version = '1.0.0'; Repository = 'PSGallery'; ContentSHA256 = 'content-Top-1.0.0'; Installed = `$true } )`n            BuildToolDependencies = @( @{ Name = '$Name'; Version = '1.2.1'; Repository = '$Repository'; ContentSHA256 = 'theirs'; Installed = `$true } )`n            Environment = @{ Platform = '$BuiltOn' }`n        }"
            $package = & $newPackage "system-$(New-Guid)" -Section $section
            $setupFile = & $newSetup -Dependencies $dependencies -BuildToolDependencies @((& $entry $Name '1.2.1' -Content 'ours' -Repository $Repository))
            $setup = Get-Content -LiteralPath $setupFile -Raw | ConvertFrom-Json -AsHashtable
            $setup.Environment = @{ Platform = 'Win32NT' }
            $setup | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $setupFile
            $result = & $scriptPath -PackagePath $package -SetupFile $setupFile
            $result.Warnings | Should -HaveCount $Warnings
            $result.Compared | Should -Be $Compared
            $result.Matched | Should -Be 1
            $result.Problems | Should -HaveCount 0
        }

        It 'Should still find a problem in what the module runs with' {
            $section = "        ModuleForge = @{`n            Dependencies = @( @{ Name = 'Top'; Version = '1.0.0'; ContentSHA256 = 'theirs'; Installed = `$true } )`n            BuildToolDependencies = @()`n            Environment = @{ Platform = 'Unix' }`n        }"
            $setupFile = & $newSetup -Dependencies @((& $entry 'Top' '1.0.0' -Content 'ours' -Repository ''))
            $setup = Get-Content -LiteralPath $setupFile -Raw | ConvertFrom-Json -AsHashtable
            $setup.Environment = @{ Platform = 'Win32NT' }
            $setup | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $setupFile
            (& $scriptPath -PackagePath (& $newPackage 'system-problem' -Section $section) -SetupFile $setupFile).Problems | Should -BeLike "Top@1.0.0 isn't what the module was built with*"
        }
    }

    Context 'the package and the setup file' {
        It 'Should compare nothing, with a warning, when the manifest has <Case>' -ForEach @(
            @{ Case = 'a ModuleForge section with no record'; Section = "        ModuleForge = @{`n            Version = '1.5.2'`n        }" }
            @{ Case = 'no ModuleForge section'; Section = "        PSData = @{}" }
        ) {
            $package = & $newPackage "noRecord$(New-Guid)" -Section $Section
            $result = & $scriptPath -PackagePath $package -SetupFile (& $newSetup -Dependencies @((& $entry 'Top' '1.0.0'))) -FailOnProblem
            $result.Recorded | Should -BeFalse
            $result.Compared | Should -Be 0
            $result.Problems | Should -HaveCount 0
            $result.Warnings | Should -HaveCount 1
            $result.Warnings[0] | Should -BeLike '*has no dependency record*'
        }
        It 'Should count an empty record as a record, and name what was saved here beyond it' {
            $package = & $newPackage 'emptyRecord'
            $result = & $scriptPath -PackagePath $package -SetupFile (& $newSetup -Dependencies @((& $entry 'Top' '1.0.0')))
            $result.Recorded | Should -BeTrue
            $result.Problems | Should -Be "Top@1.0.0 was saved here, and isn't in the record's Dependencies"
        }
        It 'Should refuse a manifest that holds more than data' {
            $package = & $newPackage 'notData' -Section "        ModuleForge = @{`n            Version = (Get-Date).Year`n        }"
            { & $scriptPath -PackagePath $package -SetupFile (& $newSetup) } | Should -Throw '*Cannot generate a PowerShell object for a ScriptBlock evaluating dynamic expressions*'
        }
        It 'Should refuse a setup file of a version it does not read' {
            { & $scriptPath -PackagePath (& $newPackage 'schema') -SetupFile (& $newSetup -SchemaVersion 2) } | Should -Throw '*SchemaVersion should be 1*'
        }
    }
}

Describe 'The record, from the install to the check, against the awkward fixture' {
    BeforeAll{
        . (join-path -path $projectRoot -childPath 'tests/fixtures/DependencyFixture.ps1')
        $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
            'Format-MFManifestBlock.ps1'
            'Format-MFManifestList.ps1'
            'ConvertTo-MFComparableText.ps1'
            'ConvertTo-MFDependencyRecord.ps1'
            'Get-MFPackageContent.ps1'
            'Compare-MFPackageToBuild.ps1'
            'Add-MFManifestSectionKey.ps1'
            'Add-MFDependencyRecord.ps1'
        )
        $dependencies.ForEach{ . $_ }
        $installScript = join-path -path $sourcePath -childPath 'resource/scripts/Install-MFBuildDependencies.ps1'

        #Not TestDrive, as the fixture is a real repository, removed in AfterAll
        $work = join-path -path ([IO.Path]::GetTempPath()) -childPath "mfCheck-$([guid]::NewGuid().Guid.Substring(0,8))"
        $fixture = New-MFDependencyFixture -Path $work
        $main = $fixture.Repository
        $project = join-path -path $work -childPath 'project'
        $null = new-item -Path $project -ItemType Directory -Force
        [PSCustomObject]@{ moduleName = 'TestModule'; requiredModules = @('MFFxTop', 'MFFxCompiled') } | Export-Clixml -Path (join-path $project 'moduleForgeConfig.xml')
        Set-Content -LiteralPath (join-path $project 'BuildDependencies.psd1') -Value @"
@{
    'MFFxTop' = @{ version = '1.0.0'; repository = '$main' }
    'MFFxBase' = @{ version = '2.0.0'; repository = '$main' }
    'MFFxCycleA' = @{ version = '1.0.0'; repository = '$main'; skipDependencyCheck = `$true }
    'MFFxCycleB' = @{ version = '1.0.0'; repository = '$main'; skipDependencyCheck = `$true }
    'MFFxLoader' = @{ version = '[1.0.0, 2.0.0)'; repository = '$main' }
    'MFFxCompiled' = @{ version = '1.0.0'; repository = '$main' }
    'MFFxNeedy' = @{ version = '1.0.0'; repository = '$main'; skipDependencyCheck = `$true }
}
"@
        #The build job: save, then write the record into the package
        $buildSaved = join-path -path $work -childPath 'buildJob'
        $null = & $installScript -ProjectPath $project -SavePath $buildSaved -OnRunner $false
        $package = & $newPackage 'fixture' -Section "        ModuleForge = @{`n            Version = '1.6.0'`n        }"
        $added = Add-MFDependencyRecord -NugetPackagePath $package -SetupFile (join-path $buildSaved 'mfBuildSetup.json')
        #The test job: save again, somewhere else, and check
        $testSaved = join-path -path $work -childPath 'testJob'
        $null = & $installScript -ProjectPath $project -SavePath $testSaved -OnRunner $false
        $testSetup = join-path $testSaved 'mfBuildSetup.json'
        $result = & $scriptPath -PackagePath $package -SetupFile $testSetup
    }
    AfterAll{
        Remove-MFDependencyFixture -Fixture $fixture
    }
    It 'Should write a record of every module saved, the diamond, the cycle and both versions of one module included' {
        $added.Recorded | Should -BeTrue
        $added.Dependencies | Should -BeGreaterThan 4 -Because 'MFFxTop needs MFFxLeft and MFFxRight, which need MFFxShared and two versions of MFFxBase'
    }
    It 'Should find a second save of the same pins matches the record, entry for entry' {
        $result.Recorded | Should -BeTrue
        $result.Problems | Should -HaveCount 0
        $result.Matched | Should -Be $result.Compared
        $result.Compared | Should -BeGreaterOrEqual ($added.Dependencies + $added.BuildToolDependencies)
    }
    It 'Should catch a saved module that changed after the build' {
        $setup = Get-Content -LiteralPath $testSetup -Raw | ConvertFrom-Json -AsHashtable
        $changed = $setup.Dependencies | Where-Object { $_.Name -eq 'MFFxCompiled' }
        #As the install would record it, had the repository served another file for the same version
        $changed.ContentSHA256 = 'f' * 64
        $changedSetup = join-path $work 'changedSetup.json'
        $setup | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $changedSetup -Encoding utf8
        $problems = (& $scriptPath -PackagePath $package -SetupFile $changedSetup).Problems
        $problems | Should -HaveCount 1
        $problems[0] | Should -BeLike "MFFxCompiled@1.0.0 isn't what the module was built with*"
    }
}
