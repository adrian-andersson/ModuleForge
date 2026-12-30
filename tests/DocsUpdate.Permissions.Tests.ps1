[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

#Each job lists its permissions, so every scope it doesn't list is none. Checkout and gh release list use GITHUB_TOKEN,
#which a private repository refuses without contents: read. A public one allows them anyway, which is why
#ModuleForge's own runs never showed it.
#The job that installs and runs the module, and PlatyPS, never holds DOCS_PAT or a write token, and the job that
#holds DOCS_PAT runs none of their code: it applies the docs as a patch, and refuses one that touches .github/

BeforeDiscovery{
    $root = Split-Path -Path $PSScriptRoot -Parent
    $workflows = @(
        @{ Name = 'the template'; Path = Join-Path $root 'source/resource/github/workflows/docsUpdate.yml.example' }
        @{ Name = 'ModuleForge''s own copy'; Path = Join-Path $root '.github/workflows/docsUpdate.yml' }
    )
}

BeforeAll{
    $getPipelineScript = Join-Path -Path $PSScriptRoot -ChildPath 'fixtures/Get-PipelineScript.ps1'
    #Each job under jobs:, as its name and its text, from its line to the next job's
    function Get-WorkflowJob
    {
        param([string]$Text)
        $jobsAt = [regex]::Match($Text, '(?m)^jobs:\r?\n').Index
        $starts = @([regex]::Matches($Text.Substring($jobsAt), '(?m)^  (?<name>[A-Za-z_][\w-]*):\r?\n'))
        for($i = 0; $i -lt $starts.Count; $i++)
        {
            $from = $jobsAt + $starts[$i].Index
            $to = if($i + 1 -lt $starts.Count){ $jobsAt + $starts[$i + 1].Index }else{ $Text.Length }
            $body = $Text.Substring($from, $to - $from)
            [PSCustomObject]@{
                Name = $starts[$i].Groups['name'].Value
                Text = $body
                Permissions = [regex]::Match($body, '(?m)^    permissions:\r?\n(?<scopes>(?:      .*\r?\n)+)').Groups['scopes'].Value
            }
        }
    }
    #What runs the module or its dependencies, as called: installing modules, importing them, or generating the docs.
    #Not their names in prose, such as the pull request's description
    $runsModuleCode = 'Install-MFBuildDependencies\.ps1|Install-PSResource\b|Import-Module\b|Write-MFModuleDocs -|Resolve-MFModuleCase -'
}

Describe 'DocsUpdate in <Name>' -ForEach $workflows {
    BeforeAll {
        $text = Get-Content -LiteralPath $Path -Raw
        $jobs = @(Get-WorkflowJob -Text $text)
        $generate = $jobs | Where-Object { $_.Text -match 'Write-MFModuleDocs -' }
        $pullRequest = $jobs | Where-Object { $_.Text -match 'secrets\.DOCS_PAT' }
    }

    It 'Should list each job''s permissions' {
        $jobs.Count | Should -BeGreaterThan 1
        foreach($job in $jobs){ $job.Permissions | Should -Not -BeNullOrEmpty -Because "$($job.Name) should list its permissions" }
    }

    It 'Should give every job contents: read, for checkout and gh release list on a private repository' {
        foreach($job in $jobs){ $job.Permissions | Should -Match '(?m)^      contents: read\b' -Because "$($job.Name) checks the repository out" }
    }

    It 'Should generate the docs in a job with read permissions only, and no DOCS_PAT' {
        @($generate).Count | Should -Be 1
        $generate.Permissions | Should -Not -Match ':\s*write\b'
        #The feeds' read-only tokens are the one exception, as the module can't be imported without what it depends on. They
        #go to the install step alone, which runs none of the module's code: FeedTokens.Workflows.Tests.ps1 checks that
        $otherSecrets = $generate.Text -replace '(?m)^\s*MF_FEED_TOKEN_[1-5]: \$\{\{ secrets\.MF_FEED_TOKEN_[1-5] \}\}\r?$'
        $otherSecrets | Should -Not -Match 'DOCS_PAT|secrets\.'
    }

    It 'Should push and open the pull request from a job that runs no module code' {
        @($pullRequest).Count | Should -Be 1
        $pullRequest.Name | Should -Not -Be $generate.Name
        $pullRequest.Text | Should -Not -Match $runsModuleCode
        $pullRequest.Text | Should -Match 'git apply --index'
    }

    It 'Should refuse docs changes that touch .github/, before it applies them' {
        $refuse = $pullRequest.Text.IndexOf("-match '^\.github(/|$)'")
        $refuse | Should -BeGreaterThan 0
        $refuse | Should -BeLessThan $pullRequest.Text.IndexOf('git apply --index')
    }

    It 'Should never write DOCS_PAT into the remote''s URL' {
        $text | Should -Not -Match '@github\.com'
        $text | Should -Not -Match 'remote set-url'
    }

    It 'Should pass inputs and outputs to its scripts through env:, never written into them' {
        $writtenIn = foreach($script in & $getPipelineScript -Path $Path){ if($script.Text -match '\$\{\{'){ "line $($script.Line)" } }
        $writtenIn | Should -BeNullOrEmpty
    }
}
