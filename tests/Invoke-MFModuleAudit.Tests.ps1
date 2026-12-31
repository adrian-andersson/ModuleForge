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

    Context 'Clash' {
        BeforeAll{
            $clashOf = { param([string]$Root) (& $scriptPath -ProjectPath $Root -Check Clash).Checks[0] }
        }
        It 'Should name a function, a class or an enum defined twice, wherever each is, with the line of each' {
            $root = & $newProject 'clashTwice' @{
                'source/functions/Get-Thing.ps1'       = 'function Get-Thing {}'
                'source/private/helpers/Things.ps1'    = "`nfunction get-thing {}`nfunction Get-Other {}"
                'source/classes/Ticket.ps1'            = 'class Ticket {}'
                'source/enums/Kinds.ps1'               = 'enum Ticket { One }'
            }
            $check = & $clashOf $root
            $check.Status | Should -Be 'Findings'
            $check.Findings.Name | Should -Be @('Get-Thing', 'Ticket')
            $check.Findings[0].Reason | Should -BeLike 'Defined 2 times: a function in source/functions/Get-Thing.ps1:1, and a function in source/private/helpers/Things.ps1:2. Whichever the build adds last silently replaces the rest*'
            $check.Findings[1].Reason | Should -BeLike 'Defined 2 times: an enum in *, and a class in source/classes/Ticket.ps1:1. PowerShell can''t load one module with both*'
        }
        It 'Should say an alias hides a function with its name' {
            $root = & $newProject 'clashAlias' @{
                'source/functions/Get-Thing.ps1'    = 'function Get-Thing { [Alias(''Get-OldThing'')]PARAM() }'
                'source/functions/Get-OldThing.ps1' = 'function Get-OldThing {}'
            }
            $finding = (& $clashOf $root).Findings
            $finding.Name | Should -Be 'Get-OldThing'
            $finding.Reason | Should -BeLike '*an alias of Get-Thing in source/functions/Get-Thing.ps1:1. An alias comes before a function, so the function is never called by its name*'
        }
        It 'Should leave out one of two in an if, and a helper inside a function' {
            $root = & $newProject 'clashChoice' @{
                'source/private/Get-Path.ps1'   = 'if($IsWindows){ function Get-Path {} }else{ function Get-Path {} }'
                'source/functions/Get-One.ps1'  = 'function Get-One { function Get-Inner {}; Get-Inner }'
                'source/functions/Get-Two.ps1'  = 'function Get-Two { function Get-Inner {}; Get-Inner }'
            }
            (& $clashOf $root).Status | Should -Be 'Clean'
        }
        It 'Should name a function or an alias that PowerShell has its own of, unless a suppression says why' {
            $root = & $newProject 'clashBuiltIn' @{
                'source/functions/Get-Content.ps1'   = 'function Get-Content {}'
                'source/functions/Get-Thing.ps1'     = 'function Get-Thing { [Alias(''dir'')]PARAM() }'
                'source/functions/Get-Clipboard.ps1' = "function Get-Clipboard {`n[Diagnostics.CodeAnalysis.SuppressMessageAttribute('MFAuditClash', 'Get-Clipboard', Justification = 'Also reads images')]`nPARAM()`n}"
            }
            $check = & $clashOf $root
            $check.Findings.Name | Sort-Object | Should -Be @('dir', 'Get-Content')
            $check.Findings.Where({ $_.Name -eq 'dir' })[0].Reason | Should -BeLike 'An alias of Get-Thing, at line 1, with the name of one of PowerShell''s own commands*'
            $check.Justified.Name | Should -Be 'Get-Clipboard'
            $check.Justified.Reason | Should -BeLike '*on purpose: Also reads images'
        }
        It 'Should list a suppression that no longer applies, or has no reason' {
            $root = & $newProject 'clashStale' @{
                'source/functions/Get-Thing.ps1'     = "function Get-Thing {`n[Diagnostics.CodeAnalysis.SuppressMessageAttribute('MFAuditClash', 'Get-Content', Justification = 'It was called that')]`nPARAM()`n}"
                'source/functions/Get-Clipboard.ps1' = "function Get-Clipboard {`n[Diagnostics.CodeAnalysis.SuppressMessageAttribute('MFAuditClash', 'Get-Clipboard')]`nPARAM()`n}"
            }
            $check = & $clashOf $root
            $check.Findings.Where({ $_.Path -eq 'source/functions/Get-Thing.ps1:2' })[0].Reason | Should -BeLike '*names Get-Content, which isn''t a name of this function*Remove it'
            $check.Findings.Name | Should -Contain 'Get-Clipboard'
            $check.Justified | Should -BeNullOrEmpty
        }
        It 'Should name two built files with the same name, whatever their case, but not a test beside its function' {
            $root = & $newProject 'clashFiles' @{
                'source/functions/Get-Thing.ps1'       = 'function Get-Thing {}'
                'source/functions/Get-Thing.Tests.ps1' = '#a test'
                'source/private/old/get-thing.ps1'     = 'function Get-OldThing {}'
            }
            $finding = (& $clashOf $root).Findings
            $finding.Reason | Should -BeLike 'The same file name as source/private/old/get-thing.ps1*'
        }
        It 'Should name what git has that differs only in case, or that Windows can''t have, once for a folder' {
            $root = & $newProject 'clashGit' @{ 'source/functions/Get-Thing.ps1' = 'function Get-Thing {}' }
            #Written into git's list of files alone, as this machine may not be able to have them. Git for Windows refuses
            #to add such a name unless it's told not to check
            git -C $root init -q
            git -C $root config core.protectNTFS false
            git -C $root add source
            $blob = git -C $root rev-parse ':source/functions/Get-Thing.ps1'
            foreach($path in 'source/functions/get-thing.ps1', 'source/Resource/a.txt', 'source/resource/b.txt', 'source/resource/what?.txt', 'tests/Aux.Tests.ps1')
            {
                git -C $root -c core.protectNTFS=false update-index --add --cacheinfo "100644,$blob,$path"
            }
            $findings = (& $clashOf $root).Findings
            $found = @{}
            foreach($finding in $findings){ $found[$finding.Path] = $finding.Reason }
            $findings | Should -HaveCount 4
            $found.Keys.Where({ $_ -ceq 'source/functions/get-thing.ps1' -or $_ -ceq 'source/functions/Get-Thing.ps1' }) | Should -HaveCount 1
            $found['source/resource'] | Should -BeLike 'Differs only in case from source/*esource*'
            $found['source/resource/what?.txt'] | Should -BeLike 'Its name has ? in it, so Windows can''t have it*'
            $found['tests/Aux.Tests.ps1'] | Should -BeLike 'Its name is Aux, which Windows keeps for a device*'
        }
        It 'Should leave git''s exit code as it was, outside a repository' {
            $root = & $newProject 'clashNoGit' @{ 'source/functions/Get-Thing.ps1' = 'function Get-Thing {}' }
            $global:LASTEXITCODE = 0
            (& $clashOf $root).Status | Should -Be 'Clean'
            $global:LASTEXITCODE | Should -Be 0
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

    Context 'Similar' {
        BeforeAll{
            #A function whose body is a block of code with these names and values, and lines of its own before and after
            $copy = {
                param([string]$Name, [string]$Variable = 'item', [string]$Limit = '10', [string]$Suppress, [string]$Own = 'Get-Date')
                @"
function $Name
{
    $Suppress
    param([string]`$Path)
    $Own
    #A comment, which doesn't count
    foreach(`$$Variable in Get-ChildItem -Path `$Path -Recurse -File)
    {
        if(`$$Variable.Length -gt $Limit -and `$$Variable.Extension -eq '.txt')
        {
            `$text = Get-Content -LiteralPath `$$Variable.FullName -Raw
            Write-Output ([PSCustomObject]@{ Name = `$$Variable.Name; Text = `$text.Trim(); Lines = (`$text -split 'x').Count })
        }
    }
}
"@
            }
            $suppress = { param([string]$Other, [string]$Why = 'they are read by different people') "[Diagnostics.CodeAnalysis.SuppressMessageAttribute('MFAuditSimilar', '$Other', Justification = '$Why')]" }
            $audit = { param([string]$Name, [hashtable]$Files) & $checkOf (& $scriptPath -ProjectPath (& $newProject $Name $Files) -Check Similar) 'Similar' }
        }
        It 'Should list a block two functions share once their names and values are ignored, with where the values differ, as a hint' {
            $check = & $audit 'similarPair' @{
                'source/functions/Get-One.ps1' = & $copy 'Get-One'
                'source/private/Get-Two.ps1'   = & $copy 'Get-Two' -Variable 'file' -Limit '25' -Own 'Get-Random -Maximum 3'
                'source/private/Get-Other.ps1' = 'function Get-Other { param() Get-Process | Where-Object { $_.CPU -gt 5 } | Sort-Object -Property CPU -Descending | Select-Object -First 3 }'
            }
            $check.Status | Should -Be 'Hints'
            $check.Findings.Count | Should -Be 1
            $check.Findings[0].Name -split ', ' | Sort-Object | Should -Be @('Get-One', 'Get-Two')
            $check.Findings[0].Reason | Should -BeLike '*9 lines in*'
            $check.Findings[0].Reason | Should -Match 'source/functions/Get-One\.ps1:\d+'
            $check.Findings[0].Reason | Should -Match 'Their values differ: (10 at line 9 and 25|25 at line 9 and 10) at line 9'
            $check.Findings[0].Reason | Should -Not -BeLike '*Changed on this branch*'
            $LASTEXITCODE | Should -BeIn @($null, 0) -Because 'git fails outside a repository, which isn''t the audit failing'
        }
        It 'Should say what to do about it, consolidating before justifying' {
            $check = & $audit 'similarNote' @{ 'source/private/Get-One.ps1' = & $copy 'Get-One'; 'source/private/Get-Two.ps1' = & $copy 'Get-Two' }
            $check.Note | Should -Match '1\. Move .*private function.* 2\. .*extra parameter.* 3\. .*MFAuditSimilar'
            $check.Findings[0].Reason | Should -Not -BeLike '*values differ*'
        }
        It 'Should give one finding for a block that several functions share' {
            $check = & $audit 'similarMany' @{
                'source/private/Get-One.ps1'   = & $copy 'Get-One'
                'source/private/Get-Two.ps1'   = & $copy 'Get-Two'
                'source/private/Get-Three.ps1' = & $copy 'Get-Three'
            }
            $check.Findings.Count | Should -Be 1
            $check.Findings[0].Name -split ', ' | Sort-Object | Should -Be @('Get-One', 'Get-Three', 'Get-Two')
        }
        It 'Should name the first of several blocks of the same length, so it names the same lines on every run' {
            #Eight blocks both functions have, each with commands of its own, and further apart in one function than the other. What's
            #between them differs, so no block is longer than the rest
            $blocks = {
                param([string]$Name, [string]$Own, [int]$Apart)
                "function $Name {"
                foreach($number in 1..8)
                {
                    "    Get-$Own$(" -$Own" * ($number * $Apart))"
                    "    foreach(`$item in Get-Part$number -Path `$Path){ if(`$item.Size$number -gt 5){ Set-Part$number -Path `$item.Path$number -Value (`$item.Text$number.Trim() + 'x') -Force; Write-Part$number -Name `$item.Name$number -Count (`$item.Lines$number.Count) } }"
                }
                "    Get-$Own"
                '}'
            }
            $check = & $audit 'similarSameLength' @{
                'source/private/Get-One.ps1' = & $blocks 'Get-One' 'First' 1
                'source/private/Get-Two.ps1' = & $blocks 'Get-Two' 'Second' 2
            }
            $check.Findings.Count | Should -Be 1
            $check.Findings[0].Reason | Should -BeLike '*and 7 shorter blocks,*'
            $check.Findings[0].Reason | Should -BeLike '*source/private/Get-One.ps1:3)*'
            $check.Findings[0].Reason | Should -BeLike '*source/private/Get-Two.ps1:3)*'
        }
        It 'Should leave out a table of values, short code, and functions that share nothing' {
            $table = { param([string]$Name) "function $Name {
    @{
$((1..30 | ForEach-Object { "        '$Name$_' = '$_'" }) -join "
")
    }
}" }
            $check = & $audit 'similarNone' @{
                'source/private/Get-A.ps1' = & $table 'Get-A'
                'source/private/Get-B.ps1' = & $table 'Get-B'
                'source/private/Get-C.ps1' = 'function Get-C { param($Path) (Get-Content -Path $Path).Trim() }'
                'source/private/Get-D.ps1' = 'function Get-D { param($Path) (Get-Content -Path $Path).Trim() }'
            }
            $check.Status | Should -Be 'Clean'
            $check.Note | Should -BeNullOrEmpty
            $check.Justified.Count | Should -Be 0
        }
        It 'Should move a block to Justified, with the reason, when <Case> names the other' -ForEach @(
            @{ Case = 'the first function'; One = 'Get-Two'; Two = '' }
            @{ Case = 'the second function'; One = ''; Two = 'Get-One' }
        ) {
            $check = & $audit "similarJustified$One$Two" @{
                'source/private/Get-One.ps1' = & $copy 'Get-One' -Suppress $(if($One){ & $suppress $One })
                'source/private/Get-Two.ps1' = & $copy 'Get-Two' -Suppress $(if($Two){ & $suppress $Two })
            }
            $check.Status | Should -Be 'Clean'
            $check.Findings.Count | Should -Be 0
            $check.Justified.Count | Should -Be 1
            $check.Justified[0].Reason | Should -BeLike '*they are read by different people. 11 lines in *'
        }
        It 'Should keep listing a block some of its functions don''t justify, with the reasons it does have' {
            $files = @{
                'source/private/Get-One.ps1'   = & $copy 'Get-One' -Suppress (& $suppress 'Get-Two')
                'source/private/Get-Two.ps1'   = & $copy 'Get-Two'
                'source/private/Get-Three.ps1' = & $copy 'Get-Three'
            }
            $check = & $audit 'similarPart' $files
            $check.Findings.Count | Should -Be 1
            $check.Findings[0].Reason | Should -BeLike '*Justified in part: Get-One is like Get-Two: they are read by different people'
            #A function can have several, one for each function it's like
            $files['source/private/Get-One.ps1'] = & $copy 'Get-One' -Suppress "$(& $suppress 'Get-Two')
$(& $suppress 'Get-Three' 'another reason')"
            $check = & $audit 'similarWhole' $files
            $check.Status | Should -Be 'Clean'
            $check.Justified[0].Reason | Should -BeLike '*different people*another reason*'
        }
        It 'Should list a suppression that <Case>' -ForEach @(
            @{ Case = 'gives no justification'; Id = 'why'; Other = 'Get-Two'; Why = ''; Expected = '*names Get-Two, but gives no Justification' }
            @{ Case = 'names a function that isn''t there'; Id = 'gone'; Other = 'Get-Gone'; Why = 'on purpose'; Expected = '*names Get-Gone, which isn''t in the module*Remove it' }
            @{ Case = 'names a function that is no longer alike'; Id = 'unlike'; Other = 'Get-Unlike'; Why = 'on purpose'; Expected = '*names Get-Unlike, which it no longer shares code with. Remove it' }
            @{ Case = 'names no function'; Id = 'none'; Other = ''; Why = 'on purpose'; Expected = '*names no function*' }
        ) {
            $check = & $audit "similarStale$Id" @{
                'source/private/Get-One.ps1'    = & $copy 'Get-One' -Suppress (& $suppress $Other $Why)
                'source/private/Get-Two.ps1'    = & $copy 'Get-Two'
                'source/private/Get-Unlike.ps1' = "function Get-Unlike {
    param()
$((1..12 | ForEach-Object { "    Get-Process -Id $_ | Stop-Process -WhatIf; [Math]::Max($_, 2) + 4" }) -join "
")
}"
            }
            $check.Status | Should -Be 'Hints'
            #The pair itself is still listed, as nothing justifies it
            $check.Findings.Count | Should -Be 2
            $check.Findings[1].Name | Should -Be 'Get-One'
            $check.Findings[1].Path | Should -Be 'source/private/Get-One.ps1:3'
            $check.Findings[1].Reason | Should -BeLike $Expected
        }
        It 'Should list what the branch changed first, and say so' {
            $longer = { param([string]$Name) "function $Name {
    param()
$((1..12 | ForEach-Object { "    Get-Process -Id $_ | Stop-Process -WhatIf; [Math]::Max($_, 2) + 4" }) -join "
")
}" }
            $root = & $newProject 'similarBranch' @{
                'source/private/Get-One.ps1'   = & $copy 'Get-One'
                'source/private/Get-LongA.ps1' = & $longer 'Get-LongA'
                'source/private/Get-LongB.ps1' = & $longer 'Get-LongB'
            }
            try{
                $git = { git -C $root -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false @args 2>&1 | Out-Null }
                & $git init --initial-branch=main
                & $git add .
                & $git commit -m 'feat: start'
                & $git switch -c feat/two
                Set-Content -LiteralPath (Join-Path $root 'source/private/Get-Two.ps1') -Value (& $copy 'Get-Two')
                $check = & $checkOf (& $scriptPath -ProjectPath $root -Check Similar) 'Similar'
                $check.Findings.Count | Should -Be 2
                $check.Findings[0].Name | Should -BeLike '*Get-Two*'
                $check.Findings[0].Reason | Should -BeLike 'Changed on this branch. *'
                $check.Findings[1].Reason | Should -Not -BeLike 'Changed on this branch*'
            }finally{
                Remove-Item -LiteralPath (Join-Path $root '.git') -Recurse -Force
            }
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
        $result.Checks.Name | Should -Be @('LeftOut', 'Untested', 'Uncalled', 'Undefined', 'Clash', 'TestSize', 'Similar')
        $result.Checks.Status | Should -Be (@('Clean') * 7)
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
        $result.Checks.Status | Should -Be (@('Clean') * 7)
    }
}
