# NOTE: This lives in the dedicated /tests folder as the script under test is a resource template,
# and neither source/resource nor its tests are discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/Get-MFRuleException.ps1'
    . (join-path -path $projectRoot -childPath 'source/private/project/Get-MFCheckSetting.ps1')
    . (join-path -path $projectRoot -childPath 'source/private/project/Read-MFProjectConfig.ps1')

    #A real repository, outside TestDrive, as git makes its object files read-only
    . (join-path -path $projectRoot -childPath 'tests/fixtures/GitRepoFixture.ps1')
    $repos = [Collections.Generic.List[string]]::new()
    #The project's config, as Export-Clixml would write it
    function Get-ConfigText
    {
        PARAM([hashtable]$Config = @{})
        [Management.Automation.PSSerializer]::Serialize(@{ moduleName = 'Exceptions' } + $Config, 2)
    }
    #A project with -Files committed on main, checked out on a branch, so changes are compared with main
    function New-ExceptionRepo
    {
        PARAM([hashtable]$Files = @{}, [hashtable]$Config = @{})
        $start = @{ 'moduleForgeConfig.xml' = Get-ConfigText $Config } + $Files
        $root = New-MFTestGitRepo -History @(@{ Message = 'chore: start'; Files = $start }) -Checkout feature
        $repos.Add($root)
        $root
    }
    function Set-RepoFile
    {
        PARAM([string]$Root, [string]$Path, [string]$Text)
        $full = Join-Path -Path $Root -ChildPath $Path
        $null = New-Item -ItemType Directory -Path (Split-Path -Path $full -Parent) -Force
        [IO.File]::WriteAllText($full, $Text)
    }
    function Get-Exception
    {
        PARAM([string]$Root)
        & $scriptPath -ProjectPath $Root -Base main
    }

    $function = @'
function Get-Thing
{
    [CmdletBinding()]
    PARAM()
    'thing'
}
'@
    $suppressed = @'
function Get-Thing
{
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Writes to the console on purpose')]
    [CmdletBinding()]
    PARAM()
    Write-Host 'thing'
}
'@
    $tests = @'
Describe 'Get-Thing' {
    It 'Gets the thing' {
        Get-Thing | Should -Be 'thing'
    }
}
'@
}

AfterAll{
    foreach($repo in $repos){ Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue }
}

Describe 'Get-MFRuleException.ps1' {

    It 'agrees with Get-MFCheckSetting on the default of every check setting' {
        $tokens = $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$errors)
        $assignment = $ast.Find({ $args[0] -is [Management.Automation.Language.AssignmentStatementAst] -and $args[0].Left.Extent.Text -eq '$checkDefaults' }, $true)
        $defaults = $assignment.Right.Expression.Child.SafeGetValue()
        Set-Content -LiteralPath (Join-Path -Path $TestDrive -ChildPath 'moduleForgeConfig.xml') -Value (Get-ConfigText)
        $expected = Get-MFCheckSetting -ModulePath $TestDrive
        $names = @($expected.PSObject.Properties.Name.Where({ $_ -ne 'Set' }))
        @($defaults.Keys) | Sort-Object | Should -Be ($names | Sort-Object)
        foreach($name in $names){ "$(@($defaults[$name]))" | Should -Be "$(@($expected.$name))" -Because $name }
    }

    It 'reports none, and says so, when the change makes no exceptions' {
        $root = New-ExceptionRepo -Files @{ 'source/functions/Get-Thing.ps1' = $function }
        Set-RepoFile $root 'source/functions/Get-Thing.ps1' ($function -replace "'thing'", "'other'")
        $result = Get-Exception $root
        $result.Exceptions | Should -BeNullOrEmpty
        $result.Report | Should -Match 'None\*\*: no new suppressions, skipped tests or loosened checks since this left `main`'
    }

    It 'throws, naming the base, when it can''t find where the branch left it' {
        $root = New-ExceptionRepo
        { & $scriptPath -ProjectPath $root -Base 'nowhere' } | Should -Throw "*left nowhere*fetch-depth: 0*"
    }

    Context 'Suppressions' {

        It 'lists a new suppression with its rule, function, line and Justification' {
            $root = New-ExceptionRepo -Files @{ 'source/functions/Get-Thing.ps1' = $function }
            Set-RepoFile $root 'source/functions/Get-Thing.ps1' $suppressed
            $exception = @((Get-Exception $root).Exceptions)
            $exception.Count | Should -Be 1
            $exception[0].Kind | Should -Be 'Suppression'
            $exception[0].Path | Should -Be 'source/functions/Get-Thing.ps1'
            $exception[0].Line | Should -Be 3
            $exception[0].Name | Should -Be 'PSAvoidUsingWriteHost in Get-Thing'
            $exception[0].Detail | Should -Be 'Justification: Writes to the console on purpose'
        }

        It 'leaves a suppression alone when only its layout changed' {
            $root = New-ExceptionRepo -Files @{ 'source/functions/Get-Thing.ps1' = $suppressed }
            Set-RepoFile $root 'source/functions/Get-Thing.ps1' ($suppressed.Replace("', '', Justification", "','',Justification").Replace('{', "`n{"))
            (Get-Exception $root).Exceptions | Should -BeNullOrEmpty
        }

        It 'lists a suppression whose Justification changed, with the old and new reasons' {
            $root = New-ExceptionRepo -Files @{ 'source/functions/Get-Thing.ps1' = $suppressed }
            Set-RepoFile $root 'source/functions/Get-Thing.ps1' $suppressed.Replace('Writes to the console on purpose', 'TODO')
            (Get-Exception $root).Exceptions.Detail | Should -Be "Justification changed from 'Writes to the console on purpose' to 'TODO'"
        }

        It 'says so when a new suppression has no Justification, and names the rule ID and the class method' {
            $class = @'
class Thing
{
    [Diagnostics.CodeAnalysis.SuppressMessage('PSAvoidUsingPositionalParameters', 'Join-Path')]
    [string] Where(){ return (Join-Path 'a' 'b') }
}
'@
            $root = New-ExceptionRepo
            Set-RepoFile $root 'source/classes/Thing.ps1' $class
            $exception = (Get-Exception $root).Exceptions
            $exception.Name | Should -Be 'PSAvoidUsingPositionalParameters (Join-Path) in Thing.Where'
            $exception.Detail | Should -Be 'No Justification'
        }

        It 'lists a suppression for the whole file, from a test file too' {
            $root = New-ExceptionRepo
            Set-RepoFile $root 'tests/Thing.Tests.ps1' ("[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='Pester scoping')]`nparam()`n" + $tests)
            (Get-Exception $root).Exceptions.Name | Should -Be 'PSUseDeclaredVarsMoreThanAssignments in the whole file'
        }

        It 'leaves out the suppression New-MFFunction starts every test file with, as each of its templates writes it' {
            $root = New-ExceptionRepo
            foreach($template in 'Function.Tests.ps1.txt', 'Type.Tests.ps1.txt')
            {
                #The template's own first lines, so this fails if the template's wording and the script's ever differ
                $templateText = Get-Content -Raw -LiteralPath (Join-Path $projectRoot "source/resource/newFunction/$template")
                $firstLines = ($templateText -split '\r?\n' | Select-Object -First 2) -join "`n"
                $firstLines | Should -BeLike '*SuppressMessageAttribute(*PSUseDeclaredVarsMoreThanAssignments*'
                Set-RepoFile $root "source/functions/$($template.Replace('.txt', ''))" ($firstLines + "`n" + $tests)
            }
            (Get-Exception $root).Exceptions | Should -BeNullOrEmpty
        }

        It 'still lists that suppression reworded, on a function, or in a file that isn''t a test' {
            $root = New-ExceptionRepo
            $templateLine = "[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]"
            Set-RepoFile $root 'tests/Reworded.Tests.ps1' ($templateLine.Replace('cannot see Pester BeforeAll scoping', 'gets this wrong') + "`nparam()`n" + $tests)
            Set-RepoFile $root 'tests/OnFunction.Tests.ps1' ("function Get-Helper`n{`n    $templateLine`n    param()`n}`n" + $tests)
            Set-RepoFile $root 'source/functions/Get-Other.ps1' ("$templateLine`nparam()`n" + $function)
            $exceptions = @((Get-Exception $root).Exceptions)
            $exceptions | Should -HaveCount 3
            $exceptions.Path | Sort-Object | Should -Be @('source/functions/Get-Other.ps1', 'tests/OnFunction.Tests.ps1', 'tests/Reworded.Tests.ps1')
        }

        It 'counts the work committed on the branch, as CI sees it' {
            $start = @{ 'moduleForgeConfig.xml' = Get-ConfigText; 'source/functions/Get-Thing.ps1' = $function }
            $root = New-MFTestGitRepo -History @(
                @{ Message = 'chore: start'; Files = $start }
                @{ Message = 'feat: write it'; Branch = 'feature'; Files = @{ 'source/functions/Get-Thing.ps1' = $suppressed } }
            )
            $repos.Add($root)
            (Get-Exception $root).Exceptions.Name | Should -Be 'PSAvoidUsingWriteHost in Get-Thing'
        }
    }

    Context 'Skipped tests' {

        It 'lists each new skip with the tests around it, how it skips, and its reason' {
            $skipping = @'
Describe 'Get-Thing' {
    It 'Gets the thing' -Skip {
        Get-Thing | Should -Be 'thing'
    }
    Context 'On Linux' {
        It 'Gets it there' -Skip:$IsLinux {
            Get-Thing | Should -Be 'thing'
        }
    }
    It 'Gets it later' {
        Set-ItResult -Skipped -Because 'waiting on the API'
    }
    It 'Gets it some day' {
        Set-ItResult -Pending
    }
    It 'Still runs' -Skip:$false {
        Get-Thing | Should -Be 'thing'
    }
}
'@
            $root = New-ExceptionRepo -Files @{ 'source/functions/Get-Thing.Tests.ps1' = $tests }
            Set-RepoFile $root 'source/functions/Get-Thing.Tests.ps1' $skipping
            $exceptions = @((Get-Exception $root).Exceptions)
            $exceptions.Kind | Select-Object -Unique | Should -Be 'Skip'
            $exceptions.Name | Should -Be @('Get-Thing > Gets the thing', 'Get-Thing > On Linux > Gets it there', 'Get-Thing > Gets it later', 'Get-Thing > Gets it some day')
            $exceptions.Detail | Should -Be @('It -Skip', '-Skip:$IsLinux, so it''s skipped when that''s true', 'Set-ItResult -Skipped, because ''waiting on the API''', 'Set-ItResult -Pending, with no -Because')
            $exceptions[0].Line | Should -Be 2
        }

        It 'leaves a skip that was already there alone' {
            $skipping = $tests.Replace("It 'Gets the thing'", "It 'Gets the thing' -Skip")
            $root = New-ExceptionRepo -Files @{ 'source/functions/Get-Thing.Tests.ps1' = $skipping }
            Set-RepoFile $root 'source/functions/Get-Thing.Tests.ps1' ($skipping + "`n")
            (Get-Exception $root).Exceptions | Should -BeNullOrEmpty
        }

        It 'counts an uncommitted new test file' {
            $root = New-ExceptionRepo
            Set-RepoFile $root 'source/functions/Get-Thing.Tests.ps1' $tests.Replace("It 'Gets the thing'", "It -Skip 'Gets the thing'")
            (Get-Exception $root).Exceptions.Name | Should -Be 'Get-Thing > Gets the thing'
        }

        It 'lists a test file removed while the file it tested is still there, with how many tests it had' {
            $root = New-ExceptionRepo -Files @{ 'source/functions/Get-Thing.ps1' = $function; 'source/functions/Get-Thing.Tests.ps1' = $tests }
            Remove-Item -LiteralPath (Join-Path -Path $root -ChildPath 'source/functions/Get-Thing.Tests.ps1')
            $exception = (Get-Exception $root).Exceptions
            $exception.Kind | Should -Be 'Skip'
            $exception.Detail | Should -Be 'Removed, with 1 test, while source/functions/Get-Thing.ps1, which it tested, is still there'
        }

        It 'leaves a test file alone when the file it tested went too, or the test moved' {
            $root = New-ExceptionRepo -Files @{ 'source/functions/Get-Thing.ps1' = $function; 'source/functions/Get-Thing.Tests.ps1' = $tests; 'source/functions/Get-Other.ps1' = $function; 'source/functions/Get-Other.Tests.ps1' = $tests }
            Remove-Item -LiteralPath (Join-Path -Path $root -ChildPath 'source/functions/Get-Thing.ps1'), (Join-Path -Path $root -ChildPath 'source/functions/Get-Thing.Tests.ps1')
            Remove-Item -LiteralPath (Join-Path -Path $root -ChildPath 'source/functions/Get-Other.Tests.ps1')
            Set-RepoFile $root 'tests/Get-Other.Tests.ps1' ($tests + "`n# moved`n")
            (Get-Exception $root).Exceptions | Should -BeNullOrEmpty
        }
    }

    Context 'Moved files' {

        BeforeAll{
            $skipping = $tests.Replace("It 'Gets the thing'", "It 'Gets the thing' -Skip")
            #A function and its test moved into a subfolder without git mv, so git sees each as deleted and new, as it
            #does under preflight's -Snapshot
            $newMovedRepo = {
                $root = New-ExceptionRepo -Files @{ 'source/functions/Get-Thing.ps1' = $suppressed; 'source/functions/Get-Thing.Tests.ps1' = $skipping }
                foreach($name in 'Get-Thing.ps1', 'Get-Thing.Tests.ps1')
                {
                    $null = New-Item -ItemType Directory -Path (Join-Path -Path $root -ChildPath 'source/functions/things') -Force
                    Move-Item -LiteralPath (Join-Path -Path $root -ChildPath "source/functions/$name") -Destination (Join-Path -Path $root -ChildPath "source/functions/things/$name")
                }
                $root
            }
        }

        It 'leaves a suppression and a skip alone when their file moved, and git sees it as deleted and new' {
            $root = & $newMovedRepo
            (Get-Exception $root).Exceptions | Should -BeNullOrEmpty
        }

        It 'still lists a new suppression, a new skip, and a changed Justification in a moved file' {
            $root = & $newMovedRepo
            $moved = $suppressed.Replace('Writes to the console on purpose', 'TODO').Replace('[CmdletBinding()]', "[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Shared')]`n    [CmdletBinding()]")
            Set-RepoFile $root 'source/functions/things/Get-Thing.ps1' $moved
            Set-RepoFile $root 'source/functions/things/Get-Thing.Tests.ps1' ($skipping + "`nDescribe 'More' { It 'Later' -Skip { 1 } }`n")
            $exceptions = @((Get-Exception $root).Exceptions)
            $exceptions.Name | Sort-Object | Should -Be @('More > Later', 'PSAvoidGlobalVars in Get-Thing', 'PSAvoidUsingWriteHost in Get-Thing')
            $exceptions.Where({ $_.Name -eq 'PSAvoidUsingWriteHost in Get-Thing' }).Detail | Should -Be 'Justification: TODO'
        }
    }

    Context 'Settings' {

        It 'lists a coverage target lowered, a must-pass setting turned off, a rule set dropped and a runner dropped' {
            $root = New-ExceptionRepo -Config @{ coverageTarget = 85; lintMustPass = $true; projectRulesMustPass = @('SecretsScan', 'Pitfalls'); pesterAdditionalRunners = @('Windows') }
            Set-RepoFile $root 'moduleForgeConfig.xml' (Get-ConfigText @{ coverageTarget = 70; lintMustPass = $false; projectRulesMustPass = @('Pitfalls') })
            $exceptions = @((Get-Exception $root).Exceptions)
            $exceptions.Kind | Select-Object -Unique | Should -Be 'Setting'
            $exceptions.Name | Should -Be @('coverageTarget', 'lintMustPass', 'projectRulesMustPass', 'pesterAdditionalRunners')
            $exceptions.Detail | Should -Be @('Lowered from 85% to 70%', 'Turned off, so the check no longer fails for it', 'No longer names SecretsScan, so their findings no longer fail the check', 'No longer runs the tests on Windows')
        }

        It 'reads a setting the config hasn''t got as its default, and leaves a check tightened alone' {
            $root = New-ExceptionRepo
            Set-RepoFile $root 'moduleForgeConfig.xml' (Get-ConfigText @{ coverageTarget = 90; pesterCoverageTestsMustPass = $false })
            (Get-Exception $root).Exceptions.Name | Should -Be 'pesterCoverageTestsMustPass'
        }
    }

    Context 'Where feed tokens are sent' {
        BeforeAll{
            function Get-FeedText
            {
                PARAM([string]$Uri = 'https://a.example.org/index.json', [string]$Token = "; Token = 'MF_FEED_TOKEN_1'", [int]$Priority = 30)
                "@{ Feeds = @( @{ Name = 'Team'; Uri = '$Uri'; Priority = $Priority$Token } ) }"
            }
        }

        It 'lists a feed newly given a token, in a new file or one already there' {
            $root = New-ExceptionRepo
            Set-RepoFile $root 'BuildRepositories.psd1' (Get-FeedText)
            $result = Get-Exception $root
            $result.Exceptions.Kind | Should -Be 'Feed'
            $result.Exceptions.Name | Should -Be 'Team'
            $result.Exceptions.Detail | Should -Be 'Sends MF_FEED_TOKEN_1 to https://a.example.org/index.json'
            $result.Report | Should -Match '1 feed given a token or a new address'
            $result.Report | Should -Match '#### Where feed tokens are sent'

            $root = New-ExceptionRepo -Files @{ 'BuildRepositories.psd1' = Get-FeedText -Token '' }
            Set-RepoFile $root 'BuildRepositories.psd1' (Get-FeedText)
            (Get-Exception $root).Exceptions.Detail | Should -Be 'Sends MF_FEED_TOKEN_1 to https://a.example.org/index.json'
        }

        It 'lists a feed whose address changed, with the old one, as the same token goes somewhere else' {
            $root = New-ExceptionRepo -Files @{ 'BuildRepositories.psd1' = Get-FeedText }
            Set-RepoFile $root 'BuildRepositories.psd1' (Get-FeedText -Uri 'https://elsewhere.example.org/index.json')
            (Get-Exception $root).Exceptions.Detail | Should -Be 'Sends MF_FEED_TOKEN_1 to https://elsewhere.example.org/index.json, where it was sent to https://a.example.org/index.json'
        }

        It 'leaves alone a change that sends no token anywhere new, and a feed with no token' {
            $root = New-ExceptionRepo -Files @{ 'BuildRepositories.psd1' = Get-FeedText }
            Set-RepoFile $root 'BuildRepositories.psd1' (Get-FeedText -Priority 10)
            (Get-Exception $root).Exceptions | Should -BeNullOrEmpty
            Set-RepoFile $root 'BuildRepositories.psd1' (Get-FeedText -Token '' -Uri 'https://open.example.org/index.json')
            (Get-Exception $root).Exceptions | Should -BeNullOrEmpty
        }

        It 'never repeats a Token that isn''t one of the five names, as it may be the token itself' {
            $pasted = 'not' + '-a-real-' + 'token'
            $root = New-ExceptionRepo
            Set-RepoFile $root 'BuildRepositories.psd1' (Get-FeedText -Token "; Token = '$pasted'")
            $result = Get-Exception $root
            $result.Exceptions.Detail | Should -BeLike 'Sends a token that isn''t one of the five names to *'
            $result.Report.Contains($pasted) | Should -BeFalse
        }

        It 'reads the file as data, so a file that isn''t plain data runs nothing and lists nothing' {
            $root = New-ExceptionRepo
            Set-RepoFile $root 'BuildRepositories.psd1' "@{ Feeds = @( @{ Name = (New-Item ran.txt); Token = 'MF_FEED_TOKEN_1' } ) }"
            (Get-Exception $root).Exceptions | Should -BeNullOrEmpty
            Join-Path $root 'ran.txt' | Should -Not -Exist
        }
    }

    Context 'Rule sets and lint' {

        It 'lists a rule set removed and one changed, and leaves one added alone' {
            $root = New-ExceptionRepo -Files @{
                'PSScriptAnalyzer/clm.psd1' = "@{ IncludeRules = @('PSUseConstrainedLanguageMode') }"
                'PSScriptAnalyzer/rules/Pitfalls/Pitfalls.psm1' = '# rules'
                'PSScriptAnalyzer/testRules/PesterIntegrity/PesterIntegrity.psm1' = '# rules'
            }
            Remove-Item -LiteralPath (Join-Path -Path $root -ChildPath 'PSScriptAnalyzer/clm.psd1')
            Remove-Item -LiteralPath (Join-Path -Path $root -ChildPath 'PSScriptAnalyzer/testRules/PesterIntegrity') -Recurse
            Set-RepoFile $root 'PSScriptAnalyzer/rules/Pitfalls/Pitfalls.psm1' '# rules, changed'
            Set-RepoFile $root 'PSScriptAnalyzer/rules/Modernize/Modernize.psm1' '# rules'
            $exceptions = @((Get-Exception $root).Exceptions | Sort-Object Name)
            $exceptions.Name | Should -Be @('clm', 'PesterIntegrity (test rules)', 'Pitfalls')
            $exceptions.Detail | Should -Be @('Removed, so its findings are no longer reported', 'Removed, so its findings are no longer reported', 'Changed, which can change what it finds')
        }

        It 'lists a lint rule newly excluded and a severity no longer checked, ignoring words in comments' {
            $lint = @'
        run: |
            $severity = @('Error','Warning','Information')
            $excludeRules = @(
                'PSAvoidTrailingWhitespace' #Noisy rule. Not 'PSAvoidUsingWriteHost' (yet)
            )
'@
            $root = New-ExceptionRepo -Files @{ '.github/workflows/scriptAnalyzerLintReport.yml' = $lint }
            Set-RepoFile $root '.github/workflows/scriptAnalyzerLintReport.yml' $lint.Replace("'Warning','Information'", "'Warning'").Replace("            )", "                'PSUseSingularNouns'`n            )")
            $exceptions = @((Get-Exception $root).Exceptions)
            #The workflow is one of ModuleForge's, so its edit is listed too
            $exceptions.Kind | Should -Be @('Lint', 'Lint', 'Template')
            $exceptions.Where({ $_.Kind -eq 'Lint' }).Name | Should -Be @('PSUseSingularNouns', 'Information')
        }
    }

    Context 'ModuleForge''s workflows and scripts' {

        It 'knows every workflow and script ModuleForge gives a project, and no other' {
            foreach($name in 'ConvertTo-MFTemplateProjectPath.ps1', 'Get-MFTemplateCatalog.ps1'){ . (Join-Path $projectRoot "source/private/templates/$name") }
            $expected = @(Get-MFTemplateCatalog -ResourceFolder (Join-Path $projectRoot 'source/resource')).Where({ $_.Kind -in 'Workflow', 'Script' })
            $ast = [Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$null)
            foreach($list in @{ Variable = '$workflowNames'; Kind = 'Workflow' }, @{ Variable = '$scriptNames'; Kind = 'Script' })
            {
                $assignment = $ast.Find({ $args[0] -is [Management.Automation.Language.AssignmentStatementAst] -and $args[0].Left.Extent.Text -eq $list.Variable }, $true)
                $names = & ([scriptblock]::Create($assignment.Right.Extent.Text))
                $wanted = @($expected.Where({ $_.Kind -eq $list.Kind }) | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_.ProjectPath).ToLowerInvariant() } | Sort-Object -Unique)
                @($names | ForEach-Object { $_.ToLowerInvariant() } | Sort-Object) | Should -Be $wanted -Because "$($list.Variable) should match the templates"
            }
        }

        It 'lists one changed, with its lines, and one removed, but not the project''s own or one added' {
            $root = New-ExceptionRepo -Files @{
                '.github/workflows/pesterTest.yml' = "one`ntwo`nthree`n"; '.azuredevops/pipelines/buildAndRelease.yml' = "one`n"; '.github/workflows/mine.yml' = "one`n"
                'scripts/Invoke-MFPester.ps1' = "'one'`n"; 'scripts/Update-Mine.ps1' = "'one'`n"
            }
            Set-RepoFile $root '.github/workflows/pesterTest.yml' "one`ntwo changed`nthree`nfour`n"
            Set-RepoFile $root '.github/workflows/mine.yml' "two`n"
            Set-RepoFile $root '.github/workflows/projectRules.yml' "new`n"
            Set-RepoFile $root 'scripts/Update-Mine.ps1' "'two'`n"
            Remove-Item -LiteralPath (Join-Path $root 'scripts/Invoke-MFPester.ps1')
            Set-RepoFile $root '.azuredevops/pipelines/buildAndRelease.yml' "one`ntwo`n"
            $found = @((Get-Exception $root).Exceptions)
            $found.Kind | Select-Object -Unique | Should -Be 'Template'
            @($found | ForEach-Object { "$($_.Path): $($_.Detail)" } | Sort-Object) | Should -Be @(
                '.azuredevops/pipelines/buildAndRelease.yml: Changed, 1 line added and 0 removed'
                '.github/workflows/pesterTest.yml: Changed, 2 lines added and 1 removed'
                'scripts/Invoke-MFPester.ps1: Removed'
            )
            (Get-Exception $root).Report | Should -Match '3 ModuleForge workflows or scripts changed(?s:.)*#### ModuleForge''s workflows and scripts\n\nExpected when `Update-MFProjectTemplate` updated them'
        }

        It 'leaves alone a script that moved, as an update moves them into subfolders' {
            $root = New-ExceptionRepo -Files @{ 'scripts/Get-MFCommitSummary.ps1' = "'one'`n'two'`n" }
            Remove-Item -LiteralPath (Join-Path $root 'scripts/Get-MFCommitSummary.ps1')
            Set-RepoFile $root 'scripts/pull-request/Get-MFCommitSummary.ps1' "'one'`n'two'`n"
            (Get-Exception $root).Exceptions | Should -BeNullOrEmpty
        }
    }

    Context 'The report' {

        It 'groups the exceptions into tables, and keeps text from the change from breaking them or mentioning anyone' {
            $root = New-ExceptionRepo -Files @{ 'source/functions/Get-Thing.ps1' = $function; 'source/functions/Get-Thing.Tests.ps1' = $tests }
            Set-RepoFile $root 'source/functions/Get-Thing.ps1' $suppressed.Replace('Writes to the console on purpose', 'Asked by @someone | <b>bold</b>')
            Set-RepoFile $root 'source/functions/Get-Thing.Tests.ps1' $tests.Replace("It 'Gets the thing'", "It 'Gets the thing' -Skip")
            $report = (Get-Exception $root).Report
            $report | Should -Match '1 suppression, 1 skipped test\*\* since this left `main`'
            $report | Should -Match '#### Suppressions'
            $report | Should -Match '#### Skipped tests'
            $report | Should -Not -Match '#### Checks loosened'
            $report.Contains("@$([char]0x200B)someone \| &lt;b&gt;bold&lt;/b&gt;") | Should -BeTrue
        }
    }
}
