[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Publish-MFStagedBuild'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A project's build folder, with a new build staged, and the last one when it's given
    $newBuild = {
        param([string]$Name, [switch]$WithLast)
        $build = Join-Path $TestDrive $Name 'build'
        $null = New-Item -ItemType Directory -Path (Join-Path $build '.staging/MyModule') -Force
        Set-Content -LiteralPath (Join-Path $build '.staging/MyModule/MyModule.psm1') -Value 'new'
        if($WithLast)
        {
            $null = New-Item -ItemType Directory -Path (Join-Path $build 'MyModule') -Force
            Set-Content -LiteralPath (Join-Path $build 'MyModule/MyModule.psm1') -Value 'last'
            Set-Content -LiteralPath (Join-Path $build 'MyModule/gone.ps1') -Value 'only in the last'
        }
        $build
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Publish-MFStagedBuild' {
    It 'Should replace the whole of the last build' {
        $build = & $newBuild 'replace' -WithLast
        Publish-MFStagedBuild -StagingFolder (Join-Path $build '.staging') -ModuleName 'MyModule'
        Get-Content -LiteralPath (Join-Path $build 'MyModule/MyModule.psm1') | Should -Be 'new'
        Test-Path -LiteralPath (Join-Path $build 'MyModule/gone.ps1') | Should -BeFalse
    }

    It 'Should work with no last build, in a folder with brackets in its name' {
        $build = & $newBuild 'first [1]'
        Publish-MFStagedBuild -StagingFolder (Join-Path $build '.staging') -ModuleName 'MyModule'
        Get-Content -LiteralPath (Join-Path $build 'MyModule/MyModule.psm1') | Should -Be 'new'
    }

    It 'Should put the last build back when the new one can''t be moved in, and say so' {
        $build = & $newBuild 'blocked' -WithLast
        Remove-Item -LiteralPath (Join-Path $build '.staging/MyModule') -Recurse
        { Publish-MFStagedBuild -StagingFolder (Join-Path $build '.staging') -ModuleName 'MyModule' } | Should -Throw '*the last build is still there*'
        Get-Content -LiteralPath (Join-Path $build 'MyModule/MyModule.psm1') | Should -Be 'last'
    }
}
