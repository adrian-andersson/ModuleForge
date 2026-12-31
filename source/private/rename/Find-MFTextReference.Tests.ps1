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
    $functionName = 'Find-MFTextReference'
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

Describe 'Find-MFTextReference' {
    BeforeAll{
        #Not typed here, as this file has no byte order mark
        $accented = "caf$([char]0xE9).md"
        $root = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mf-find-$([guid]::NewGuid().Guid)"
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $root -ChildPath 'build') -Force
        Set-Content -Path (Join-Path -Path $root -ChildPath 'README.md') -Value "# Thing`n`n  Run get-thing now  `nand again"
        Set-Content -Path (Join-Path -Path $root -ChildPath $accented) -Value 'Get-Thing'
        Set-Content -Path (Join-Path -Path $root -ChildPath 'build/out.txt') -Value 'Get-Thing'
        [IO.File]::WriteAllBytes((Join-Path -Path $root -ChildPath 'image.bin'), [Text.Encoding]::UTF8.GetBytes("Get-Thing`0"))
    }
    AfterAll{
        Remove-Item -LiteralPath $root -Recurse -Force
    }

    Context 'Outside git' {
        It 'Should read every text file but the build output' {
            $found = Find-MFTextReference -Root $root -Pattern 'Get-Thing'
            $found.File | Sort-Object | Should -Be ($accented, 'README.md' | Sort-Object)
            $LASTEXITCODE | Should -Be 0
        }
    }

    Context 'In a git repository' {
        BeforeAll{
            $null = git -C $root init -q 2>&1
            Set-Content -Path (Join-Path -Path $root -ChildPath '.gitignore') -Value '/build/'
            Set-Content -Path (Join-Path -Path $root -ChildPath 'gone.md') -Value 'Get-Thing'
            git -C $root add . 2>$null
            Remove-Item -Path (Join-Path -Path $root -ChildPath 'gone.md')
        }

        It 'Should give the line, its number and its text without the spaces around it' {
            $found = Find-MFTextReference -Root $root -Pattern 'Get-Thing' -Only 'README.md'
            $found.Line | Should -Be 3
            $found.Text | Should -BeExactly 'Run get-thing now'
        }

        It 'Should leave out what git ignores, what is deleted and what is not text, and read a name outside ASCII' {
            (Find-MFTextReference -Root $root -Pattern 'Get-Thing').File | Sort-Object | Should -Be ($accented, 'README.md' | Sort-Object)
        }

        It 'Should leave out an excluded file' {
            (Find-MFTextReference -Root $root -Pattern 'Get-Thing' -Exclude 'README.md').File | Should -Be $accented
        }
    }
}
