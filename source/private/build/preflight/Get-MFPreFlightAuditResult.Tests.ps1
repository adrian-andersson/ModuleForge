[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightAuditResult'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls, which the tests mock
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Invoke-MFChildPowerShell.ps1'
        'Save-MFPreFlightDetail.ps1'
    )
    $dependencies.ForEach{ . $_ }
    Mock Save-MFPreFlightDetail { if($Finding){ 'C:/temp/ModuleForge/preflight/MyModule-1a2b3c4d/Audit.json' } }

    $withScript = Join-Path $TestDrive 'withScript'
    $null = New-Item -ItemType Directory -Path (Join-Path $withScript 'scripts') -Force
    Set-Content -LiteralPath (Join-Path $withScript 'scripts/Invoke-MFModuleAudit.ps1') -Value '#a stand-in'
    $newContext = {
        param($Root = $withScript)
        @{
            Root = $Root; OnOutput = {}
            Quote = { param([string]$Text) "'$($Text -replace "'", "''")'" }
            NewResult = { param($Step, $Status, $Summary, $Detail, $Suggestion) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail; Suggestion = $Suggestion } }
        }
    }
    $check = { param($Name, $Findings) [PSCustomObject]@{ Name = $Name; Status = $(if($Findings){ 'Findings' }else{ 'Clean' }); Findings = $Findings; Where = @() } }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFPreFlightAuditResult' {
    It 'Should skip when the project has no scripts/Invoke-MFModuleAudit.ps1' {
        (Get-MFPreFlightAuditResult -Context (& $newContext $TestDrive)).Summary | Should -Be 'scripts/Invoke-MFModuleAudit.ps1 is missing. Update-MFProjectTemplate adds it'
    }

    It 'Should count what each check found, in words' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Checks = @((& $check 'LeftOut' 1), (& $check 'Untested' 2), (& $check 'Uncalled' 1), (& $check 'Undefined' 3), (& $check 'Clash' 2)) } }
        $result = Get-MFPreFlightAuditResult -Context (& $newContext)
        $result.Status | Should -Be 'Findings'
        $result.Summary | Should -Be '1 file the build leaves out, 2 files with no test, 1 private function nothing calls, 3 commands called that nothing provides, 2 names that clash'
    }

    It 'Should pass, saying so, when every check is clean' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Checks = @((& $check 'LeftOut' 0), (& $check 'Untested' 0)) } }
        $result = Get-MFPreFlightAuditResult -Context (& $newContext)
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -BeLike 'Nothing left out of the build, every file has a test*, and every command called is provided'
    }

    It 'Should only say no names clash when the project''s script checked, and count what replaces PowerShell''s own on purpose' {
        $clash = [PSCustomObject]@{ Name = 'Clash'; Status = 'Clean'; Findings = 0; Justified = @('source/a.ps1: on purpose') }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Checks = @((& $check 'LeftOut' 0), $clash) } }
        $result = Get-MFPreFlightAuditResult -Context (& $newContext)
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -BeLike '*, and no names clash. 1 function replaces one of PowerShell''s commands on purpose'
    }

    It 'Should add long tests to the summary as a hint, without changing the status' {
        $hint = [PSCustomObject]@{ Name = 'TestSize'; Status = 'Hints'; Findings = 2; Where = @() }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Checks = @((& $check 'LeftOut' 0), $hint) } }
        $result = Get-MFPreFlightAuditResult -Context (& $newContext)
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -BeLike 'Nothing left out of the build*. A hint: 2 tests are at least 5 times as long as the code tested'
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Checks = @((& $check 'Untested' 1), $hint) } }
        $result = Get-MFPreFlightAuditResult -Context (& $newContext)
        $result.Status | Should -Be 'Findings'
        $result.Summary | Should -Be '1 file with no test. A hint: 2 tests are at least 5 times as long as the code tested'
    }

    It 'Should add repeated code to the hints, with what to do about it, and mark what the code justifies' {
        $similar = [PSCustomObject]@{ Name = 'Similar'; Status = 'Hints'; Findings = 1; Note = 'Move it into a private function'; Justified = @('source/a.ps1:4: Get-A is like Get-B: on purpose'); All = @([PSCustomObject]@{ Path = 'source/c.ps1:9'; Name = 'Get-C, Get-D'; Reason = 'The same code' }) }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Checks = @((& $check 'LeftOut' 0), [PSCustomObject]@{ Name = 'TestSize'; Status = 'Hints'; Findings = 1 }, $similar) } }
        $result = Get-MFPreFlightAuditResult -Context (& $newContext)
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -BeLike '*. Hints: 1 test is at least 5 times as long as the code tested, 1 place where functions repeat the same code. 1 repeat is justified in the code'
        $detail = $result.Detail.Where({ $_.Name -eq 'Similar' })[0]
        $detail.Where | Should -Be 'source/c.ps1:9: The same code'
        $detail.Note | Should -Be 'Move it into a private function'
        $detail.Justified | Should -Be 'source/a.ps1:4: Get-A is like Get-B: on purpose'
        $result.Detail.Where({ $_.Name -eq 'LeftOut' })[0].PSObject.Properties.Name | Should -Not -Contain 'Justified'
    }

    It 'Should list each check''s first 20 findings, and save every finding to the file it names when there are more' {
        $untested = [PSCustomObject]@{ Name = 'Untested'; Status = 'Findings'; Findings = 22; All = @(1..22 | ForEach-Object { [PSCustomObject]@{ Path = "source/f$_.ps1"; Name = "Get-F$_"; Reason = 'No test' } }) }
        $uncalled = [PSCustomObject]@{ Name = 'Uncalled'; Status = 'Findings'; Findings = 1; All = @([PSCustomObject]@{ Path = 'source/private/Get-U.ps1'; Name = 'Get-U'; Reason = 'Nothing in the module calls it' }) }
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Checks = @($untested, $uncalled) } }
        $result = Get-MFPreFlightAuditResult -Context ((& $newContext) + @{ ProjectRoot = 'C:/Projects/MyModule' })
        $where = $result.Detail.Where({ $_.Name -eq 'Untested' })[0].Where
        $where.Count | Should -Be 21
        $where[0] | Should -Be 'source/f1.ps1: No test'
        $where[20] | Should -Be 'and 2 more, with every finding in C:/temp/ModuleForge/preflight/MyModule-1a2b3c4d/Audit.json'
        $result.Detail.Where({ $_.Name -eq 'Uncalled' })[0].Where | Should -Be 'source/private/Get-U.ps1: Nothing in the module calls it'
        $result.Detail[0].PSObject.Properties.Name | Should -Not -Contain 'All'
        Should -Invoke Save-MFPreFlightDetail -Times 1 -Exactly -ParameterFilter { $ProjectRoot -eq 'C:/Projects/MyModule' -and @($Finding).Count -eq 23 -and $Finding[22].Check -eq 'Uncalled' }
    }

    It 'Should save nothing when every finding is listed' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Checks = @((& $check 'Untested' 2)) } }
        $null = Get-MFPreFlightAuditResult -Context (& $newContext)
        Should -Invoke Save-MFPreFlightDetail -Times 1 -Exactly -ParameterFilter { !$Finding -and $Step -eq 'Audit' }
    }

    It 'Should fail when the run itself fails' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'crashed' } }
        (Get-MFPreFlightAuditResult -Context (& $newContext)).Status | Should -Be 'Failed'
    }
}
