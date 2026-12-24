[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }

    #Load This File
    $functionName = 'New-MFReleaseIdentity'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $scriptPath = Join-Path $projectRoot "source/resource/scripts/signing/$functionName.ps1"
    $parameterOf = { param($Command) (Get-Command $Command).Parameters.Values.Where({ $_.Name -notin [Management.Automation.Cmdlet]::CommonParameters + 'WhatIf','Confirm' }) }

    #A stand-in for the script, which has tests of its own in tests/, that gives back what it was asked
    $mockPsScriptRoot = Join-Path $TestDrive 'mf'
    $standIn = Join-Path $mockPsScriptRoot "resource/scripts/signing/$functionName.ps1"
    $null = New-Item -ItemType Directory -Path (Split-Path $standIn -Parent) -Force
    Set-Content -LiteralPath $standIn -Value '$asked = @{}; for($i = 0; $i -lt $args.Count; $i += 2){ $asked["$($args[$i])".Trim("-", ":")] = $args[$i + 1] }; $asked'
    $hash = 'ab' * 32
    $splat = @{ Path = 'out/release.json'; ModuleName = 'My'; Version = '1.2.0'; Commit = 'ab' * 20; PackageName = 'My.1.2.0.nupkg'; PackageSHA256 = $hash; Psd1SHA256 = $hash; Psm1SHA256 = $hash; Repository = 'https://github.com/owner/My'; RunId = '42'; RunAttempt = '1' }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'New-MFReleaseIdentity' {
    It 'Should take the same parameters as the script it runs, so the two never drift apart' {
        $describe = { param($Command) foreach($parameter in & $parameterOf $Command){ foreach($set in $parameter.ParameterSets.Keys | Sort-Object){ "$($parameter.Name) $($parameter.ParameterType) $set $($parameter.ParameterSets[$set].IsMandatory) $($parameter.Attributes.Where({ $_ -is [ValidatePattern] }).RegexPattern)" } } }
        & $describe $functionName | Should -Be @(& $describe $scriptPath)
    }

    It 'Should run ModuleForge''s own copy of the script with what it was given' {
        $asked = & $functionName @splat -Confirm:$false
        $asked.Keys | Sort-Object | Should -Be @($splat.Keys | Sort-Object)
        $asked.Path | Should -Be $splat.Path
    }

    It 'Should run nothing with -WhatIf' {
        & $functionName @splat -WhatIf | Should -BeNullOrEmpty
    }
}
