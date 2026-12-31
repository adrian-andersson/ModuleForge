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
    $functionName = 'Move-MFSourceFile'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function from its file, not from an installed module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Move-MFSourceFile' {
    BeforeEach{
        $root = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mf-move-$([guid]::NewGuid().Guid)"
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $root -ChildPath 'source/private/old') -Force
        Set-Content -Path (Join-Path -Path $root -ChildPath 'source/private/old/Get-Thing.ps1') -Value 'function Get-Thing { 1 }'
    }
    AfterEach{
        Remove-Item -LiteralPath $root -Recurse -Force
    }

    It 'Should move a file git has with git, so its history follows' {
        $null = git -C $root init -q 2>&1
        git -C $root add . 2>$null
        git -C $root -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false commit -q -m 'feat: start'
        Move-MFSourceFile -Root $root -File 'source/private/old/Get-Thing.ps1' -Destination 'source/private/new/Get-Thing.ps1'
        git -C $root status --porcelain | Should -Be 'R  source/private/old/Get-Thing.ps1 -> source/private/new/Get-Thing.ps1'
    }

    It 'Should move a file git does not have, and leave no failed exit code behind' {
        $null = git -C $root init -q 2>&1
        Move-MFSourceFile -Root $root -File 'source/private/old/Get-Thing.ps1' -Destination 'source/private/new/Get-Thing.ps1'
        $LASTEXITCODE | Should -Be 0
        Join-Path -Path $root -ChildPath 'source/private/new/Get-Thing.ps1' | Should -Exist
        Join-Path -Path $root -ChildPath 'source/private/old/Get-Thing.ps1' | Should -Not -Exist
    }

    It 'Should change only the case of a name' {
        Move-MFSourceFile -Root $root -File 'source/private/old/Get-Thing.ps1' -Destination 'source/private/old/Get-THING.ps1'
        (Get-ChildItem -LiteralPath (Join-Path -Path $root -ChildPath 'source/private/old')).Name | Should -BeExactly 'Get-THING.ps1'
    }

    It 'Should remove the subfolder left empty, and never a folder directly under source' {
        Move-MFSourceFile -Root $root -File 'source/private/old/Get-Thing.ps1' -Destination 'source/functions/Get-Thing.ps1'
        Join-Path -Path $root -ChildPath 'source/private/old' | Should -Not -Exist
        Join-Path -Path $root -ChildPath 'source/private' | Should -Exist
    }

    It 'Should keep a subfolder that still has something in it' {
        Set-Content -Path (Join-Path -Path $root -ChildPath 'source/private/old/.mfignore') -Value 'x'
        Move-MFSourceFile -Root $root -File 'source/private/old/Get-Thing.ps1' -Destination 'source/private/Get-Thing.ps1'
        Join-Path -Path $root -ChildPath 'source/private/old/.mfignore' | Should -Exist
    }

    It 'Should not write over a file' {
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $root -ChildPath 'source/private/new')
        Set-Content -Path (Join-Path -Path $root -ChildPath 'source/private/new/Get-Thing.ps1') -Value 'mine'
        { Move-MFSourceFile -Root $root -File 'source/private/old/Get-Thing.ps1' -Destination 'source/private/new/Get-Thing.ps1' } | Should -Throw '*exists*'
        Get-Content -Path (Join-Path -Path $root -ChildPath 'source/private/new/Get-Thing.ps1') | Should -Be 'mine'
    }
}
