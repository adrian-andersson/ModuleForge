# NOTE: This lives in the dedicated /tests folder as the script under test is a resource template,
# and neither source/resource nor its tests are discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/Invoke-MFModuleAudit.ps1'

    #A project with these files, each path from its root with its text
    $newProject = {
        param([string]$Name, [hashtable]$Files)
        $root = Join-Path $TestDrive $Name
        $null = New-Item -ItemType Directory -Path $root
        @{ moduleName = $Name } | Export-Clixml (Join-Path $root 'moduleForgeConfig.xml')
        foreach($path in $Files.Keys)
        {
            $full = Join-Path $root $path
            $null = New-Item -ItemType Directory -Path (Split-Path -Path $full -Parent) -Force
            Set-Content -LiteralPath $full -Value $Files[$path]
        }
        $root
    }
    $checkOf = { param($Result, [string]$Name) $Result.Checks.Where({ $_.Name -eq $Name }, 'First')[0] }
}

Describe 'Invoke-MFModuleAudit' {
    Context 'LeftOut' {
        BeforeAll{
            $root = & $newProject 'leftOut' @{
                'source/functions/Get-Thing.ps1'          = 'function Get-Thing {}'
                'source/functions/Get-Thing.Tests.ps1'    = '#a test'
                'source/functions/Get-Notes.txt'          = 'notes'
                'source/functions/reports/Get-Old.skip.ps1' = 'function Get-Old {}'
                'source/private/Get-Helper.test.ps1'      = '#a test with the wrong name'
                'source/private/Get-Ignored.ps1'          = 'function Get-Ignored {}'
                'source/private/.mfignore'                = 'get-ignored.ps1'
                'source/classes/README.md'                = '# Classes'
                'source/resource/data.json'               = '{}'
                'source/functions/.gitignore'             = '*.log'
            }
            $check = & $checkOf (& $scriptPath -ProjectPath $root -Check LeftOut) 'LeftOut'
        }
        It 'Should list each file the build leaves out, with why' {
            $check.Status | Should -Be 'Findings'
            $reasons = @{}
            foreach($finding in $check.Findings){ $reasons[$finding.Path] = $finding.Reason }
            $reasons.Keys | Sort-Object | Should -Be @(
                'source/classes/README.md'
                'source/functions/Get-Notes.txt'
                'source/functions/reports/Get-Old.skip.ps1'
                'source/private/Get-Helper.test.ps1'
                'source/private/Get-Ignored.ps1'
            )
            $reasons['source/functions/Get-Notes.txt'] | Should -BeLike 'Not a .ps1 file*'
            $reasons['source/functions/reports/Get-Old.skip.ps1'] | Should -BeLike 'A .skip.ps1 name*'
            $reasons['source/private/Get-Helper.test.ps1'] | Should -BeLike '*Pester runs only .Tests.ps1 files*'
            $reasons['source/private/Get-Ignored.ps1'] | Should -Be 'Listed in source/private/.mfignore'
        }
        It 'Should leave out tests, the build''s own files, and folders the build copies rather than reads' {
            $check.Findings.Path | Should -Not -Contain 'source/functions/Get-Thing.Tests.ps1'
            $check.Findings.Path | Should -Not -Contain 'source/functions/.gitignore'
            $check.Findings.Path | Should -Not -Contain 'source/private/.mfignore'
            $check.Findings.Path | Should -Not -Contain 'source/resource/data.json'
        }
    }

    Context 'Untested' {
        It 'Should list built files with no test beside them or in tests' {
            $root = & $newProject 'untested' @{
                'source/functions/Get-Beside.ps1'       = 'function Get-Beside {}'
                'source/functions/Get-Beside.Tests.ps1' = '#a test'
                'source/functions/Get-Folder.ps1'       = 'function Get-Folder {}'
                'tests/sub/Get-Folder.Tests.ps1'        = '#a test'
                'source/private/Get-None.ps1'           = 'function Get-None {}'
                'source/classes/Thing.ps1'              = 'class Thing {}'
                'source/functions/Get-Skipped.skip.ps1' = 'function Get-Skipped {}'
            }
            $check = & $checkOf (& $scriptPath -ProjectPath $root -Check Untested) 'Untested'
            $check.Findings.Name | Sort-Object | Should -Be @('Get-None', 'Thing')
            ($check.Findings | Where-Object Name -eq 'Get-None').Reason | Should -Be 'No Get-None.Tests.ps1 in source or tests'
        }
    }

    Context 'Uncalled' {
        BeforeAll{
            $root = & $newProject 'uncalled' @{
                'source/functions/Get-Thing.ps1' = @'
function Get-Thing {
    [CmdletBinding()]
    param(
        [ArgumentCompleter({ Get-Completion })]
        [string]$Name
    )
    Get-Called
    $helper = 'Get-ByName'
    & $helper
}
'@
                'source/classes/Thing.ps1'        = 'class Thing { [string] Run(){ return (Get-FromClass) } }'
                'source/private/Get-Called.ps1'   = 'function Get-Called { Get-Nested }'
                'source/private/Get-Nested.ps1'   = 'function Get-Nested {}'
                'source/private/Get-Completion.ps1' = 'function Get-Completion {}'
                'source/private/Get-FromClass.ps1' = 'function Get-FromClass {}'
                'source/private/Get-ByName.ps1'   = 'function Get-ByName {}'
                'source/private/Get-Unused.ps1'   = 'function Get-Unused { function Get-Inner {}; Get-Inner; Get-Unused }'
                'source/private/Get-Tested.ps1'   = 'function Get-Tested {}'
                'source/private/Get-Tested.Tests.ps1' = 'Describe x { It y { Get-Tested } }'
            }
            $check = & $checkOf (& $scriptPath -ProjectPath $root -Check Uncalled) 'Uncalled'
            $reasons = @{}
            foreach($finding in $check.Findings){ $reasons[$finding.Name] = $finding.Reason }
        }
        It 'Should count a call from a function, a private function, a class method or an argument completer' {
            $reasons.Keys | Should -Not -Contain 'Get-Called'
            $reasons.Keys | Should -Not -Contain 'Get-Nested'
            $reasons.Keys | Should -Not -Contain 'Get-FromClass'
            $reasons.Keys | Should -Not -Contain 'Get-Completion'
        }
        It 'Should list a private function nothing calls, not counting itself, its own nested functions or its tests' {
            $reasons['Get-Unused'] | Should -Be 'Nothing in the module calls it'
            $reasons['Get-Tested'] | Should -Be 'Nothing in the module calls it'
            $reasons.Keys | Should -Not -Contain 'Get-Inner'
        }
        It 'Should say one named only in a string may be called by a name built at runtime' {
            $reasons['Get-ByName'] | Should -Be 'Not called as a command, but named in source/functions/Get-Thing.ps1, so it may be called by a name built at runtime'
            $check.Findings.Count | Should -Be 3
        }
    }

    It 'Should report every check as Clean for a project with nothing to find' {
        $root = & $newProject 'clean' @{
            'source/functions/Get-Thing.ps1'       = 'function Get-Thing { Get-Helper }'
            'source/functions/Get-Thing.Tests.ps1' = '#a test'
            'source/private/Get-Helper.ps1'        = 'function Get-Helper {}'
            'source/private/Get-Helper.Tests.ps1'  = '#a test'
        }
        $result = & $scriptPath -ProjectPath $root
        $result.ProjectPath | Should -Be (Resolve-Path -LiteralPath $root).ProviderPath
        $result.Checks.Name | Should -Be @('LeftOut', 'Untested', 'Uncalled')
        $result.Checks.Status | Should -Be @('Clean', 'Clean', 'Clean')
    }

    It 'Should find the project from its own folder, as scripts/ in a project' {
        $root = & $newProject 'fromScripts' @{ 'source/private/Get-Unused.ps1' = 'function Get-Unused {}' }
        $copy = Join-Path $root 'scripts/Invoke-MFModuleAudit.ps1'
        $null = New-Item -ItemType Directory -Path (Split-Path -Path $copy -Parent)
        Copy-Item -LiteralPath $scriptPath -Destination $copy
        $result = & $copy -Check Uncalled
        $result.Checks[0].Findings.Name | Should -Be 'Get-Unused'
    }

    It 'Should report nothing for a project with no source folder' {
        $result = & $scriptPath -ProjectPath (& $newProject 'empty' @{})
        $result.Checks.Status | Should -Be @('Clean', 'Clean', 'Clean')
    }
}
