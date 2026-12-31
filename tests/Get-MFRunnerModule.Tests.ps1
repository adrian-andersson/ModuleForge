# NOTE: This lives in the dedicated /tests folder as the script under test is a resource template,
# and neither source/resource nor its tests are discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/Get-MFRunnerModule.ps1'
    $savedModulePath = $env:PSModulePath

    #A module as an installer leaves it: Name/Version, or straight in Name with no version
    $addModule = {
        param([string]$Folder, [string]$Name, [string]$Version)
        $path = if($Version){ Join-Path $Folder $Name $Version }else{ Join-Path $Folder $Name }
        $null = New-Item -ItemType Directory -Path $path -Force
        Set-Content -LiteralPath (Join-Path $path "$Name.psd1") -Value '@{}'
        $path
    }
    #This computer's own modules can change while the tests run, so only the ones in this test's folders count
    $mine = { param($Modules) @($Modules | Where-Object { $_.Path -like "$root*" }) }
}
AfterAll{
    $env:PSModulePath = $savedModulePath
}

Describe 'Get-MFRunnerModule' {
    BeforeEach{
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $folder = Join-Path $root 'modules'
        $null = & $addModule $folder 'Already' '1.0.0'
        $env:PSModulePath = "$folder$([IO.Path]::PathSeparator)$savedModulePath"
    }

    It 'Should list each version of a module, and one with no version, but not a folder that holds no module' {
        $null = & $addModule $folder 'Already' '2.0.0'
        $null = & $addModule $folder 'Loose'
        $null = New-Item -ItemType Directory -Path (Join-Path $folder 'Notes/en-US') -Force
        $found = & $mine (& $scriptPath).Modules
        $found | ForEach-Object { "$($_.Name) $($_.Version)".Trim() } | Sort-Object | Should -Be @('Already 1.0.0', 'Already 2.0.0', 'Loose')
    }

    It 'Should say nothing appeared when nothing did' {
        $result = & $scriptPath -Since (& $scriptPath)
        & $mine $result.Appeared | Should -HaveCount 0
    }

    It 'Should find <Case>' -ForEach @(
        @{ Case = 'a new module'; Name = 'Sneaky'; Version = '1.2.3'; Expected = 'Sneaky 1.2.3' }
        @{ Case = 'a new version of a module that was there'; Name = 'Already'; Version = '1.1.0'; Expected = 'Already 1.1.0' }
        @{ Case = 'a new module with no version'; Name = 'Loose'; Version = ''; Expected = 'Loose' }
    ) {
        $before = & $scriptPath
        $null = & $addModule $folder $Name $Version
        $result = & $scriptPath -Since $before
        $found = & $mine $result.Appeared
        $found | Should -HaveCount 1
        "$($found[0].Name) $($found[0].Version)".Trim() | Should -Be $Expected
        $result.Problem | Should -BeLike "Under the Strict policy*$Expected in $folder*"
    }

    It 'Should find a module that was there, with its files replaced' {
        $before = & $scriptPath
        Set-Content -LiteralPath (Join-Path $folder 'Already/1.0.0/Already.psd1') -Value '@{ ModuleVersion = ''1.0.0'' }'
        (& $mine (& $scriptPath -Since $before).Appeared).Name | Should -Be 'Already'
    }

    It 'Should find a module in the folder it was in before, when that is taken off PSModulePath since' {
        $before = & $scriptPath
        $null = & $addModule $folder 'Sneaky' '1.0.0'
        $env:PSModulePath = $savedModulePath
        (& $mine (& $scriptPath -Since $before).Appeared).Name | Should -Be 'Sneaky'
    }

    It 'Should find a new module in a folder put on PSModulePath since' {
        $before = & $scriptPath
        $helpers = Join-Path $root 'helpers'
        $null = & $addModule $helpers 'Sneaky' '1.0.0'
        $env:PSModulePath = "$helpers$([IO.Path]::PathSeparator)$env:PSModulePath"
        (& $mine (& $scriptPath -Since $before).Appeared).Name | Should -Be 'Sneaky'
    }

    It 'Should not count one that was always in a folder put on PSModulePath since, such as a test''s own' {
        $helpers = Join-Path $root 'helpers'
        $null = & $addModule $helpers 'Helper' '1.0.0'
        $before = & $scriptPath
        #As if the list was made a minute after the folder, as it is with a checkout
        $before.Taken = $before.Taken.AddMinutes(1)
        $env:PSModulePath = "$helpers$([IO.Path]::PathSeparator)$env:PSModulePath"
        & $mine (& $scriptPath -Since $before).Appeared | Should -HaveCount 0
    }

    It 'Should name every one in the problem' {
        $before = & $scriptPath
        $null = & $addModule $folder 'SneakyA' '1.0.0'
        $null = & $addModule $folder 'SneakyB' '1.0.0'
        (& $scriptPath -Since $before).Problem | Should -BeLike '*SneakyA 1.0.0 in *SneakyB 1.0.0 in *installed them*'
    }
}
