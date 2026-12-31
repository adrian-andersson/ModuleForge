[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory, wherever the test is
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'
    #Functions that read source/resource use this in place of the built module's folder
    $mockPsScriptRoot = $sourcePath

    #The function under test, and anything it needs, by file name anywhere under source/, loaded in this order.
    #Put the files it depends on before it. Throws if a name is missing or found more than once
    $functionName = 'Move-MFFunction'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Find-MFTextReference.ps1'
        'Get-MFProjectRoot.ps1'
        'Move-MFSourceFile.ps1'
        'Read-MFProjectConfig.ps1'
        'ConvertTo-MFPrefixedName.ps1'
        'Get-MFFileDefinition.ps1'
        'Get-MFFolderItems.ps1'
        'Get-MFNameDefinition.ps1'
        'Resolve-MFNameDefinition.ps1'
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function from its file, not from an installed module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Move-MFFunction' {
    BeforeEach{
        $root = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mf-move-$([guid]::NewGuid().Guid)"
        $null = New-Item -ItemType Directory -Path $root
        [PSCustomObject]@{ moduleName = 'TestModule'; functionPrefix = 'ABC' } | Export-Clixml -Path (Join-Path -Path $root -ChildPath 'moduleForgeConfig.xml')
        $files = @{
            'source/functions/Get-Thing.ps1'            = 'function Get-Thing { }'
            'source/functions/Get-Thing.Tests.ps1'      = '#Walks up from $PSScriptRoot'
            'source/functions/Get-Thing.Slow.Tests.ps1' = '. "$PSScriptRoot/../private/Get-Helper.ps1"'
            'source/functions/Get-ThingName.ps1'        = 'function Get-ThingName { }'
            'source/private/old/Get-ABCHelper.ps1'      = 'function Get-ABCHelper { }'
            'source/classes/Thing.ps1'                  = 'class Thing { }'
            'tests/Get-ABCHelper.Tests.ps1'             = "'Get-ABCHelper.ps1'"
            'README.md'                                 = "# Test`nSee source\functions\Get-Thing.ps1, or Get-Thing.ps1"
        }
        foreach($file in $files.Keys){ $null = New-Item -Path (Join-Path -Path $root -ChildPath $file) -Value $files[$file] -Force }
        $null = git -C $root init -q 2>&1
        git -C $root add . 2>$null
        git -C $root -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false commit -q -m 'feat: start'
        $has = { param([string]$File) Test-Path -LiteralPath (Join-Path -Path $root -ChildPath $File) }
    }
    AfterEach{
        Remove-Item -LiteralPath $root -Recurse -Force
    }

    Context 'To another subfolder' {
        It 'Should move the file with every test beside it, and no other' {
            $result = Move-MFFunction -Name 'Get-Thing' -Folder 'reports/daily' -ModulePath $root
            ($result | Where-Object Action -EQ 'Move').File | Sort-Object | Should -Be 'source/functions/Get-Thing.ps1', 'source/functions/Get-Thing.Slow.Tests.ps1', 'source/functions/Get-Thing.Tests.ps1'
            & $has 'source/functions/reports/daily/Get-Thing.Slow.Tests.ps1' | Should -BeTrue
            & $has 'source/functions/Get-ThingName.ps1' | Should -BeTrue
            @(git -C $root status --porcelain) -match '^R  ' | Should -HaveCount 3
        }

        It 'Should list paths to it, with where the file is now' {
            $checks = Move-MFFunction -Name 'Get-Thing' -Folder 'reports' -ModulePath $root | Where-Object Action -EQ 'Check'
            $checks | Should -HaveCount 2
            ($checks | Where-Object File -EQ 'README.md').Line | Should -Be 2
            ($checks | Where-Object File -EQ 'source/functions/reports/Get-Thing.Slow.Tests.ps1').Detail | Should -BeLike "Uses the test's own folder*"
        }

        It 'Should give the same list with -WhatIf, and move nothing' {
            $planned = Move-MFFunction -Name 'Get-Thing' -Folder 'reports' -ModulePath $root -WhatIf
            git -C $root status --porcelain | Should -BeNullOrEmpty
            $done = Move-MFFunction -Name 'Get-Thing' -Folder 'reports' -ModulePath $root
            ConvertTo-Json -InputObject $planned | Should -BeExactly (ConvertTo-Json -InputObject $done)
        }

        It 'Should find it with the prefix left off, move it to the top, and leave its test in tests' {
            $result = Move-MFFunction -Name 'Get-Helper' -Folder '.' -ModulePath $root
            $result.Detail | Should -Be 'to source/private/Get-ABCHelper.ps1'
            & $has 'tests/Get-ABCHelper.Tests.ps1' | Should -BeTrue
            & $has 'source/private/old' | Should -BeFalse
        }

        It 'Should take files from the pipeline, and pass over the tests' {
            Get-ChildItem -Path (Join-Path -Path $root -ChildPath 'source/functions') -File | Move-MFFunction -Folder 'all' -ModulePath $root | Where-Object Action -EQ 'Move' | Should -HaveCount 4
            & $has 'source/functions/all/Get-ThingName.ps1' | Should -BeTrue
        }

        It 'Should say a class may load in another order' {
            (Move-MFFunction -Name 'Thing' -Folder 'base' -ModulePath $root | Where-Object Action -EQ 'Check').Detail | Should -BeLike 'Classes load in the order of their files*'
        }

        It 'Should only warn when it is there already' {
            Move-MFFunction -Name 'Get-Thing' -Folder '.' -ModulePath $root -WarningVariable warnings -WarningAction SilentlyContinue | Should -BeNullOrEmpty
            $warnings | Should -HaveCount 1
        }

        It 'Should stop before moving anything when a file is in the way' {
            $null = New-Item -Path (Join-Path -Path $root -ChildPath 'source/functions/reports/Get-Thing.Tests.ps1') -Value '#mine' -Force
            { Move-MFFunction -Name 'Get-Thing' -Folder 'reports' -ModulePath $root } | Should -Throw '*is there already*'
            & $has 'source/functions/Get-Thing.ps1' | Should -BeTrue
        }

        It 'Should refuse to leave the folder it is in: <_>' -ForEach '..', '../private', 'reports/../../private', './reports' {
            { Move-MFFunction -Name 'Get-Thing' -Folder $_ -ModulePath $root } | Should -Throw '*is a subfolder*'
        }

        It 'Should ask where when it is not told' {
            { Move-MFFunction -Name 'Get-Thing' -ModulePath $root } | Should -Throw 'Say where to move it*'
        }
    }

    Context 'With -Type' {
        It 'Should need -Force to change what is exported: <Name> to <Type>' -ForEach @(
            @{ Name = 'Get-Thing'; Type = 'Private'; Why = '*stops the module exporting it*-Force*' }
            @{ Name = 'Get-ABCHelper'; Type = 'Public'; Why = '*exports it*-Force*' }
        ){
            { Move-MFFunction -Name $Name -Type $Type -ModulePath $root } | Should -Throw $Why
            git -C $root status --porcelain | Should -BeNullOrEmpty
        }

        It 'Should keep the subfolder it has' {
            $null = Move-MFFunction -Name 'Get-ABCHelper' -Type Functions -ModulePath $root -Force
            & $has 'source/functions/old/Get-ABCHelper.ps1' | Should -BeTrue
        }

        It 'Should use the project''s folder for exported functions, and a new subfolder' {
            [PSCustomObject]@{ moduleName = 'TestModule'; preferredPublicFolder = 'Public' } | Export-Clixml -Path (Join-Path -Path $root -ChildPath 'moduleForgeConfig.xml')
            $null = Move-MFFunction -Name 'Get-ABCHelper' -Type Public -Folder 'reports' -ModulePath $root -Force
            & $has 'source/public/reports/Get-ABCHelper.ps1' | Should -BeTrue
        }

        It 'Should refuse it for a class' {
            { Move-MFFunction -Name 'Thing' -Type Private -ModulePath $root -Force } | Should -Throw '-Type is only for functions*'
        }
    }
}
