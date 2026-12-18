[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFLinkItem'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A junction on Windows, as it needs no rights there, and a symbolic link elsewhere
    $linkType = if($IsWindows){ 'Junction' }else{ 'SymbolicLink' }
    #Under the temp folder, not TestDrive, as Pester walks TestDrive between blocks, and would follow the links
    $base = Join-Path ([IO.Path]::GetTempPath()) "mfLinks-$([guid]::NewGuid().Guid.Substring(0,8))"
    $root = Join-Path $base 'project'
    $outside = Join-Path $base 'outside'
    $null = New-Item -ItemType Directory -Path (Join-Path $root 'source/resource/scripts'), (Join-Path $root '.git/inner'), (Join-Path $root 'deep/er'), $outside -Force
    Set-Content -LiteralPath (Join-Path $root 'source/resource/scripts/Invoke-Thing.ps1') -Value 'thing'
    Set-Content -LiteralPath (Join-Path $outside 'secret.txt') -Value 'not the project''s'
    $null = New-Item -ItemType $linkType -Path (Join-Path $root 'scripts') -Target (Join-Path $root 'source/resource/scripts')
    $null = New-Item -ItemType $linkType -Path (Join-Path $root 'deep/er/away') -Target $outside
    #Back up the tree, which a walk that followed links would never finish
    $null = New-Item -ItemType $linkType -Path (Join-Path $root 'deep/loop') -Target $root
    #Inside .git, which is never walked
    $null = New-Item -ItemType $linkType -Path (Join-Path $root '.git/inner/hidden') -Target $outside

    $links = @(Get-MFLinkItem -Path $root)
    $byPath = @{}
    $links | ForEach-Object { $byPath[$_.RelativePath.Replace('\', '/')] = $_ }
}

AfterAll{
    #Links first, so removing the folders can't follow one
    if(Test-Path $root){ @(Get-MFLinkItem -Path $root) | ForEach-Object { $_.Item.Delete() } }
    Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction Ignore
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFLinkItem' {
    It 'Should find each link, wherever it is, but not inside .git' {
        @($byPath.Keys | Sort-Object) | Should -Be @('deep/er/away', 'deep/loop', 'scripts')
    }
    It 'Should say a link to a folder in the project is inside it, and where it points' {
        $byPath['scripts'].Inside | Should -BeTrue
        $byPath['scripts'].Target | Should -Be ([IO.Path]::GetFullPath((Join-Path $root 'source/resource/scripts')))
    }
    It 'Should count a link to the project itself as inside it' {
        $byPath['deep/loop'].Inside | Should -BeTrue
    }
    It 'Should say a link to a folder outside the project isn''t inside it' {
        $byPath['deep/er/away'].Inside | Should -BeFalse
        $byPath['deep/er/away'].Target | Should -Be ([IO.Path]::GetFullPath($outside))
    }
    It 'Should not go into a link, so nothing behind one is listed' {
        $links.RelativePath | Where-Object { $_ -match 'scripts[\\/].' } | Should -BeNullOrEmpty
    }
    It 'Should not count a folder whose name only starts the same as the project''s as inside it' {
        $sibling = Join-Path $base 'project-other'
        $null = New-Item -ItemType Directory -Path $sibling
        $link = New-Item -ItemType $linkType -Path (Join-Path $root 'sibling') -Target $sibling
        try{
            (Get-MFLinkItem -Path $root | Where-Object RelativePath -eq 'sibling').Inside | Should -BeFalse
        }finally{
            $link.Delete()
        }
    }
    It 'Should return nothing for a folder with no links' {
        $plain = Join-Path $TestDrive 'plain'
        $null = New-Item -ItemType Directory -Path (Join-Path $plain 'a/b') -Force
        @(Get-MFLinkItem -Path $plain).Count | Should -Be 0
    }
}
