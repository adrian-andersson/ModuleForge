# NOTE: This lives in the dedicated /tests folder as what it checks is the lint and Project Rules pipeline templates
# (source/resource), and ModuleForge's own copies, which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $lint = @(
        'source/resource/github/workflows/scriptAnalyzerLintReport.yml'
        'source/resource/azureDevOps/pipelines/scriptAnalyzerLintReport.yml'
        '.github/workflows/scriptAnalyzerLintReport.yml'
    ) | ForEach-Object { @{ Name = $_; Path = Join-Path $projectRoot $_ } }
    $rules = @(
        'source/resource/github/workflows/projectRules.yml.example'
        'source/resource/azureDevOps/pipelines/projectRules.yml.example'
        '.github/workflows/projectRules.yml'
    ) | ForEach-Object { @{ Name = $_; Path = Join-Path $projectRoot $_ } }
}

BeforeAll{
    #The lines between #BEGIN Name and #END Name, without their indent
    $getMarked = {
        param([string]$Path, [string]$Name)
        $lines = (Get-Content -Path $Path -Raw) -split '\r?\n'
        $start = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq "#BEGIN $Name" })
        $end = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l.Trim() -eq "#END $Name" })
        if($start -lt 0 -or $end -lt $start){ throw "No #BEGIN $Name and #END $Name in $Path" }
        $indent = $lines[$start].Length - $lines[$start].TrimStart().Length
        ($lines[$start..$end] | ForEach-Object { if($_.Length -ge $indent){ $_.Substring($indent) }else{ $_.Trim() } }) -join "`n"
    }
    #A settings block run over a config, in this process, from a folder of its own
    $readSetting = {
        param([string]$Block, $Config, [string]$Variable)
        $dir = Join-Path $TestDrive ([guid]::NewGuid().Guid.Substring(0,8))
        $null = New-Item -ItemType Directory -Path $dir
        $Config | Export-Clixml -LiteralPath (Join-Path $dir 'moduleForgeConfig.xml')
        Push-Location -LiteralPath $dir
        try{ . ([scriptblock]::Create($Block)); Get-Variable -Name $Variable -ValueOnly }finally{ Pop-Location }
    }
}

Describe 'lintMustPass in <Name>' -ForEach $lint {
    BeforeAll{
        $setting = & $getMarked $Path 'lint setting'
        $check = [scriptblock]::Create((& $getMarked $Path 'lint check'))
        $text = Get-Content -Path $Path -Raw
        $failFor = { param($Findings) $env:FINDINGS = $Findings; . $check; $message }
    }
    AfterAll{
        Remove-Item -Path env:FINDINGS -ErrorAction SilentlyContinue
    }

    It 'Should be off when the config hasn''t got it, and read it when it has' {
        & $readSetting $setting ([PSCustomObject]@{ moduleName = 'x' }) 'lintMustPass' | Should -Be 'false'
        & $readSetting $setting ([PSCustomObject]@{ moduleName = 'x'; lintMustPass = $true }) 'lintMustPass' | Should -Be 'true'
        & $readSetting $setting @{ moduleName = 'x'; lintMustPass = $true } 'lintMustPass' | Should -Be 'true'
    }

    It 'Should read it from the branch a pull request merges into' {
        ($text.Contains('ref: ${{ github.event.pull_request.base.sha || github.sha }}') -or $text.Contains('SYSTEM_PULLREQUEST_TARGETBRANCH')) | Should -BeTrue
    }

    It 'Should fail for findings, and when the lint run gave no count' {
        & $failFor '0' | Should -BeNullOrEmpty
        & $failFor '3' | Should -Be '3 lint finding(s). lintMustPass is on, so they fail the check'
        & $failFor '' | Should -Be 'The lint run gave no count of its findings'
    }

    It 'Should only run the check when lintMustPass is on, and say so in the comment' {
        ($text.Contains("if: needs.settings.outputs.lintMustPass == 'true'") -or $text.Contains("eq(dependencies.Plan.outputs['settings.lintMustPass'], 'true')")) | Should -BeTrue
        $text.Contains("'_Findings fail the check, as lintMustPass is on_'") | Should -BeTrue
        $text.Contains("'_Code Quality Advisory Only_'") | Should -BeTrue
    }
}

Describe 'projectRulesMustPass in <Name>' -ForEach $rules {
    BeforeAll{
        $setting = & $getMarked $Path 'project rules setting'
        $check = [scriptblock]::Create((& $getMarked $Path 'project rules check'))
        $failFor = {
            param([string]$Named, [string]$RanSets, [string]$NotCleanSets)
            $env:MUST_PASS = $Named; $env:RAN = $RanSets; $env:NOT_CLEAN = $NotCleanSets
            . $check
            $message
        }
    }
    AfterAll{
        'MUST_PASS','RAN','NOT_CLEAN' | ForEach-Object { Remove-Item -Path "env:$_" -ErrorAction SilentlyContinue }
    }

    It 'Should name no sets when the config hasn''t got it, and list the ones it names' {
        & $readSetting $setting ([PSCustomObject]@{ moduleName = 'x' }) 'mustPass' | Should -BeNullOrEmpty
        & $readSetting $setting ([PSCustomObject]@{ moduleName = 'x'; projectRulesMustPass = [string[]]@('SecretsScan', 'CrossPlatform') }) 'mustPass' | Should -Be 'SecretsScan,CrossPlatform'
        & $readSetting $setting @{ moduleName = 'x'; projectRulesMustPass = 'SecretsScan' } 'mustPass' | Should -Be 'SecretsScan'
    }

    It 'Should leave out a name that couldn''t be a rule set''s' {
        & $readSetting $setting ([PSCustomObject]@{ moduleName = 'x'; projectRulesMustPass = [string[]]@('SecretsScan', 'a,b', '$(x)') }) 'mustPass' | Should -Be 'SecretsScan'
    }

    It 'Should pass when the sets it names come back clean, whatever the others found' {
        & $failFor 'SecretsScan' 'CrossPlatform,SecretsScan' 'CrossPlatform' | Should -BeNullOrEmpty
    }

    It 'Should fail for a set it names that has findings or couldn''t run, matched without regard to case' {
        & $failFor 'secretsscan,CrossPlatform' 'CrossPlatform,SecretsScan' 'SecretsScan' | Should -Be 'SecretsScan didn''t come back clean. projectRulesMustPass names them, so they fail the check'
    }

    It 'Should fail for a set it names that didn''t run at all' {
        & $failFor 'SecretScan' 'SecretsScan' '' | Should -Be 'SecretScan didn''t run. projectRulesMustPass names them, so they fail the check'
    }

    It 'Should warn about possible secrets where they don''t fail the check, and only there' {
        $warning = [scriptblock]::Create((& $getMarked $Path 'secrets warning'))
        $warnFor = {
            param([string]$Named, [int]$Count)
            $env:MUST_PASS = $Named
            $result = [PSCustomObject]@{ RuleSets = @([PSCustomObject]@{ Name = 'SecretsScan'; Status = $(if($Count){ 'Findings' }else{ 'Clean' }); Findings = @(1..3 | Select-Object -First $Count) }, [PSCustomObject]@{ Name = 'Pitfalls'; Status = 'Findings'; Findings = @(1,2) }) }
            . $warning
            $secretsWarning
        }
        & $warnFor '' 2 | Should -Be '2 possible secrets in the code. The check passes, as projectRulesMustPass doesn''t name SecretsScan'
        & $warnFor 'Pitfalls' 1 | Should -BeLike '1 possible secret in the code.*'
        #Azure DevOps gives a dash for none
        & $warnFor '-' 1 | Should -BeLike '1 possible secret in the code.*'
        & $warnFor 'Pitfalls,secretsscan' 2 | Should -BeNullOrEmpty
        & $warnFor '' 0 | Should -BeNullOrEmpty
        Get-Content -Path $Path -Raw | Should -Match '(::warning title=SecretsScan::|##vso\[task\.logissue type=warning\]SecretsScan: )\$secretsWarning'
    }
}

Describe 'The settings and checks' {
    It 'Should be the same in every <Kind> pipeline, so they read and judge alike' -ForEach @(
        @{ Kind = 'lint'; Paths = @($lint.Path); Blocks = @('lint setting', 'lint check') }
        @{ Kind = 'Project Rules'; Paths = @($rules.Path); Blocks = @('project rules setting', 'project rules check', 'secrets warning') }
    ) {
        foreach($block in $Blocks)
        {
            @($Paths.ForEach{ & $getMarked $_ $block }) | Select-Object -Unique | Should -HaveCount 1 -Because "the $block block should match"
        }
    }
}
