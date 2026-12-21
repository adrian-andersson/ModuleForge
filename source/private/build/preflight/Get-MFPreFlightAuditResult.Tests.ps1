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
    )
    $dependencies.ForEach{ . $_ }

    $withScript = Join-Path $TestDrive 'withScript'
    $null = New-Item -ItemType Directory -Path (Join-Path $withScript 'scripts') -Force
    Set-Content -LiteralPath (Join-Path $withScript 'scripts/Invoke-MFModuleAudit.ps1') -Value '#a stand-in'
    $newContext = {
        param($Root = $withScript)
        @{
            Root = $Root; OnOutput = {}
            Quote = { param([string]$Text) "'$($Text -replace "'", "''")'" }
            NewResult = { param($Step, $Status, $Summary, $Detail) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail } }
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
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Checks = @((& $check 'LeftOut' 1), (& $check 'Untested' 2), (& $check 'Uncalled' 1), (& $check 'Undefined' 3)) } }
        $result = Get-MFPreFlightAuditResult -Context (& $newContext)
        $result.Status | Should -Be 'Findings'
        $result.Summary | Should -Be '1 file the build leaves out, 2 files with no test, 1 private function nothing calls, 3 commands called that nothing provides'
    }

    It 'Should pass, saying so, when every check is clean' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Checks = @((& $check 'LeftOut' 0), (& $check 'Untested' 0)) } }
        $result = Get-MFPreFlightAuditResult -Context (& $newContext)
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -BeLike 'Nothing left out of the build, every file has a test*'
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

    It 'Should fail when the run itself fails' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'crashed' } }
        (Get-MFPreFlightAuditResult -Context (& $newContext)).Status | Should -Be 'Failed'
    }
}
