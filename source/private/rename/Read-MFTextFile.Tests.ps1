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
    $functionName = 'Read-MFTextFile'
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

Describe 'Read-MFTextFile' {
    It 'Should let a file be written back as it was: <Case>' -ForEach @(
        @{ Case = 'UTF-8'; Bytes = [Text.UTF8Encoding]::new($false).GetBytes("caf$([char]0xE9)`r`n") }
        @{ Case = 'UTF-8 with a byte order mark'; Bytes = [byte[]](0xEF, 0xBB, 0xBF, 0x61, 0xC3, 0xA9, 0x0A) }
        @{ Case = 'UTF-16'; Bytes = [byte[]](0xFF, 0xFE, 0x61, 0x00, 0xE9, 0x00) }
        @{ Case = 'an accent saved by Windows PowerShell'; Bytes = [byte[]](0x63, 0x61, 0x66, 0xE9, 0x0A) }
        @{ Case = 'empty'; Bytes = [byte[]]@() }
    ){
        $path = Join-Path -Path $TestDrive -ChildPath 'file.ps1'
        [IO.File]::WriteAllBytes($path, $Bytes)
        $file = Read-MFTextFile -Path $path
        [IO.File]::WriteAllText($path, $file.Text, $file.Encoding)
        [Convert]::ToHexString([IO.File]::ReadAllBytes($path)) | Should -Be ([Convert]::ToHexString($Bytes))
    }

    It 'Should read the text without the mark' {
        $path = Join-Path -Path $TestDrive -ChildPath 'file.ps1'
        [IO.File]::WriteAllText($path, [string][char]0xE9, [Text.UTF8Encoding]::new($true))
        (Read-MFTextFile -Path $path).Text | Should -BeExactly ([string][char]0xE9)
    }
}
