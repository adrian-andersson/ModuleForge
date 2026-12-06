[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFTemplateHash'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $writeFile = {
        param([string]$Name, [string]$Text, [Text.Encoding]$Encoding = [Text.UTF8Encoding]::new($false))
        $path = Join-Path $TestDrive $Name
        [IO.File]::WriteAllText($path, $Text, $Encoding)
        $path
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFTemplateHash' {
    BeforeAll{
        $lf = Get-MFTemplateHash -Path (& $writeFile 'lf.yml' "name: test`njobs:`n  a: b`n")
    }

    It 'Should give a SHA256 as 64 lower case hex characters' {
        $lf | Should -MatchExactly '^[0-9a-f]{64}$'
    }

    It 'Should ignore <Difference>' -ForEach @(
        @{ Difference = 'CRLF line endings'; Text = "name: test`r`njobs:`r`n  a: b`r`n" }
        @{ Difference = 'a missing last line break'; Text = "name: test`njobs:`n  a: b" }
        @{ Difference = 'extra blank lines at the end'; Text = "name: test`njobs:`n  a: b`n`n`n" }
    ) {
        Get-MFTemplateHash -Path (& $writeFile "variant-$([guid]::NewGuid().Guid).yml" $Text) | Should -Be $lf
    }

    It 'Should ignore a byte order mark' {
        Get-MFTemplateHash -Path (& $writeFile 'bom.yml' "name: test`njobs:`n  a: b`n" ([Text.UTF8Encoding]::new($true))) | Should -Be $lf
    }

    It 'Should tell apart a change, even only in white space within a line' {
        Get-MFTemplateHash -Path (& $writeFile 'changed.yml' "name: test`njobs:`n  a:  b`n") | Should -Not -Be $lf
    }

    It 'Should take a file from the pipeline' {
        Get-Item (Join-Path $TestDrive 'lf.yml') | Get-MFTemplateHash | Should -Be $lf
    }

    It 'Should resolve a relative path from PowerShell''s location, not the process''s' {
        Push-Location $TestDrive
        try{ Get-MFTemplateHash -Path 'lf.yml' | Should -Be $lf }finally{ Pop-Location }
    }
}
