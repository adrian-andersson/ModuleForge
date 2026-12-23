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

        Context 'A file that says another file''s test tests it' {
            BeforeAll{
                #A function with the suppression, saying this in its Justification
                $paired = { param([string]$Name, [string]$Justification) "function $Name {`n    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('MFAuditUntested', '', Justification = '$Justification')]`n    [CmdletBinding()]`n    param()`n}" }
                $root = & $newProject 'pairedTests' @{
                    'source/functions/Remove-Thing.ps1'       = 'function Remove-Thing {}'
                    'source/functions/Remove-Thing.Tests.ps1' = 'Describe x { It y { Add-Thing; Remove-Thing } }'
                    'source/functions/Add-Thing.ps1'          = & $paired 'Add-Thing' 'Tested with its pair, in Remove-Thing.Tests.ps1'
                    'source/functions/Add-NoFile.ps1'         = & $paired 'Add-NoFile' 'Tested with its pair'
                    'source/functions/Add-Missing.ps1'        = & $paired 'Add-Missing' 'Tested in Remove-Other.Tests.ps1'
                    'source/functions/Add-Unnamed.ps1'        = & $paired 'Add-Unnamed' 'Tested in Remove-Thing.Tests.ps1'
                    'source/functions/Add-OtherRule.ps1'      = "function Add-OtherRule {`n    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'See Remove-Thing.Tests.ps1')]`n    param()`n}"
                }
                $findings = (& $checkOf (& $scriptPath -ProjectPath $root -Check Untested) 'Untested').Findings
                $reasonOf = { param([string]$Name) ($findings | Where-Object Name -eq $Name).Reason }
            }

            It 'Should leave it out when the test file it names is there, and names it' {
                $findings.Name | Should -Not -Contain 'Add-Thing'
            }

            It 'Should still list one whose Justification names no test file, saying so' {
                & $reasonOf 'Add-NoFile' | Should -Be 'No Add-NoFile.Tests.ps1 in source or tests. Its MFAuditUntested suppression must name the .Tests.ps1 file that tests it, in its Justification'
            }

            It 'Should still list one that names a test file that isn''t there' {
                & $reasonOf 'Add-Missing' | Should -Be "No Add-Missing.Tests.ps1 in source or tests. Its MFAuditUntested suppression names Remove-Other.Tests.ps1, which isn't in source or tests"
            }

            It 'Should still list one the test file it names doesn''t mention' {
                & $reasonOf 'Add-Unnamed' | Should -Be "No Add-Unnamed.Tests.ps1 in source or tests. Its MFAuditUntested suppression names Remove-Thing.Tests.ps1, which doesn't mention Add-Unnamed"
            }

            It 'Should not read a suppression of another rule as the claim' {
                & $reasonOf 'Add-OtherRule' | Should -Be 'No Add-OtherRule.Tests.ps1 in source or tests'
            }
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
                'source/private/Register-Thing.ps1' = "function Register-Thing {}`nRegister-Thing"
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
        It 'Should count a call in its own file outside the function, which runs when the module is imported' {
            $reasons.Keys | Should -Not -Contain 'Register-Thing'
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

    Context 'Undefined' {
        BeforeAll{
            $function = @'
function Get-Thing
{
    [Alias('gt')]
    [CmdletBinding()]
    PARAM([string]$Kind)
    function Get-Inner { 'inner' }
    Set-Alias -Name gx -Value Get-Thing
    New-Alias gy Get-Thing
    Get-Inner; Get-Helper; gt; gx; gy
    Get-Missing -Name x
    Get-Missing -Name y
    Get-Process | Out-Null
    Microsoft.PowerShell.Management\Get-Item .
    % { $_ }
    & "Get-$Kind"
    & $Kind
    ./tool.ps1
    mf-no-such-program-here
    nosuchprogramhere
    if(Get-Command -Name 'Get-Optional' -ErrorAction SilentlyContinue){ Get-Optional }
    if(gcm Get-Later){ Get-Later }
    Get-Later
    if(Get-Command -Name 'Get-Other'){ Get-Unchecked }
}
'@
            $root = & $newProject 'undefined' @{
                'source/functions/Get-Thing.ps1' = $function
                'source/private/Get-Helper.ps1'  = 'function Get-Helper { Invoke-Pester -Path x }'
                'BuildDependencies.psd1'         = "@{ PSScriptAnalyzer = @{ version = '1.25.0' } }"
            }
            $check = & $checkOf (& $scriptPath -ProjectPath $root -Check Undefined) 'Undefined'
            $reasons = @{}
            foreach($finding in $check.Findings){ $reasons[$finding.Name] = $finding.Reason }
        }
        It 'Should list each command nothing provides once a file, with the line it''s first called at, naming the modules it looked in' {
            $reasons['Get-Missing'] | Should -BeLike "Called at line 10, but nothing provides it:*exported by a module in RequiredModules or BuildDependencies.psd1 (PSScriptAnalyzer)*"
            $check.Findings.Where({ $_.Name -eq 'Get-Missing' }).Count | Should -Be 1
            $check.Findings.Where({ $_.Name -eq 'Get-Missing' })[0].Path | Should -Be 'source/functions/Get-Thing.ps1'
        }
        It 'Should count the project''s functions, nested ones and aliases, PowerShell''s own commands, and module-qualified names' {
            foreach($provided in 'Get-Inner', 'Get-Helper', 'gt', 'gx', 'gy', 'Get-Process', 'Out-Null', 'Get-Item', '%', 'Set-Alias', 'New-Alias')
            {
                $reasons.ContainsKey($provided) | Should -BeFalse -Because "$provided is provided"
            }
        }
        It 'Should name a module the command was found in that the project doesn''t list' {
            $reasons['Invoke-Pester'] | Should -BeLike 'Called at line 1, and found in Pester, which isn''t in RequiredModules or BuildDependencies.psd1*Add Pester to RequiredModules*'
        }
        It 'Should list a name built at runtime as unknown, and leave a variable call and a script path alone' {
            $reasons['"Get-$Kind"'] | Should -BeLike 'Called at line 15 by a name built at runtime, so it can''t be checked*'
            $reasons.Keys | Should -Not -Contain './tool.ps1'
            $check.Findings.Name | Should -Not -Contain '$Kind'
        }
        It 'Should say a name with no hyphen is most likely a program that isn''t on the PATH' {
            $reasons['nosuchprogramhere'] | Should -BeLike "Called at line 19, but there's no program by that name on this machine's PATH*which platforms have it"
            $reasons['mf-no-such-program-here'] | Should -BeLike 'Called at line 18, but nothing provides it*'
        }
        It 'Should leave out a call inside a check that the same command exists, and list one outside it or after another command''s check' {
            $reasons.Keys | Should -Not -Contain 'Get-Optional'
            $reasons['Get-Later'] | Should -BeLike 'Called at line 22, but nothing provides it*'
            $reasons['Get-Unchecked'] | Should -BeLike 'Called at line 23, but nothing provides it*'
        }
        It 'Should name a dependency that isn''t installed as not checked, not as where the command comes from' {
            $root = & $newProject 'undefinedRequired' @{ 'source/functions/Get-Thing.ps1' = 'function Get-Thing { Get-Missing }' }
            @{ moduleName = 'undefinedRequired'; RequiredModules = @('Not.Installed.Anywhere', @{ ModuleName = 'Also.Not.Installed'; ModuleVersion = '1.0.0' }) } | Export-Clixml (Join-Path $root 'moduleForgeConfig.xml')
            $finding = (& $checkOf (& $scriptPath -ProjectPath $root -Check Undefined) 'Undefined').Findings
            $finding.Reason | Should -BeLike '*(Not.Installed.Anywhere, Also.Not.Installed). Not checked against Not.Installed.Anywhere, which isn''t installed here; Also.Not.Installed, which isn''t installed here.*'
            $finding.Reason | Should -Not -BeLike '*may come from*'
        }
        It 'Should count a command a listed dependency exports, from the copy installed here' {
            $root = & $newProject 'undefinedExported' @{
                'source/functions/Get-Thing.ps1' = 'function Get-Thing { Invoke-Pester -Path x }'
                'BuildDependencies.psd1'         = "@{ Pester = @{ version = '6.0.0' } }"
            }
            (& $checkOf (& $scriptPath -ProjectPath $root -Check Undefined) 'Undefined').Status | Should -Be 'Clean'
        }
    }

    Context 'TestSize' {
        BeforeAll{
            #A function of 2 code lines, and tests of 60 and 40, as one assertion a line, with help and blank lines that don't count
            $assertions = { param([int]$Count) (1..$Count | ForEach-Object { "Get-Thing | Should -Be $_" }) -join "`n" }
            $help = "<#`n.SYNOPSIS`n    Help, which isn't code`n#>`n`n"
            $root = & $newProject 'testSize' @{
                'source/functions/Get-Long.ps1'        = "${help}function Get-Long {`n'long'`n}"
                'tests/Get-Long.Tests.ps1'             = "#A comment`n`n$(& $assertions 60)"
                'source/functions/Get-Short.ps1'       = "function Get-Short {`n'short'`n}"
                'source/functions/Get-Short.Tests.ps1' = & $assertions 40
                'source/functions/Get-Big.ps1'         = "function Get-Big {`n$(& $assertions 20)`n}"
                'source/functions/Get-Big.Tests.ps1'   = & $assertions 60
                'source/private/Get-None.ps1'          = 'function Get-None {}'
            }
            $check = & $checkOf (& $scriptPath -ProjectPath $root -Check TestSize) 'TestSize'
        }
        It 'Should list a test at least 5 times its code and 50 lines long, counting neither comments, help nor blank lines, as a hint' {
            $check.Status | Should -Be 'Hints'
            $check.Findings.Name | Should -Be 'Get-Long'
            $check.Findings[0].Path | Should -Be 'tests/Get-Long.Tests.ps1'
            $check.Findings[0].Reason | Should -BeLike '60 code lines, 20 times the 3 in source/functions/Get-Long.ps1. Only a hint*'
        }
        It 'Should leave out a short test, a test near its code''s size, and code with no test' {
            $check.Findings.Name | Should -Not -Contain 'Get-Short'
            $check.Findings.Name | Should -Not -Contain 'Get-Big'
            $check.Findings.Name | Should -Not -Contain 'Get-None'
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
        $result.Checks.Name | Should -Be @('LeftOut', 'Untested', 'Uncalled', 'Undefined', 'TestSize')
        $result.Checks.Status | Should -Be @('Clean', 'Clean', 'Clean', 'Clean', 'Clean')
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
        $result.Checks.Status | Should -Be @('Clean', 'Clean', 'Clean', 'Clean', 'Clean')
    }
}
