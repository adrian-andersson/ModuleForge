# NOTE: This lives in the dedicated /tests folder as what it checks is the Azure DevOps pipeline templates
# (source/resource), which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $pipelines = @(Get-ChildItem -Path (Join-Path $projectRoot 'source/resource/azureDevOps/pipelines') -File | ForEach-Object { @{ Name = $_.Name; Path = $_.FullName } })
}

BeforeAll{
    $getPipelineScript = Join-Path -Path $PSScriptRoot -ChildPath 'fixtures/Get-PipelineScript.ps1'
    #Azure DevOps puts both into a script's text before it runs, so a value with a quote in it becomes code:
    #a template expression, such as a parameter, and a macro, such as a predefined or a pipeline variable
    $writtenIn = '\$\{\{[^}]*\}\}|\$\([A-Za-z_][A-Za-z0-9_.]*\)'
    function Get-WrittenIn
    {
        param([string]$Path)
        foreach($script in & $getPipelineScript -Path $Path)
        {
            foreach($match in [regex]::Matches($script.Text, $writtenIn)){ "line $($script.Line): $($match.Value)" }
        }
    }
}

Describe 'Azure DevOps <Name>' -ForEach $pipelines {
    It 'has scripts to check, unless it only includes other files' {
        if((Get-Content -LiteralPath $Path -Raw) -notmatch '(?m)^\s*steps:'){ (Get-Content -LiteralPath $Path -Raw) | Should -Match '(?m)^\s*- template: '; return }
        @(& $getPipelineScript -Path $Path).Count | Should -BeGreaterThan 0
    }

    It 'passes parameters and variables to its scripts through env:, never written into them' {
        @(Get-WrittenIn -Path $Path) | Should -BeNullOrEmpty
    }
}

Describe 'The check' {
    It 'finds a parameter, a predefined variable and a pipeline variable written into a script, and nothing passed through env:' {
        $pipeline = Join-Path -Path $TestDrive -ChildPath 'pipeline.yml'
        @(
            'steps:'
            '- pwsh: |'
            '    $feedName = ''${{ parameters.feed_name }}'''
            '    $project = "$(System.TeamProject)"'
            '    $version = ''$(next_version)'''
            '    $fine = $env:FEED_NAME'
            '    $alsoFine = "$($env:FEED_NAME) $(git rev-parse HEAD)"'
            '  env:'
            '    FEED_NAME: ${{ parameters.feed_name }}'
            '- script: echo ${{ parameters.other }}'
            '- task: PowerShell@2'
            '  inputs:'
            '    targetType: inline'
            '    script: |'
            '      Write-Host ''$(Build.SourceBranch)'''
        ) -join "`n" | Set-Content -Path $pipeline
        Get-WrittenIn -Path $pipeline | Should -Be @(
            'line 2: ${{ parameters.feed_name }}'
            'line 2: $(System.TeamProject)'
            'line 2: $(next_version)'
            'line 10: ${{ parameters.other }}'
            'line 14: $(Build.SourceBranch)'
        )
    }
}
