#pester:no-parallel group=PSResourceGet
#This file uses PSResourceGet's list of repositories, one file that every process shares and nothing locks
# NOTE: This lives in the dedicated /tests folder as the script under test is a resource template,
# and neither source/resource nor its tests are discovered alongside functions.
# Install-MFBuildDependencies.Tests.ps1 mocks every install. This file saves for real, from the awkward fixture's local repository.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/Install-MFBuildDependencies.ps1'
    . (join-path -path $projectRoot -childPath 'tests/fixtures/DependencyFixture.ps1')

    #Not TestDrive, as the fixture is a real repository, removed in AfterAll
    $work = join-path -path ([IO.Path]::GetTempPath()) -childPath "mfSave-$([guid]::NewGuid().Guid.Substring(0,8))"
    $fixture = New-MFDependencyFixture -Path $work
    $main = $fixture.Repository

    function New-TestProject
    {
        PARAM([string]$Dependencies, [string[]]$RequiredModules, [string[]]$ExternalModuleDependencies)
        $root = join-path -path $work -childPath "project-$([guid]::NewGuid().Guid.Substring(0,8))"
        $null = new-item -Path $root -ItemType Directory -Force
        [PSCustomObject]@{ moduleName = 'TestModule'; requiredModules = $RequiredModules; ExternalModuleDependencies = $ExternalModuleDependencies } | Export-Clixml -Path (join-path $root 'moduleForgeConfig.xml')
        Set-Content -LiteralPath (join-path $root 'BuildDependencies.psd1') -Value $Dependencies
        $root
    }
    $newFolder = { join-path -path $work -childPath "saved-$([guid]::NewGuid().Guid.Substring(0,8))" }

    #Every awkward case, as a project would list it. Pester is a build tool, so it is never saved. The two modules that
    #need each other are each listed, and saved alone: PSResourceGet 1.2.1, which comes with PowerShell 7.6, never
    #finishes working out what such a pair needs, and ends in a stack overflow
    $everything = @"
@{
    'MFFxTop' = @{ version = '1.0.0'; repository = '$main' }
    'MFFxBase' = @{ version = '2.0.0'; repository = '$main' }
    'MFFxCycleA' = @{ version = '1.0.0'; repository = '$main'; skipDependencyCheck = `$true }
    'MFFxCycleB' = @{ version = '1.0.0'; repository = '$main'; skipDependencyCheck = `$true }
    'MFFxLoader' = @{ version = '[1.0.0, 2.0.0)'; repository = '$main' }
    'MFFxCompiled' = @{ version = '1.0.0'; repository = '$main' }
    'MFFxNeedy' = @{ version = '1.0.0'; repository = '$main'; skipDependencyCheck = `$true }
    'MFFxPre' = @{ version = '1.0.0-prev001'; repository = '$main' }
    'Pester' = @{ version = '[6.0.0, 7.0.0)'; repository = 'PSGallery' }
}
"@
}

AfterAll{
    Remove-MFDependencyFixture -Fixture $fixture
}

Describe 'Install-MFBuildDependencies -SavePath against the awkward fixture' {
    BeforeAll{
        $project = New-TestProject -Dependencies $everything -RequiredModules 'MFFxTop' -ExternalModuleDependencies 'MFFxExternal'
        $saved = & $newFolder
        $rows = & $scriptPath -ProjectPath $project -SavePath $saved -OnRunner $false
        $setup = Get-Content -LiteralPath (join-path $saved 'mfBuildSetup.json') -Raw | ConvertFrom-Json
        $keysOf = { PARAM([object[]]$Entries) @($Entries | ForEach-Object { "$($_.Name)@$($_.Version)" } | Sort-Object) }
    }

    It 'Should save every module the file lists but the build tools, and what each needs' {
        (Get-ChildItem -LiteralPath $saved -Directory).Name | Sort-Object | Should -Be @(
            'MFFxBase', 'MFFxCompiled', 'MFFxCycleA', 'MFFxCycleB', 'MFFxLeft', 'MFFxLoader', 'MFFxNeedy', 'MFFxPre', 'MFFxRight', 'MFFxShared', 'MFFxTop'
        )
    }

    It 'Should save both versions of a module two others need differently, when the project lists the one PSResourceGet leaves out' {
        (Get-ChildItem -LiteralPath (join-path $saved 'MFFxBase') -Directory).Name | Sort-Object | Should -Be @('1.0.0', '2.0.0')
    }

    It 'Should report each module asked for, with the version saved and its pin' {
        $rows.Name | Sort-Object | Should -Be @('MFFxBase', 'MFFxCompiled', 'MFFxCycleA', 'MFFxCycleB', 'MFFxLoader', 'MFFxNeedy', 'MFFxPre', 'MFFxTop')
        ($rows | Where-Object Name -eq 'MFFxPre').Version | Should -Be '1.0.0-prev001'
        ($rows | Where-Object Name -eq 'MFFxPre').ModuleVersion | Should -Be '1.0.0'
        ($rows | Where-Object Name -eq 'MFFxBase').Version | Should -Be '2.0.0'
        ($rows | Where-Object Name -eq 'MFFxLoader').Description | Should -Be 'pinned [1.0.0, 2.0.0) in BuildDependencies.psd1'
    }

    It 'Should record what the module needs when it runs, walked to the end, in Dependencies' {
        & $keysOf $setup.Dependencies | Should -Be @(
            'MFFxBase@1.0.0', 'MFFxBase@2.0.0', 'MFFxExternal@any', 'MFFxLeft@1.0.0', 'MFFxRight@1.0.0', 'MFFxShared@1.0.0', 'MFFxTop@1.0.0'
        )
        $top = $setup.Dependencies | Where-Object Name -eq 'MFFxTop'
        $top.Direct | Should -BeTrue
        $top.Repository | Should -Be $main
        $top.ContentSHA256 | Should -Match '^[0-9a-f]{64}$'
        @($top.DependsOn) | Should -Be @('MFFxLeft@1.0.0', 'MFFxRight@1.0.0')
    }

    It 'Should list a runtime dependency that is never installed, as declared and not installed' {
        $external = $setup.Dependencies | Where-Object Name -eq 'MFFxExternal'
        $external.Installed | Should -BeFalse
        $external.Direct | Should -BeTrue
    }

    It 'Should record everything else that was saved, and the build tools as they are installed, in BuildToolDependencies' {
        $names = $setup.BuildToolDependencies.Name
        foreach($name in 'MFFxCycleA', 'MFFxCycleB', 'MFFxLoader', 'MFFxCompiled', 'MFFxNeedy', 'MFFxAbsent', 'MFFxPre', 'Pester', 'Microsoft.PowerShell.PSResourceGet')
        {
            $names | Should -Contain $name
        }
        $names | Should -Not -Contain 'ModuleForge' -Because 'the manifest already records the ModuleForge that built the module'
        $names | Should -Not -Contain 'MFFxTop'
        ($setup.BuildToolDependencies | Where-Object Name -eq 'Pester').ContentSHA256 | Should -Match '^[0-9a-f]{64}$'
        ($setup.BuildToolDependencies | Where-Object Name -eq 'Pester').Direct | Should -BeTrue
    }

    It 'Should record the policy, and the PowerShell and OS that did the saving' {
        $setup.SchemaVersion | Should -Be 1
        $setup.Policy | Should -Be 'Default'
        $setup.Environment.PSVersion | Should -Be "$($PSVersionTable.PSVersion)"
        $setup.Environment.PSEdition | Should -Be 'Core'
        $setup.Environment.OS | Should -Not -BeNullOrEmpty
    }

    It 'Should not save a build tool' {
        join-path $saved 'Pester' | Should -Not -Exist
    }
}

Describe 'Install-MFBuildDependencies -SavePath options and failures' {
    It 'Should save only the modules named, and write the setup file where -SetupFile says' {
        $project = New-TestProject -Dependencies $everything
        $saved = & $newFolder
        $setupFile = join-path $work "setup-$([guid]::NewGuid().Guid.Substring(0,8)).json"
        $rows = & $scriptPath -ProjectPath $project -SavePath $saved -SetupFile $setupFile -Name MFFxLoader -OnRunner $false
        $rows.Name | Should -Be 'MFFxLoader'
        (Get-ChildItem -LiteralPath $saved -Directory).Name | Should -Be 'MFFxLoader'
        $setupFile | Should -Exist
        join-path $saved 'mfBuildSetup.json' | Should -Not -Exist
        #With no requiredModules, nothing is a runtime dependency
        (Get-Content -LiteralPath $setupFile -Raw | ConvertFrom-Json).Dependencies | Should -HaveCount 0
    }

    It 'Should write the setup file, with the build tools, for a project that depends on nothing' {
        $project = New-TestProject -Dependencies "@{ 'Pester' = @{ version = '[6.0.0, 7.0.0)'; repository = 'PSGallery' } }"
        $saved = & $newFolder
        $rows = & $scriptPath -ProjectPath $project -SavePath $saved -OnRunner $false
        $rows | Should -HaveCount 0
        $setup = Get-Content -LiteralPath (join-path $saved 'mfBuildSetup.json') -Raw | ConvertFrom-Json
        $setup.Dependencies | Should -HaveCount 0
        $setup.BuildToolDependencies.Name | Should -Contain 'Pester'
    }

    It 'Should stop, and write no setup file, when a listed module in the folder came from another repository than its entry names' {
        $project = New-TestProject -Dependencies "@{ 'MFFxBase' = @{ version = '1.0.0'; repository = '$main' } }"
        $saved = & $newFolder
        #As if something else had put its own MFFxBase there first, and the save had left it
        $null = new-item -ItemType Directory -Path $saved
        Save-PSResource -Name MFFxBase -Version '1.0.0' -Repository $fixture.OtherRepository -Path $saved -IncludeXml -TrustRepository
        Mock Save-PSResource {}
        { & $scriptPath -ProjectPath $project -SavePath $saved -OnRunner $false } | Should -Throw "*didn't come from where the project says*MFFxBase 1.0.0 came from $($fixture.OtherRepository), not $main*"
        join-path $saved 'mfBuildSetup.json' | Should -Not -Exist
    }

    It 'Should stop when the folder holds a module the project doesn''t list and nothing needs' {
        $project = New-TestProject -Dependencies "@{ 'MFFxLoader' = @{ version = '1.0.0'; repository = '$main' } }"
        $saved = & $newFolder
        $null = new-item -ItemType Directory -Path $saved
        Save-PSResource -Name MFFxShared -Repository $main -Path $saved -IncludeXml -TrustRepository
        { & $scriptPath -ProjectPath $project -SavePath $saved -OnRunner $false } | Should -Throw "*MFFxShared 1.0.0 is there, but the project doesn't list it and nothing there needs it*"
    }

    It 'Should check what -ForTests saves as well, before a test can load it' {
        $project = New-TestProject -Dependencies "@{ 'MFFxBase' = @{ version = '1.0.0'; repository = '$main' } }"
        [PSCustomObject]@{ moduleName = 'TestModule'; testDependencies = 'All' } | Export-Clixml -Path (join-path $project 'moduleForgeConfig.xml')
        $saved = & $newFolder
        $null = new-item -ItemType Directory -Path $saved
        Save-PSResource -Name MFFxBase -Version '1.0.0' -Repository $fixture.OtherRepository -Path $saved -IncludeXml -TrustRepository
        Mock Install-PSResource {}
        Mock Save-PSResource {}
        { & $scriptPath -ProjectPath $project -ForTests -SavePath $saved -OnRunner $false } | Should -Throw "*MFFxBase 1.0.0 came from $($fixture.OtherRepository), not $main*"
    }

    It 'Should stop when a module is not in the repository its entry names' {
        $project = New-TestProject -Dependencies "@{ 'MFFxLoader' = @{ version = '1.0.0'; repository = '$($fixture.OtherRepository)' } }"
        { & $scriptPath -ProjectPath $project -SavePath (& $newFolder) -OnRunner $false } | Should -Throw '*MFFxLoader*'
    }

    It 'Should not take -<Other> with -SavePath' -ForEach @(
        @{ Other = 'Bootstrap' }
        @{ Other = 'ForBuildTest' }
    ) {
        $splat = @{ $Other = $true }
        { & $scriptPath -ProjectPath (New-TestProject -Dependencies $everything) -SavePath (& $newFolder) @splat } | Should -Throw '*-SavePath can not be used with*'
    }
}

Describe 'Install-MFBuildDependencies -SavePath and the repository policy' {
    BeforeEach{
        Mock Save-PSResource {}
        Mock Install-PSResource {}
        Mock Get-InstalledPSResource {}
        Mock Get-PSResourceRepository { [PSCustomObject]@{ Name = 'PSGallery'; Uri = [uri]'https://www.powershellgallery.com/api/v2' }; [PSCustomObject]@{ Name = 'Vetted'; Uri = [uri]'https://registry.example.org' } }
    }

    It 'Should save each module from the repository its entry names, with its version, and never install' {
        $project = New-TestProject -Dependencies "@{ 'ModuleForge' = @{ version = '1.6.0'; repository = 'PSGallery' }; 'ImportExcel' = @{ version = '[7.8.0, 8.0.0)'; repository = 'Vetted'; prerelease = 'true' } }"
        Set-Content -LiteralPath (join-path $project 'BuildRepositories.psd1') -Value "@{ Policy = 'Strict'; Feeds = @( @{ Name = 'Vetted'; Uri = 'https://registry.example.org'; Type = 'ContainerRegistry' } ) }"
        $saved = & $newFolder
        $null = & $scriptPath -ProjectPath $project -SavePath $saved -OnRunner $false
        Should -Invoke Save-PSResource -Times 1 -Exactly
        Should -Invoke Save-PSResource -Times 1 -Exactly -ParameterFilter { $Name -eq 'ImportExcel' -and $Repository -eq 'Vetted' -and $Version -eq '[7.8.0, 8.0.0)' -and $Prerelease -and $IncludeXml -and $Path -eq $saved -and !$SkipDependencyCheck }
        Should -Invoke Install-PSResource -Times 0 -Exactly
        (Get-Content -LiteralPath (join-path $saved 'mfBuildSetup.json') -Raw | ConvertFrom-Json).Policy | Should -Be 'Strict'
    }

    It 'Should not fall back to PSGallery for a module the file does not list, under Strict' {
        $project = New-TestProject -Dependencies "@{ 'ModuleForge' = @{ version = '1.6.0'; repository = 'PSGallery' } }"
        Set-Content -LiteralPath (join-path $project 'BuildRepositories.psd1') -Value "@{ Policy = 'Strict' }"
        { & $scriptPath -ProjectPath $project -SavePath (& $newFolder) -Name ImportExcel -OnRunner $false } | Should -Throw "*ImportExcel is not pinned*can't come from PSGallery*"
        Should -Invoke Save-PSResource -Times 0 -Exactly
    }
}
