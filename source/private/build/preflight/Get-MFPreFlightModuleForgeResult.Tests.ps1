[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFPreFlightModuleForgeResult'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls, which the tests mock
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFDependencyPinStatus.ps1'
        'Find-MFGalleryModuleVersion.ps1'
        'Get-MFGalleryVersionStatus.ps1'
    )
    $dependencies.ForEach{ . $_ }
    $newContext = {
        param($Version)
        @{
            Root = $TestDrive; ModuleForgeVersion = $Version
            NewResult = { param($Step, $Status, $Summary, $Detail, $Suggestion) [PSCustomObject]@{ Step = $Step; Status = $Status; Summary = $Summary; Detail = $Detail; Suggestion = $Suggestion } }
        }
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFPreFlightModuleForgeResult' {
    It 'Should skip when not run from the module, as the version is unknown' {
        $result = Get-MFPreFlightModuleForgeResult -Context (& $newContext $null)
        $result.Status | Should -Be 'Skipped'
        $result.Summary | Should -Be 'Not run from the ModuleForge module, so its version is unknown'
    }

    It 'Should give the pin and gallery summaries together, warning when either warns' {
        Mock Get-MFDependencyPinStatus { [PSCustomObject]@{ Status = 'Passed'; Summary = 'CI builds with this one' } }
        Mock Find-MFGalleryModuleVersion { [PSCustomObject]@{ Stable = '1.5.2'; Latest = '1.6.0-prev014' } }
        Mock Get-MFGalleryVersionStatus { [PSCustomObject]@{ Status = 'Warning'; Summary = 'A newer one is out' } }
        $result = Get-MFPreFlightModuleForgeResult -Context (& $newContext '1.6.0-prev013')
        $result.Status | Should -Be 'Warning'
        $result.Summary | Should -Be 'CI builds with this one. A newer one is out'
    }

    It 'Should note, not fail, when PSGallery cannot be reached' {
        Mock Get-MFDependencyPinStatus { [PSCustomObject]@{ Status = 'Passed'; Summary = 'CI builds with this one' } }
        Mock Find-MFGalleryModuleVersion { throw 'offline' }
        $result = Get-MFPreFlightModuleForgeResult -Context (& $newContext '1.6.0')
        $result.Status | Should -Be 'Passed'
        $result.Summary | Should -Be 'CI builds with this one. PSGallery not checked: offline'
    }

    It 'Should read the pin from BuildDependencies.psd1' {
        Set-Content -LiteralPath (Join-Path $TestDrive 'BuildDependencies.psd1') -Value "@{ ModuleForge = @{ version = '[1.5.2, 2.0.0)' } }"
        Mock Get-MFDependencyPinStatus { [PSCustomObject]@{ Status = 'Passed'; Summary = "Pin $($Pin.version)" } }
        Mock Find-MFGalleryModuleVersion { throw 'offline' }
        (Get-MFPreFlightModuleForgeResult -Context (& $newContext '1.6.0')).Summary | Should -BeLike 'Pin `[1.5.2, 2.0.0)*'
    }
}
