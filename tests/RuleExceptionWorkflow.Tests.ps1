# NOTE: This lives in the dedicated /tests folder as what it checks is the Project Rules pipeline templates
# (source/resource), and ModuleForge's own copy, which are not discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $workflows = @(
        @{ Name = 'GitHub template'; File = 'source/resource/github/workflows/projectRules.yml.example'; Report = 'String' }
        @{ Name = 'Azure DevOps template'; File = 'source/resource/azureDevOps/pipelines/projectRules.yml.example'; Report = 'Object' }
        @{ Name = 'ModuleForge''s own'; File = '.github/workflows/projectRules.yml'; Report = 'String' }
    ) | ForEach-Object { $_.Path = Join-Path $projectRoot $_.File; $_ }
}

BeforeAll{
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scriptText = Get-Content -LiteralPath (Join-Path $projectRoot 'source/resource/scripts/Get-MFRuleException.ps1') -Raw
    . (join-path -path $projectRoot -childPath 'tests/fixtures/GitRepoFixture.ps1')
    $repos = [Collections.Generic.List[string]]::new()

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
    #A project with the script where the templates and ModuleForge's own workflow run it, and a branch that adds a
    #suppression. -Merge merges it as a pull request's merge commit, so HEAD's first parent is main
    $newRepo = {
        param([switch]$Merge)
        $start = @{
            'moduleForgeConfig.xml' = [Management.Automation.PSSerializer]::Serialize(@{ moduleName = 'Exceptions' }, 2)
            'scripts/Get-MFRuleException.ps1' = $scriptText
            'source/resource/scripts/Get-MFRuleException.ps1' = $scriptText
            'source/functions/Get-Thing.ps1' = "function Get-Thing { [CmdletBinding()] PARAM() 'thing' }`n"
        }
        $change = @{ 'source/functions/Get-Thing.ps1' = "function Get-Thing { [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'On purpose')] [CmdletBinding()] PARAM() Write-Host 'thing' }`n" }
        $root = New-MFTestGitRepo -History @(
            @{ Message = 'chore: start'; Files = $start }
            @{ Message = 'feat: write it'; Branch = 'feature'; Files = $change }
        ) -Checkout $(if($Merge){ 'main' }else{ 'feature' })
        $repos.Add($root)
        if($Merge)
        {
            Push-Location -LiteralPath $root
            try{ git merge --no-ff --quiet -m 'Merge feature into main' feature 2>$null }finally{ Pop-Location }
        }
        $root
    }
    #The block run in the project, as the workflow runs it, giving back what it set
    $runBlock = {
        param([string]$Block, [string]$Root)
        $env:BASE_REF = 'main'
        $env:SYSTEM_PULLREQUEST_TARGETBRANCH = 'refs/heads/main'
        Push-Location -LiteralPath $Root
        try{ . ([scriptblock]::Create($Block)); $exceptions }finally{ Pop-Location }
    }
}

AfterAll{
    foreach($repo in $repos){ Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue }
    Remove-Item -Path env:BASE_REF, env:SYSTEM_PULLREQUEST_TARGETBRANCH -ErrorAction SilentlyContinue
}

Describe 'The rule exceptions in <Name>' -ForEach $workflows {
    BeforeAll{
        $block = & $getMarked $Path 'rule exceptions'
    }

    It 'lists the pull request''s exceptions, compared with the branch it merges into, by name' {
        $exceptions = & $runBlock $block (& $newRepo -Merge)
        $report = if($Report -eq 'Object'){ $exceptions.Report }else{ $exceptions }
        $report.Contains('**1 suppression** since this left `main`') | Should -BeTrue
        $report | Should -BeLike '*PSAvoidUsingWriteHost in Get-Thing*'
        if($Report -eq 'Object'){ @($exceptions.Exceptions).Count | Should -Be 1 }
    }

    It 'lists nothing when HEAD isn''t a merge commit, as there''s no pull request to compare' {
        & $runBlock $block (& $newRepo) | Should -BeNullOrEmpty
    }

    It 'fetches the merge commit''s parent, which the comparison needs' {
        (Get-Content -LiteralPath $Path -Raw) | Should -Match '(fetch-depth|fetchDepth): 2'
    }
}
