[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $base = Join-Path ([IO.Path]::GetTempPath()) "mfDefaultBranch-$([guid]::NewGuid().Guid.Substring(0,8))"
    $newRepo = {
        param([string]$Name, [string]$Branch, [switch]$Commit)
        $path = Join-Path $base $Name
        $null = New-Item -ItemType Directory -Path $path -Force
        git -c "init.defaultBranch=$Branch" init -q $path
        git -C $path config user.email 'test@example.invalid'
        git -C $path config user.name 'Test'
        if($Commit){ git -C $path commit -q --allow-empty -m 'feat: first' }
        $path
    }
}

AfterAll{
    Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction Ignore
}

Describe 'Get-MFDefaultBranch' {
    It 'takes what origin says, whatever branches are here' {
        $origin = & $newRepo 'origin' 'trunk' -Commit
        $clone = Join-Path $base 'clone'
        git clone -q $origin $clone 2>$null
        git -C $clone switch -q -c main
        Get-MFDefaultBranch -ModulePath $clone | Should -BeExactly 'trunk'
    }

    It 'uses <_> when there''s no remote, from another branch too' -ForEach 'main','master' {
        $path = & $newRepo "local-$_" $_ -Commit
        git -C $path switch -q -c feat/thing
        Get-MFDefaultBranch -ModulePath $path | Should -BeExactly $_
    }

    It 'uses the branch the first commit will be on, in a repository without one' {
        Get-MFDefaultBranch -ModulePath (& $newRepo 'unborn' 'trunk') | Should -BeExactly 'trunk'
    }

    It 'doesn''t take a branch of another name for the default' {
        Get-MFDefaultBranch -ModulePath (& $newRepo 'other' 'feat/thing' -Commit) | Should -BeNullOrEmpty
    }

    It 'returns nothing outside a repository' {
        $path = Join-Path $base 'plain'
        $null = New-Item -ItemType Directory -Path $path -Force
        Get-MFDefaultBranch -ModulePath $path | Should -BeNullOrEmpty
    }
}
