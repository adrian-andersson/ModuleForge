[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFChangedTest'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A real repository: a release with functions and tests, then a branch's changes, committed and not
    $repo = Join-Path ([IO.Path]::GetTempPath()) "mfChanged-$([guid]::NewGuid().Guid.Substring(0,8))"
    $write = { param([string]$Path, [string]$Text) $full = Join-Path $repo $Path; $null = New-Item -ItemType Directory -Path (Split-Path $full -Parent) -Force; Set-Content -LiteralPath $full -Value $Text }
    $null = New-Item -ItemType Directory -Path $repo
    Push-Location $repo
    git -c init.defaultBranch=main init -q
    git config user.email 'test@example.invalid'
    git config user.name 'Test'
    & $write 'source/functions/Get-A.ps1' 'function Get-A { Get-B }'
    & $write 'source/functions/Get-A.Tests.ps1' 'Describe Get-A {}'
    & $write 'source/private/Get-B.ps1' 'function Get-B { 1 }'
    & $write 'source/private/Get-B.Tests.ps1' 'Describe Get-B {}'
    & $write 'source/private/Get-C.ps1' 'function Get-C { 1 }'
    & $write 'source/private/Get-D.ps1' 'function Get-D { 1 }'
    & $write 'source/private/Get-D.Tests.ps1' 'Describe Get-D {}'
    & $write 'tests/Workflow.Tests.ps1' 'Describe "the workflow" { It "reads pesterTest.yml" {} ; It "calls get-b" {} }'
    & $write 'docs/Workflow.Tests.ps1' 'Describe "not where Invoke-MFPester looks" { It "names Get-C" {} }'
    & $write 'source/resource/pesterTest.yml' 'on: push'
    & $write 'README.md' 'readme'
    git add -A
    git commit -q -m 'feat: first'
    git tag v1.0.0
    git switch -q -c feature
    #Committed on the branch
    & $write 'source/private/Get-B.ps1' 'function Get-B { 2 }'
    & $write 'source/resource/pesterTest.yml' 'on: pull_request'
    git commit -q -am 'fix: changes'
    #Not committed: a change, a new file, a changed test, and a deleted file
    & $write 'source/private/Get-C.ps1' 'function Get-C { 2 }'
    & $write 'README.md' 'readme, changed'
    & $write 'source/private/Get-D.Tests.ps1' 'Describe Get-D { It "works" {} }'
    & $write 'source/private/Get-E.ps1' 'function Get-E { 1 }'
    Remove-Item -LiteralPath (Join-Path $repo 'source/functions/Get-A.ps1')
    Pop-Location

    $changes = Get-MFChangedTest -ModulePath $repo -Since v1.0.0
}

AfterAll{
    Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction Ignore
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFChangedTest' {
    It 'Should list what changed, committed or not, and new files, but not deleted ones' {
        $changes.ChangedFiles | Should -Be @(
            'README.md'
            'source/private/Get-B.ps1'
            'source/private/Get-C.ps1'
            'source/private/Get-D.Tests.ps1'
            'source/private/Get-E.ps1'
            'source/resource/pesterTest.yml'
        )
    }

    It 'Should find the test beside a changed script, any test that names it, and a changed test itself' {
        $changes.TestFiles | Should -Contain 'source/private/Get-B.Tests.ps1'
        $changes.TestFiles | Should -Contain 'tests/Workflow.Tests.ps1'
        $changes.TestFiles | Should -Contain 'source/private/Get-D.Tests.ps1'
    }

    It 'Should leave out tests for what didn''t change, and tests outside the folders Invoke-MFPester.ps1 runs' {
        $changes.TestFiles | Should -Not -Contain 'source/functions/Get-A.Tests.ps1'
        $changes.TestFiles | Should -Not -Contain 'docs/Workflow.Tests.ps1'
        $changes.TestFiles.Count | Should -Be 3
    }

    It 'Should list the changed scripts under source no test names, not a README or a workflow' {
        $changes.Untested | Should -Be @('source/private/Get-C.ps1', 'source/private/Get-E.ps1')
    }

    It 'Should find nothing when nothing changed' {
        Push-Location $repo
        try{ git reset -q --hard; git clean -qfd }finally{ Pop-Location }
        $none = Get-MFChangedTest -ModulePath $repo -Since HEAD
        $none.ChangedFiles.Count | Should -Be 0
        $none.TestFiles.Count | Should -Be 0
    }
}

Describe 'Get-MFChangedTest -Affected' {
    BeforeAll{
        #Get-Report uses Get-Thing, which uses Get-Base. Get-Other uses nothing. Only Get-Base changes
        $affectedRepo = Join-Path ([IO.Path]::GetTempPath()) "mfAffected-$([guid]::NewGuid().Guid.Substring(0,8))"
        $put = { param([string]$Path, [string]$Text) $full = Join-Path $affectedRepo $Path; $null = New-Item -ItemType Directory -Path (Split-Path $full -Parent) -Force; Set-Content -LiteralPath $full -Value $Text }
        $null = New-Item -ItemType Directory -Path $affectedRepo
        Push-Location $affectedRepo
        try{
            git -c init.defaultBranch=main init -q
            git config user.email 'test@example.invalid'
            git config user.name 'Test'
            & $put 'source/private/Get-Base.ps1' 'function Get-Base { 1 }'
            & $put 'source/public/Get-Thing.ps1' 'function Get-Thing { Get-Base }'
            & $put 'source/public/Get-Thing.Tests.ps1' 'Describe Get-Thing {}'
            & $put 'source/public/reports/Get-Report.ps1' 'function Get-Report { Get-Thing }'
            & $put 'source/public/reports/Get-Report.Tests.ps1' 'Describe Get-Report {}'
            & $put 'source/public/Get-Other.ps1' 'function Get-Other { 1 }'
            & $put 'source/public/Get-Other.Tests.ps1' 'Describe Get-Other {}'
            git add -A
            git commit -q -m 'feat: first'
            & $put 'source/private/Get-Base.ps1' 'function Get-Base { 2 }'
        }finally{
            Pop-Location
        }

        #What Get-MFFolderItemDetails reads from the source, in its own shape: paths from the project root, with either separator
        function Get-MFFolderItemDetails { PARAM([string]$Path) }
        Mock Get-MFFolderItemDetails {
            @(
                [PSCustomObject]@{ Name = 'Get-Base.ps1'; relativePath = '.\source\private\Get-Base.ps1'; Dependencies = @() }
                [PSCustomObject]@{ Name = 'Get-Thing.ps1'; relativePath = '.\source\public\Get-Thing.ps1'; Dependencies = @([PSCustomObject]@{ Reference = 'Get-Base'; ReferenceFile = '.\source\private\Get-Base.ps1' }) }
                [PSCustomObject]@{ Name = 'Get-Report.ps1'; relativePath = '.\source\public\reports\Get-Report.ps1'; Dependencies = @([PSCustomObject]@{ Reference = 'Get-Thing'; ReferenceFile = './source/public/Get-Thing.ps1' }) }
                [PSCustomObject]@{ Name = 'Get-Other.ps1'; relativePath = '.\source\public\Get-Other.ps1'; Dependencies = @() }
            )
        }
    }

    AfterAll{
        Remove-Item -LiteralPath $affectedRepo -Recurse -Force -ErrorAction Ignore
    }

    It 'Should find the tests of everything that uses a changed file, directly or through others' {
        $affected = Get-MFChangedTest -ModulePath $affectedRepo -Since HEAD -Affected
        $affected.ChangedFiles | Should -Be @('source/private/Get-Base.ps1')
        $affected.AffectedFiles | Should -Be @('source/public/Get-Thing.ps1', 'source/public/reports/Get-Report.ps1')
        $affected.TestFiles | Should -Be @('source/public/Get-Thing.Tests.ps1', 'source/public/reports/Get-Report.Tests.ps1')
    }

    It 'Should still report a changed file with no test, but not an affected one' {
        (Get-MFChangedTest -ModulePath $affectedRepo -Since HEAD -Affected).Untested | Should -Be @('source/private/Get-Base.ps1')
    }

    It 'Should only read the dependencies with -Affected' {
        $changed = Get-MFChangedTest -ModulePath $affectedRepo -Since HEAD
        $changed.AffectedFiles.Count | Should -Be 0
        $changed.TestFiles.Count | Should -Be 0
        Should -Invoke Get-MFFolderItemDetails -Times 0 -Exactly
    }

    It 'Should warn, and find only the changed files'' own tests, when the dependencies can''t be read' {
        Mock Get-MFFolderItemDetails { throw 'no parse' }
        $affected = Get-MFChangedTest -ModulePath $affectedRepo -Since HEAD -Affected -WarningVariable warned -WarningAction SilentlyContinue
        $affected.AffectedFiles.Count | Should -Be 0
        "$warned" | Should -BeLike '*no parse*'
    }
}
