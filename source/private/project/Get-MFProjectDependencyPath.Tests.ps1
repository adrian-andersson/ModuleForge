[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the source folder, so it runs the same from any working directory
    $sourcePath = $PSScriptRoot
    while((split-path -path $sourcePath -leaf) -ne 'source'){ $sourcePath = split-path -path $sourcePath -parent; if(!$sourcePath){ throw 'Unable to find the source folder above this test' } }
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFProjectDependencyPath.ps1'
    )
    $dependencies.ForEach{ . $_ }
}

Describe 'Get-MFProjectDependencyPath' {
    It 'Should give a folder under ModuleForge/dependencies in the temporary folder, named for the project''s folder' {
        $path = Get-MFProjectDependencyPath -ModulePath (Join-Path $TestDrive 'MyModule')
        $path | Should -BeLike (Join-Path ([IO.Path]::GetTempPath()) 'ModuleForge' 'dependencies' 'MyModule-*')
        (Split-Path -Path $path -Leaf) | Should -Match '^MyModule-[0-9a-f]{8}$'
    }

    It 'Should give the same folder each time, with or without a trailing separator' {
        $project = Join-Path $TestDrive 'Same'
        Get-MFProjectDependencyPath -ModulePath "$project$([IO.Path]::DirectorySeparatorChar)" | Should -Be (Get-MFProjectDependencyPath -ModulePath $project)
    }

    It 'Should give two projects in folders of the same name a folder each' {
        $first = Get-MFProjectDependencyPath -ModulePath (Join-Path $TestDrive 'a' 'MyModule')
        $second = Get-MFProjectDependencyPath -ModulePath (Join-Path $TestDrive 'b' 'MyModule')
        $first | Should -Not -Be $second
    }

    It 'Should not create the folder' {
        Get-MFProjectDependencyPath -ModulePath (Join-Path $TestDrive 'NotMade') | Should -Not -Exist
    }
}
