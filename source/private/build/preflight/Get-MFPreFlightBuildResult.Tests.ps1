[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightBuildResult'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $newResult = { param($Step, $Status, $Summary, $Detail, $Suggestion) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail; Suggestion = $Suggestion } }
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The command it calls, which the tests mock
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name 'Invoke-MFChildPowerShell.ps1'
    $dependencies.ForEach{ . $_ }
    $newContext = { @{ Root = 'C:\project'; ConfigFile = 'moduleForgeConfig.xml'; WorkFolder = 'C:\work'; ModuleForgeImport = 'ModuleForge'; OnOutput = {}; NewResult = $newResult; Built = $null; Quote = { param([string]$Text) "'$Text'" } } }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}
Describe 'Get-MFPreFlightBuildResult' {
    It 'Should build in the run''s own folder, and keep the version for the build test' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Version = '0.0.0-zprev003' } }
        $context = & $newContext
        $result = Get-MFPreFlightBuildResult -Context $context
        $result.Status | Should -Be 'Passed'
        $context.Built | Should -Be '0.0.0-zprev003'
        Should -Invoke Invoke-MFChildPowerShell -Times 1 -Exactly -ParameterFilter { $Script.Contains("-OutputFolder '$(Join-Path 'C:\work' 'build')'") }
    }

    It 'Should skip a project with nothing to build yet, and fail on any other error' {
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'Nothing to build yet, as there are no files' } }
        (Get-MFPreFlightBuildResult -Context (& $newContext)).Status | Should -Be 'Skipped'
        Mock Invoke-MFChildPowerShell { [PSCustomObject]@{ Error = 'The build is missing functions' } }
        $context = & $newContext
        (Get-MFPreFlightBuildResult -Context $context).Status | Should -Be 'Failed'
        $context.Built | Should -BeNullOrEmpty
    }
}
