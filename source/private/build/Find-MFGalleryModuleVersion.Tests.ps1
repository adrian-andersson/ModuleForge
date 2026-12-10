[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }

    #Load This File
    $functionName = 'Find-MFGalleryModuleVersion'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #The real Start-ThreadJob, by its module, so a mock can start a job that stands in for the gallery lookup
    $threadJobModule = (Get-Command -Name Start-ThreadJob).Module.Name
    $realStartThreadJob = Get-Command -Name "$threadJobModule\Start-ThreadJob"
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Find-MFGalleryModuleVersion' {
    It 'Should return what the lookup found' {
        Mock Start-ThreadJob { & $realStartThreadJob -ScriptBlock { [PSCustomObject]@{ Stable = [semver]'1.4.1'; Latest = [semver]'1.5.0-prev017' } } }
        $result = Find-MFGalleryModuleVersion -Name ModuleForge
        "$($result.Stable)" | Should -Be '1.4.1'
        "$($result.Latest)" | Should -Be '1.5.0-prev017'
    }

    It 'Should give up after -TimeoutSeconds, saying the gallery did not answer' {
        Mock Start-ThreadJob { & $realStartThreadJob -ScriptBlock { Start-Sleep -Seconds 30 } }
        $timer = [Diagnostics.Stopwatch]::StartNew()
        { Find-MFGalleryModuleVersion -Name ModuleForge -TimeoutSeconds 1 } | Should -Throw '*didn''t answer within 1 seconds*'
        $timer.Elapsed.TotalSeconds | Should -BeLessThan 10
    }

    It 'Should say why, when the lookup fails' {
        Mock Start-ThreadJob { & $realStartThreadJob -ScriptBlock { throw 'No such host is known' } }
        { Find-MFGalleryModuleVersion -Name ModuleForge } | Should -Throw '*Couldn''t ask the PowerShell Gallery: No such host is known*'
    }

    It 'Should say so when the gallery has no such module' {
        Mock Start-ThreadJob { & $realStartThreadJob -ScriptBlock { $null } }
        { Find-MFGalleryModuleVersion -Name NotAModule } | Should -Throw '*has no NotAModule*'
    }

    It 'Should say so when PSResourceGet is not installed' {
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'Find-PSResource' }
        { Find-MFGalleryModuleVersion -Name ModuleForge } | Should -Throw '*PSResourceGet is not installed*'
    }
}
