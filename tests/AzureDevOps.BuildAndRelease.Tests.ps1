# NOTE: This lives in the dedicated /tests folder as what it checks is the Azure DevOps Build and Release template
# (source/resource), which is not discovered alongside functions. The steps are read out of the pipeline, so these
# tests check exactly what ships. BuildAndRelease.Jobs.Tests.ps1 does the same for GitHub.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $text = (Get-Content -Path (Join-Path $projectRoot 'source/resource/azureDevOps/pipelines/buildAndRelease.yml') -Raw) -replace '\r\n', "`n"
    $jobsText = $text.Substring($text.IndexOf("`njobs:`n"))

    #Where a step starts, by its display name, and its script, from the pwsh: | above that name
    $stepAt = {
        param([string]$DisplayName)
        $index = $jobsText.IndexOf("displayName: '$DisplayName'")
        if($index -lt 0){ throw "No step named $DisplayName" }
        $index
    }
    $getStep = {
        param([string]$DisplayName)
        $lines = $jobsText -split '\n'
        $display = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq "displayName: '$DisplayName'" })
        if($display -lt 0){ throw "No step named $DisplayName" }
        $first = $display
        while($first -ge 0 -and $lines[$first].Trim() -ne '- pwsh: |'){ $first-- }
        $indent = $lines[$first + 1].Length - $lines[$first + 1].TrimStart().Length
        $code = for($i = $first + 1; $i -lt $display; $i++)
        {
            $line = $lines[$i]
            if($line.Trim() -and ($line.Length - $line.TrimStart().Length) -lt $indent){ break }
            if($line.Length -ge $indent){ $line.Substring($indent) }else{ $line.Trim() }
        }
        $code -join "`n"
    }
}

Describe 'Azure DevOps Build and Release: the build tools, the saved dependencies and the record' {
    It 'installs the build tools with the bootstrap, then saves the dependencies, then builds' {
        $bootstrap = $jobsText.IndexOf('Install-MFBuildDependencies.ps1 -Bootstrap')
        $save = $jobsText.IndexOf('Install-MFBuildDependencies.ps1 -SavePath')
        $bootstrap | Should -BeGreaterThan (& $stepAt 'Check Promote to Stable')
        $save | Should -BeGreaterThan $bootstrap
        (& $stepAt 'Get next version and build') | Should -BeGreaterThan $save
    }

    It 'installs a ModuleForge that dependency_source chose before the bootstrap, as the bootstrap can unregister PSGallery' {
        $code = & $getStep 'Install the build tools'
        $code.IndexOf('-Source $source -Name ModuleForge') | Should -BeGreaterThan 0
        $code.IndexOf('-Bootstrap') | Should -BeGreaterThan $code.IndexOf('-Source $source -Name ModuleForge')
        $code | Should -Match ([regex]::Escape('$installed = if($fromGallery){ $fromGallery }else{ $tools | Where-Object Name -eq ''ModuleForge'' }'))
    }

    It 'gives later steps the ModuleForge and Pester versions the bootstrap installed' {
        $code = & $getStep 'Install the build tools'
        $code | Should -Match ([regex]::Escape('##vso[task.setvariable variable=MODULEFORGE_VERSION]$moduleForgeVersion'))
        $code | Should -Match ([regex]::Escape('##vso[task.setvariable variable=PESTER_VERSION]$(($tools | Where-Object Name -eq ''Pester'').ModuleVersion)'))
    }

    It 'saves into the job''s own folder, and tells later steps where' {
        $code = & $getStep 'Save dependencies'
        $code | Should -Match ([regex]::Escape('$savePath = Join-Path -Path $env:AGENT_TEMPDIRECTORY -ChildPath ''mfModules'''))
        $code | Should -Match ([regex]::Escape('##vso[task.setvariable variable=MF_DEPENDENCY_PATH]$savePath'))
    }

    It 'puts the saved dependencies first on PSModulePath in the <_> step' -ForEach 'Get next version and build', 'Publish to Local', 'Build test' {
        (& $getStep $_) | Should -Match ([regex]::Escape('$env:PSModulePath = "$($env:MF_DEPENDENCY_PATH)$([IO.Path]::PathSeparator)$($env:PSModulePath)"'))
    }

    It 'records what it was built with once the package is made, and before it is tested or handed over' {
        $record = & $stepAt 'Record what it was built with'
        $record | Should -BeGreaterThan (& $stepAt 'Publish to Local')
        (& $stepAt 'Build test') | Should -BeGreaterThan $record
        (& $stepAt 'Hand over the package') | Should -BeGreaterThan $record
        $code = & $getStep 'Record what it was built with'
        $code | Should -Match 'Add-MFDependencyRecord @recordSplat'
        $code | Should -Match ([regex]::Escape('SetupFile = Join-Path -Path $env:MF_DEPENDENCY_PATH -ChildPath ''mfBuildSetup.json'''))
        $code | Should -Match ([regex]::Escape('NugetPackagePath = $env:NUGET_PACKAGE_PATH'))
        $code | Should -Match 'BuildPath = '
    }

    It 'installs nothing the bootstrap and the save didn''t' {
        $jobsText | Should -Not -Match '-ForBuildTest'
        @([regex]::Matches($jobsText, 'Install-MFBuildDependencies\.ps1')).Count | Should -Be 3
    }

    It 'has scripts that parse as PowerShell' -ForEach 'Install the build tools', 'Save dependencies', 'Get next version and build', 'Publish to Local', 'Record what it was built with', 'Build test', 'Hand over the package' {
        $errors = $null
        $null = [Management.Automation.Language.Parser]::ParseInput((& $getStep $_), [ref]$null, [ref]$errors)
        $errors | Should -BeNullOrEmpty
    }
}
