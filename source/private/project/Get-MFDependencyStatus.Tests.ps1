[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the source folder, so it runs the same from any working directory
    $sourcePath = $PSScriptRoot
    while((split-path -path $sourcePath -leaf) -ne 'source'){ $sourcePath = split-path -path $sourcePath -parent; if(!$sourcePath){ throw 'Unable to find the source folder above this test' } }
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFDependencyStatus.ps1'
        'Test-MFVersionInRange.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Two module folders, as PSModulePath has several
    $first = Join-Path $TestDrive 'first'
    $second = Join-Path $TestDrive 'second'
    $newModule = { PARAM([string]$Root, [string]$Name, [string]$Version, [string]$Prerelease, [switch]$NoVersionFolder)
        $folder = if($NoVersionFolder){ Join-Path $Root $Name }else{ Join-Path $Root $Name $Version }
        $null = New-Item -ItemType Directory -Path $folder -Force
        Set-Content -LiteralPath (Join-Path $folder "$Name.psd1") -Value "@{ ModuleVersion = '$Version'; PrivateData = @{ PSData = @{ $(if($Prerelease){ "Prerelease = '$Prerelease'" }) } } }"
    }
    & $newModule $first 'Alpha' '1.2.0'
    & $newModule $first 'Alpha' '1.4.0'
    & $newModule $second 'Alpha' '2.1.0'
    & $newModule $first 'Beta' '2.0.0' 'prev003'
    & $newModule $second 'Beta' '1.9.0'
    & $newModule $second 'Flat' '0.5' -NoVersionFolder
    & $newModule $first 'FourPart' '1.2.3.4'
    $null = New-Item -ItemType Directory -Path (Join-Path $first 'Broken/1.0.0') -Force
    Set-Content -LiteralPath (Join-Path $first 'Broken/1.0.0/Broken.psd1') -Value '@{ ModuleVersion = (Get-Date) }'

    $entry = { PARAM([string]$Name, [string]$Version, [switch]$Prerelease)
        [PSCustomObject]@{ Name = $Name; Version = $Version; Prerelease = [bool]$Prerelease; Repository = 'PSGallery'; Feed = 'PSGallery'; SkipDependencyCheck = $false; BuildTool = $false }
    }
    $status = { PARAM([object]$Dependency) Get-MFDependencyStatus -Dependency $Dependency -SearchPath $first, $second }
    #The real command, for the mocks that fail on one path and pass every other call on
    $realTestPath = Get-Command -Name 'Microsoft.PowerShell.Management\Test-Path'
}

Describe 'Get-MFDependencyStatus' {
    It 'Should say Installed, with the newest version the pin allows, from any folder' {
        $result = & $status (& $entry 'Alpha' '[1.0.0, 2.0.0)')
        $result.Status | Should -Be 'Installed'
        $result.Installed | Should -Be '1.4.0'
        (& $status (& $entry 'Alpha' '[2.0.0, 3.0.0)')).Installed | Should -Be '2.1.0'
    }

    It 'Should say OutsideRange, with the newest version found, when no copy is one the pin allows' {
        $result = & $status (& $entry 'Alpha' '[3.0.0, 4.0.0)')
        $result.Status | Should -Be 'OutsideRange'
        $result.Installed | Should -Be '2.1.0'
    }

    It 'Should say Missing when the module is in no folder' {
        $result = & $status (& $entry 'Nowhere' '[1.0.0, 2.0.0)')
        $result.Status | Should -Be 'Missing'
        $result.Installed | Should -BeNullOrEmpty
    }

    It 'Should match an exact pin' {
        (& $status (& $entry 'Alpha' '1.2.0')).Installed | Should -Be '1.2.0'
        (& $status (& $entry 'Alpha' '1.3.0')).Status | Should -Be 'OutsideRange'
    }

    It 'Should take any version when the entry pins none' {
        $result = & $status (& $entry 'Alpha' '')
        $result.Status | Should -Be 'Installed'
        $result.Installed | Should -Be '2.1.0'
    }

    It 'Should leave a prerelease out of a range without prerelease = ''true'', as PSResourceGet does' {
        $result = & $status (& $entry 'Beta' '[1.0.0, 3.0.0)')
        $result.Status | Should -Be 'Installed'
        $result.Installed | Should -Be '1.9.0'
    }

    It 'Should allow a prerelease in a range with prerelease = ''true''' {
        (& $status (& $entry 'Beta' '[1.0.0, 3.0.0)' -Prerelease)).Installed | Should -Be '2.0.0-prev003'
    }

    It 'Should allow the prerelease an exact pin names' {
        $result = & $status (& $entry 'Beta' '2.0.0-prev003')
        $result.Status | Should -Be 'Installed'
        $result.Installed | Should -Be '2.0.0-prev003'
    }

    It 'Should read a module with no version folder, and a version of two or four parts' {
        (& $status (& $entry 'Flat' '[0.5.0, 1.0.0)')).Installed | Should -Be '0.5.0'
        (& $status (& $entry 'FourPart' '[1.2.0, 2.0.0)')).Installed | Should -Be '1.2.3'
    }

    It 'Should say Unknown when the module is there and the pin can''t be read' {
        (& $status (& $entry 'Alpha' 'newest')).Status | Should -Be 'Unknown'
    }

    It 'Should treat a module whose manifest isn''t plain data as not there' {
        (& $status (& $entry 'Broken' '1.0.0')).Status | Should -Be 'Missing'
    }

    It 'Should keep each dependency''s own fields, and give one result for each' {
        $result = & $status @((& $entry 'Alpha' '1.2.0'), (& $entry 'Nowhere' '1.0.0'))
        $result | Should -HaveCount 2
        $result[0].Repository | Should -Be 'PSGallery'
        $result[0].Feed | Should -Be 'PSGallery'
        $result[0].BuildTool | Should -BeFalse
        $result[0].Version | Should -Be '1.2.0'
    }

    It 'Should skip a folder that isn''t there, and give nothing for no dependencies' {
        (Get-MFDependencyStatus -Dependency (& $entry 'Alpha' '1.2.0') -SearchPath (Join-Path $TestDrive 'absent'), $first).Status | Should -Be 'Installed'
        @(Get-MFDependencyStatus -Dependency @() -SearchPath $first) | Should -HaveCount 0
    }

    It 'Should skip a folder Test-Path fails on, as it does on Linux for one the user isn''t allowed to read' {
        $denied = Join-Path $TestDrive 'denied'
        Mock Test-Path { & $realTestPath @PesterBoundParameters }
        Mock Test-Path { throw [System.UnauthorizedAccessException]::new("Access to the path '$LiteralPath' is denied.") } -ParameterFilter { "$LiteralPath" -eq $denied }
        (Get-MFDependencyStatus -Dependency (& $entry 'Alpha' '1.2.0') -SearchPath $denied, $first).Status | Should -Be 'Installed'
        Should -Invoke Test-Path -Times 1 -Exactly -ParameterFilter { "$LiteralPath" -eq $denied }
    }

    It 'Should treat a module folder Test-Path fails on as not there' {
        $deniedModule = Join-Path $second 'Flat'
        Mock Test-Path { & $realTestPath @PesterBoundParameters }
        Mock Test-Path { throw [System.UnauthorizedAccessException]::new("Access to the path '$LiteralPath' is denied.") } -ParameterFilter { "$LiteralPath" -eq $deniedModule }
        (Get-MFDependencyStatus -Dependency (& $entry 'Flat' '[0.5.0, 1.0.0)') -SearchPath $first, $second).Status | Should -Be 'Missing'
    }

    #Windows has no chmod, and Test-Path says no there rather than failing
    It 'Should skip a real folder the user isn''t allowed to read' -Skip:$IsWindows {
        $locked = Join-Path $TestDrive 'locked'
        $null = New-Item -ItemType Directory -Path (Join-Path $locked 'Modules') -Force
        try{
            chmod 000 $locked
            (Get-MFDependencyStatus -Dependency (& $entry 'Alpha' '1.2.0') -SearchPath (Join-Path $locked 'Modules'), $first).Status | Should -Be 'Installed'
        }finally{
            #So Pester can clear TestDrive
            chmod 700 $locked
        }
    }
}
