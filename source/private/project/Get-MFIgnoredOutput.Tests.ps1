[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    . (join-path -path $projectRoot -childPath 'tests/fixtures/GitRepoFixture.ps1')

    #Load This File
    $functionName = 'Get-MFIgnoredOutput'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $repositories = [Collections.Generic.List[string]]::new()
    $newRepository = {
        param([hashtable]$Files)
        $path = New-MFTestGitRepo -History @(@{ Message = 'feat: start'; Files = $Files })
        $repositories.Add($path)
        $path
    }
}

AfterAll{
    foreach($repository in $repositories){ Remove-Item -LiteralPath $repository -Recurse -Force -ErrorAction SilentlyContinue }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFIgnoredOutput' {
    It 'Should find both ignored with <Case>' -ForEach @(
        @{ Case = 'New-MFProject''s entries'; Ignore = "/build/`ncoverage.xml`n" }
        @{ Case = 'a pattern without slashes'; Ignore = "build`n*.xml`n" }
    ) {
        $ignored = Get-MFIgnoredOutput -ModulePath (& $newRepository @{ '.gitignore' = $Ignore })
        $ignored.Build | Should -BeTrue
        $ignored.Coverage | Should -BeTrue
    }

    It 'Should find neither ignored without a .gitignore' {
        $ignored = Get-MFIgnoredOutput -ModulePath (& $newRepository @{ 'README.md' = "# Readme`n" })
        $ignored.Build | Should -BeFalse
        $ignored.Coverage | Should -BeFalse
    }

    It 'Should find only the one the .gitignore has' {
        $ignored = Get-MFIgnoredOutput -ModulePath (& $newRepository @{ '.gitignore' = "/build/`n" })
        $ignored.Build | Should -BeTrue
        $ignored.Coverage | Should -BeFalse
    }

    It 'Should read a project in a folder of the repository from that folder' {
        $repository = & $newRepository @{ 'MyModule/.gitignore' = "/build/`ncoverage.xml`n"; 'README.md' = "# Readme`n" }
        $ignored = Get-MFIgnoredOutput -ModulePath (Join-Path $repository 'MyModule')
        $ignored.Build | Should -BeTrue
        $ignored.Coverage | Should -BeTrue
        (Get-MFIgnoredOutput -ModulePath $repository).Build | Should -BeFalse -Because 'MyModule''s .gitignore covers only its own folder'
    }

    It 'Should throw outside a git repository' {
        $folder = Join-Path $TestDrive 'notRepository'
        $null = New-Item -ItemType Directory -Path $folder
        #A ceiling, so git doesn't find a repository the temp folder is inside
        $env:GIT_CEILING_DIRECTORIES = $TestDrive
        try{
            { Get-MFIgnoredOutput -ModulePath $folder } | Should -Throw '*isn''t in a git repository*'
        }finally{
            Remove-Item -Path Env:GIT_CEILING_DIRECTORIES
        }
    }
}
