#pester:no-parallel group=PSResourceGet
#This file uses PSResourceGet's list of repositories, one file that every process shares and nothing locks
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the source folder, so it runs the same from any working directory
    $sourcePath = $PSScriptRoot
    while((split-path -path $sourcePath -leaf) -ne 'source'){ $sourcePath = split-path -path $sourcePath -parent; if(!$sourcePath){ throw 'Unable to find the source folder above this test' } }
    #The function runs ModuleForge's own copy of the install script, from the resource folder beside it
    $mockPsScriptRoot = $sourcePath

    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Install-MFProjectDependency.ps1'
        'Get-MFProjectRoot.ps1'
        'Get-MFProjectDependencyPath.ps1'
    )
    $dependencies.ForEach{ . $_ }
    . (join-path -path (split-path -path $sourcePath -parent) -childPath 'tests/fixtures/DependencyFixture.ps1')

    #Not TestDrive, as the fixture is a real repository, removed in AfterAll
    $work = join-path -path ([IO.Path]::GetTempPath()) -childPath "mfInstall-$([guid]::NewGuid().Guid.Substring(0,8))"
    $fixture = New-MFDependencyFixture -Path $work
    $main = $fixture.Repository
    $modulePathBefore = $env:PSModulePath

    $newProject = {
        PARAM([string]$Dependencies)
        $root = join-path -path $work -childPath "project-$([guid]::NewGuid().Guid.Substring(0,8))"
        $null = new-item -Path $root -ItemType Directory -Force
        [PSCustomObject]@{ moduleName = 'TestModule'; requiredModules = @('MFFxTop') } | Export-Clixml -Path (join-path $root 'moduleForgeConfig.xml')
        Set-Content -LiteralPath (join-path $root 'BuildDependencies.psd1') -Value $Dependencies
        $root
    }
    $listed = "@{ 'MFFxTop' = @{ version = '1.0.0'; repository = '$main' }; 'MFFxLoader' = @{ version = '1.0.0'; repository = '$main' }; 'Pester' = @{ version = '[6.0.0, 7.0.0)'; repository = 'PSGallery' } }"
}

AfterAll{
    $env:PSModulePath = $modulePathBefore
    Remove-MFDependencyFixture -Fixture $fixture
}

Describe 'Install-MFProjectDependency' {
    AfterEach{
        $env:PSModulePath = $modulePathBefore
    }

    It 'Should save what the project lists, but the build tools, into the folder given, and say what was saved' {
        $saved = join-path $work 'given'
        $result = Install-MFProjectDependency -ModulePath (& $newProject $listed) -SavePath $saved
        $result.SavePath | Should -Be $saved
        $result.Policy | Should -Be 'Default'
        $result.Modules.Name | Sort-Object | Should -Be @('MFFxLoader', 'MFFxTop')
        join-path $saved 'MFFxTop/1.0.0/MFFxTop.psd1' | Should -Exist
        join-path $saved 'Pester' | Should -Not -Exist
        $result.SetupFile | Should -Be (join-path $saved 'mfBuildSetup.json')
        $result.SetupFile | Should -Exist
    }

    It 'Should give what the module was built against, runtime dependencies apart from the rest' {
        $result = Install-MFProjectDependency -ModulePath (& $newProject $listed) -SavePath (join-path $work 'record')
        #MFFxRight needs MFFxBase 2.0.0, which PSResourceGet leaves out, so it is listed as declared, not installed
        $result.Dependencies | ForEach-Object { "$($_.Name)@$($_.Version)" } | Sort-Object | Should -Be @('MFFxBase@1.0.0', 'MFFxBase@2.0.0', 'MFFxLeft@1.0.0', 'MFFxRight@1.0.0', 'MFFxShared@1.0.0', 'MFFxTop@1.0.0')
        ($result.Dependencies | Where-Object { $_.Name -eq 'MFFxBase' -and $_.Version -eq '2.0.0' }).Installed | Should -BeFalse
        $result.BuildToolDependencies.Name | Should -Contain 'MFFxLoader'
        $result.BuildToolDependencies.Name | Should -Contain 'Pester'
        $result.Environment.PSVersion | Should -Be "$($PSVersionTable.PSVersion)"
    }

    It 'Should put the folder first on PSModulePath, once, so an import finds what the project pins' {
        $saved = join-path $work 'onPath'
        $project = & $newProject $listed
        $null = Install-MFProjectDependency -ModulePath $project -SavePath $saved
        $null = Install-MFProjectDependency -ModulePath $project -SavePath $saved
        $paths = $env:PSModulePath -split [IO.Path]::PathSeparator
        $paths[0] | Should -Be $saved
        @($paths | Where-Object { $_ -eq $saved }) | Should -HaveCount 1
        (Get-Module -ListAvailable -Name MFFxTop).ModuleBase | Should -Be (join-path $saved 'MFFxTop' '1.0.0')
    }

    It 'Should save only the modules named' {
        $saved = join-path $work 'named'
        $result = Install-MFProjectDependency -ModulePath (& $newProject $listed) -SavePath $saved -Name MFFxLoader
        $result.Modules.Name | Should -Be 'MFFxLoader'
        (Get-ChildItem -LiteralPath $saved -Directory).Name | Should -Be 'MFFxLoader'
    }

    It 'Should use the project''s own folder when none is given, emptied of what an earlier run left' {
        $own = join-path $work 'own'
        $null = new-item -ItemType Directory -Path (join-path $own 'Leftover/1.0.0') -Force
        Set-Content -LiteralPath (join-path $own 'Leftover/1.0.0/Leftover.psd1') -Value "@{ ModuleVersion = '1.0.0' }"
        Mock Get-MFProjectDependencyPath { $own }
        $result = Install-MFProjectDependency -ModulePath (& $newProject $listed)
        $result.SavePath | Should -Be $own
        join-path $own 'Leftover' | Should -Not -Exist
        join-path $own 'MFFxLoader/1.0.0/MFFxLoader.psd1' | Should -Exist
    }

    It 'Should never empty a folder it was given, and stop on a module there that nothing lists or needs' {
        $saved = join-path $work 'keep'
        $null = new-item -ItemType Directory -Path (join-path $saved 'Leftover/1.0.0') -Force
        Set-Content -LiteralPath (join-path $saved 'Leftover/1.0.0/Leftover.psd1') -Value "@{ ModuleVersion = '1.0.0' }"
        { Install-MFProjectDependency -ModulePath (& $newProject $listed) -SavePath $saved } | Should -Throw "*Leftover 1.0.0 is there, but the project doesn't list it and nothing there needs it*"
        join-path $saved 'Leftover/1.0.0/Leftover.psd1' | Should -Exist
    }

    It 'Should stop when the project''s files break its repository policy, saving nothing' {
        $project = & $newProject $listed
        Set-Content -LiteralPath (join-path $project 'BuildRepositories.psd1') -Value "@{ Policy = 'Strict' }"
        $saved = join-path $work 'strict'
        { Install-MFProjectDependency -ModulePath $project -SavePath $saved } | Should -Throw "*MFFxTop in BuildDependencies.psd1 comes from '$main', which BuildRepositories.psd1 doesn't declare*"
        join-path $saved 'MFFxTop' | Should -Not -Exist
    }

    It 'Should find the project from a folder inside it' {
        $project = & $newProject $listed
        $inside = join-path $project 'source'
        $null = new-item -ItemType Directory -Path $inside
        $result = Install-MFProjectDependency -ModulePath $inside -SavePath (join-path $work 'inside')
        $result.Modules.Name | Should -Contain 'MFFxTop'
    }
}
