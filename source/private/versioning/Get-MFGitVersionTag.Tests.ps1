[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    #Dependencies by filename anywhere under source/, loaded in this order
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ConvertTo-MFSemver.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Get-MFGitVersionTag'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $startLocation = Get-Location
    #A real repository, as the function reads tags with git
    $repo = Join-Path ([IO.Path]::GetTempPath()) "mfVersionTag-$([guid]::NewGuid().Guid.Substring(0,8))"
    $null = New-Item -ItemType Directory -Path $repo
    Set-Location $repo
    git -c init.defaultBranch=main init --quiet
    git config user.email 'test@example.com'
    git config user.name 'Ada Lovelace'
    git config commit.gpgsign false
    git commit --quiet --allow-empty -m 'chore: first commit'
    'v1.0.0','v1.10.0','v1.9.0','v1.10.0-prev002','v1.10.0-prev010','release-notes','v2.0','v3.0.0.0','05.0.0','V4.0.0' | ForEach-Object { git tag $_ }
    $result = @(Get-MFGitVersionTag)
}

AfterAll{
    Set-Location $startLocation
    #Git makes its object files read-only, so remove the repository with -Force
    Remove-Item -Path $repo -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFGitVersionTag' {
    It 'Should give only the semantic version tags, newest version first, not by name' {
        $result.Tag | Should -Be @('v1.10.0','v1.10.0-prev010','v1.10.0-prev002','v1.9.0','v1.0.0')
    }

    It 'Should give each tag''s version as a semver' {
        $result[0].Version | Should -BeOfType [semver]
        $result[1].Version.ToString() | Should -Be '1.10.0-prev010'
    }

    It 'Should give nothing when there are no tags' {
        $empty = Join-Path ([IO.Path]::GetTempPath()) "mfVersionTagEmpty-$([guid]::NewGuid().Guid.Substring(0,8))"
        $null = New-Item -ItemType Directory -Path $empty
        try{
            Set-Location $empty
            git -c init.defaultBranch=main init --quiet
            @(Get-MFGitVersionTag).Count | Should -Be 0
        }finally{
            Set-Location $repo
            Remove-Item -Path $empty -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'Should throw when git can''t read the tags, such as outside a repository' {
        $outside = Join-Path ([IO.Path]::GetTempPath()) "mfVersionTagOutside-$([guid]::NewGuid().Guid.Substring(0,8))"
        $null = New-Item -ItemType Directory -Path $outside
        try{
            Set-Location $outside
            $env:GIT_CEILING_DIRECTORIES = Split-Path -Path $outside -Parent
            { Get-MFGitVersionTag } | Should -Throw '*Unable to read the git tags*'
        }finally{
            Remove-Item env:GIT_CEILING_DIRECTORIES -ErrorAction Ignore
            Set-Location $repo
            Remove-Item -Path $outside -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
