# NOTE: This lives in the dedicated /tests folder as what it checks is the workflow and pipeline templates
# (source/resource), which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $templates = foreach($platform in 'github/workflows', 'azureDevOps/pipelines')
    {
        foreach($file in Get-ChildItem -Path (Join-Path -Path $projectRoot -ChildPath "source/resource/$platform") -File)
        {
            @{ Name = "$platform/$($file.Name)"; Path = $file.FullName; GitHub = $platform -like 'github*' }
        }
    }
}

Describe 'Feed tokens in <Name>' -ForEach $templates {
    BeforeAll{
        #Each step's text, from the line that starts it to the next step or job
        $start = if($GitHub){ '^\s+- (name|uses): ' }else{ '^\s+- (pwsh|task|checkout|download|bash|script|publish)\b' }
        $steps = [Collections.Generic.List[string]]::new()
        $step = $null
        foreach($line in Get-Content -LiteralPath $Path)
        {
            if($line -match $start)
            {
                if($step){ $steps.Add($step -join "`n") }
                $step = [Collections.Generic.List[string]]::new()
            }
            if($null -ne $step){ $step.Add($line) }
        }
        if($step){ $steps.Add($step -join "`n") }
        $slots = 1..5 | ForEach-Object { if($GitHub){ "MF_FEED_TOKEN_$($_): `${{ secrets.MF_FEED_TOKEN_$_ }}" }else{ "MF_FEED_TOKEN_$($_): `$(MF_FEED_TOKEN_$_)" } }
    }

    It 'gives all five to every step that installs dependencies' {
        foreach($text in $steps.Where({ $_.Contains('Install-MFBuildDependencies.ps1') }))
        {
            foreach($slot in $slots){ $text.Contains($slot) | Should -BeTrue -Because "$(($text -split "`n")[0].Trim()) needs $slot" }
        }
    }

    It 'gives them to no other step, as the rest run the project''s code, its tests or its dependencies' {
        $installs = $steps.Where({ $_.Contains('Install-MFBuildDependencies.ps1') }).Count
        $mentions = [regex]::Matches((Get-Content -LiteralPath $Path -Raw), 'MF_FEED_TOKEN_1:').Count
        $mentions | Should -Be $installs
    }
}