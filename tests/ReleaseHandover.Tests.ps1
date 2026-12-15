[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $scriptPath = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'source' -AdditionalChildPath 'resource','scripts','Get-ReleaseHandoverDecision.ps1'
    $rocket = [char]::ConvertFromUtf32(0x1F680)
    $headSha = 'a' * 40
    $oldSha = 'b' * 40
    $mergedAt = [datetime]'2026-12-15T10:00:00Z'
    $before = $mergedAt.AddMinutes(-5)
    $after = $mergedAt.AddMinutes(5)
    $posted = $mergedAt.AddMinutes(-30) #When the release comment for the last commit was posted, before anyone asked

    #Access as a table, so each test says who has what. Each lookup is recorded, as a closure has its own script scope
    $lookups = [Collections.Generic.List[string]]::new()
    function Get-TestAccess([hashtable]$Table){ $calls = $lookups; { param($Login) $calls.Add($Login); $Table[$Login] }.GetNewClosure() }
    function Get-TestPullRequest([string[]]$Labels = @()){ [PSCustomObject]@{ Number = 12; HeadSha = $headSha; MergedAt = $mergedAt; Labels = $Labels } }
    function Get-TestLabelEvent([string]$Login, [string]$Label = 'release'){ [PSCustomObject]@{ Label = $Label; Login = $Login; CreatedAt = $before } }
    function Get-TestReaction([string]$Login, [datetime]$At = $before, [string]$Content = 'rocket'){ [PSCustomObject]@{ Content = $Content; Login = $Login; CreatedAt = $At } }
    function Get-TestReleaseComment([object[]]$Reactions = @(), [string]$Sha = $headSha, [string]$Author = 'github-actions[bot]', [datetime]$At = $posted)
    {
        [PSCustomObject]@{ Id = 1; Author = $Author; CreatedAt = $At; Body = "<!-- moduleforge:release-handover sha=$Sha -->`n### Release when merged"; Reactions = $Reactions }
    }
    #A label only counts after the release comment for the last commit, so every test has one, unless it gives its own
    function Get-Decision{ param([hashtable]$Splat) if(!$Splat.ContainsKey('Comments')){ $Splat.Comments = @(Get-TestReleaseComment) }; & $scriptPath @Splat }
}

Describe 'Get-ReleaseHandoverDecision' {
    BeforeEach{ $lookups.Clear() }

    Context 'No signal' {
        It 'Asks for nothing without the label or a rocket' {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'bug'); Comments = @(Get-TestReleaseComment); Permission = (Get-TestAccess @{}) }
            $result.Release | Should -BeFalse
            $result.Asked | Should -BeFalse
            $result.Requested | Should -BeNullOrEmpty
        }

        It 'Doesn''t take a similar label, such as <Label>, for the release label' -ForEach @(
            @{ Label = 'releases' }
            @{ Label = 'release-now' }
            @{ Label = 'prerelease' }
        ) {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels $Label); LabelEvents = @(Get-TestLabelEvent -Login 'alice' -Label $Label); Permission = (Get-TestAccess @{ alice = 'admin' }) }
            $result.Asked | Should -BeFalse
        }

        It 'Ignores reactions other than rocket' {
            $comment = Get-TestReleaseComment -Reactions @((Get-TestReaction -Login 'alice' -Content 'eyes'), (Get-TestReaction -Login 'alice' -Content 'hooray'))
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ alice = 'admin' }) }
            $result.Asked | Should -BeFalse
        }
    }

    Context 'One person' {
        It 'Releases for the release label, from whoever added it' {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'bug','release'); LabelEvents = @((Get-TestLabelEvent -Login 'alice' -Label 'bug'), (Get-TestLabelEvent -Login 'bob')); Permission = (Get-TestAccess @{ alice = 'write'; bob = 'write' }) }
            $result.Release | Should -BeTrue
            $result.Requested | Should -BeExactly 'bob (the release label)'
        }

        It 'Matches the label without regard to case, as GitHub does' {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'Release'); LabelEvents = @(Get-TestLabelEvent -Login 'alice' -Label 'Release'); Permission = (Get-TestAccess @{ alice = 'write' }) }
            $result.Release | Should -BeTrue
        }

        It 'Takes whoever added the label last, when it was removed and added again' {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'release'); LabelEvents = @((Get-TestLabelEvent -Login 'alice'), (Get-TestLabelEvent -Login 'bob')); Permission = (Get-TestAccess @{ alice = 'read'; bob = 'write' }) }
            $result.Release | Should -BeTrue
            $result.Requested | Should -BeExactly 'bob (the release label)'
            $result.Notes | Should -BeNullOrEmpty
        }

        It 'Releases for a rocket on the release comment' {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @(Get-TestReleaseComment -Reactions @(Get-TestReaction -Login 'alice')); Permission = (Get-TestAccess @{ alice = 'admin' }) }
            $result.Release | Should -BeTrue
            $result.Requested | Should -BeExactly "alice (a $rocket)"
        }

        It 'Names one person once, with both ways they asked' {
            $result = Get-Decision @{
                PullRequest = (Get-TestPullRequest -Labels 'release'); LabelEvents = @(Get-TestLabelEvent -Login 'alice')
                Comments = @(Get-TestReleaseComment -Reactions @(Get-TestReaction -Login 'alice')); Permission = (Get-TestAccess @{ alice = 'write' })
            }
            $result.Release | Should -BeTrue
            $result.Signals.Count | Should -Be 2
            $result.Requested | Should -BeExactly "alice (the release label and a $rocket)"
        }

        It 'Looks up each person''s access once' {
            $null = Get-Decision @{
                PullRequest = (Get-TestPullRequest -Labels 'release'); LabelEvents = @(Get-TestLabelEvent -Login 'alice')
                Comments = @(Get-TestReleaseComment -Reactions @(Get-TestReaction -Login 'alice')); Permission = (Get-TestAccess @{ alice = 'write' })
            }
            $lookups | Should -Be @('alice')
        }
    }

    Context 'Several people' {
        It 'Releases once, naming everyone who asked, in order' {
            $comment = Get-TestReleaseComment -Reactions @((Get-TestReaction -Login 'bob'), (Get-TestReaction -Login 'carol'))
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'release'); LabelEvents = @(Get-TestLabelEvent -Login 'alice'); Comments = @($comment); Permission = (Get-TestAccess @{ alice = 'write'; bob = 'admin'; carol = 'write' }) }
            $result.Release | Should -BeTrue
            $result.Requested | Should -BeExactly "alice (the release label), bob (a $rocket) and carol (a $rocket)"
        }

        It 'Still releases when one person has write access and another hasn''t, naming who didn''t count' {
            $comment = Get-TestReleaseComment -Reactions @((Get-TestReaction -Login 'alice'), (Get-TestReaction -Login 'mallory'))
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ alice = 'write'; mallory = 'read' }) }
            $result.Release | Should -BeTrue
            $result.Requested | Should -BeExactly "alice (a $rocket)"
            $result.Notes | Should -Contain "Not counted: a $rocket from mallory, who has read access, not write"
        }

        It 'Doesn''t let a label from someone without access hide a rocket from someone with it' {
            $result = Get-Decision @{
                PullRequest = (Get-TestPullRequest -Labels 'release'); LabelEvents = @(Get-TestLabelEvent -Login 'mallory')
                Comments = @(Get-TestReleaseComment -Reactions @(Get-TestReaction -Login 'alice')); Permission = (Get-TestAccess @{ alice = 'write'; mallory = 'read' })
            }
            $result.Release | Should -BeTrue
            $result.Requested | Should -BeExactly "alice (a $rocket)"
        }

        It 'Releases nothing when nobody who asked has write access' {
            $comment = Get-TestReleaseComment -Reactions @((Get-TestReaction -Login 'mallory'), (Get-TestReaction -Login 'github-actions[bot]'))
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ mallory = 'read' }) }
            $result.Release | Should -BeFalse
            $result.Asked | Should -BeTrue
            $result.Notes | Should -Contain "Not counted: a $rocket from mallory, who has read access, not write"
            $result.Notes | Should -Contain "Not counted: a $rocket from github-actions[bot], who doesn't have write access"
        }
    }

    Context 'Signals that came at the wrong time, or from the wrong place' {
        It 'Ignores reactions on a release comment for an earlier commit' {
            $comment = Get-TestReleaseComment -Sha $oldSha -Reactions @(Get-TestReaction -Login 'alice')
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ alice = 'write' }) }
            $result.Asked | Should -BeFalse
            ($result.Notes -join "`n") | Should -BeLike "*is for $oldSha, not the pull request's last commit*"
        }

        It 'Ignores a rocket added after the merge' {
            $comment = Get-TestReleaseComment -Reactions @(Get-TestReaction -Login 'alice' -At $after)
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ alice = 'write' }) }
            $result.Release | Should -BeFalse
            $result.Asked | Should -BeTrue
            $result.Notes | Should -Contain "Not counted: a $rocket from alice, added after the merge"
        }

        It 'Ignores a comment that copies the marker, from anyone but the workflow' {
            $comment = Get-TestReleaseComment -Author 'mallory' -Reactions @(Get-TestReaction -Login 'alice')
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ alice = 'write' }) }
            $result.Asked | Should -BeFalse
        }

        It 'Uses the latest release comment when there is more than one' {
            $old = Get-TestReleaseComment -Sha $oldSha -Reactions @(Get-TestReaction -Login 'mallory')
            $new = Get-TestReleaseComment -Reactions @(Get-TestReaction -Login 'alice')
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($old, $new); Permission = (Get-TestAccess @{ alice = 'write'; mallory = 'write' }) }
            $result.Requested | Should -BeExactly "alice (a $rocket)"
        }

        It 'Doesn''t count a label with no record of who added it' {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'release'); Permission = (Get-TestAccess @{}) }
            $result.Release | Should -BeFalse
            $result.Notes | Should -Contain 'Not counted: the release label from an unknown account, who doesn''t have write access'
        }

        It 'Doesn''t count a label added before the release comment for the last commit' {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'release'); LabelEvents = @(Get-TestLabelEvent -Login 'alice'); Comments = @(Get-TestReleaseComment -At $before.AddMinutes(1)); Permission = (Get-TestAccess @{ alice = 'write' }) }
            $result.Release | Should -BeFalse
            $result.Asked | Should -BeTrue
            $result.Notes | Should -Contain 'Not counted: the release label from alice, added before the release comment for the last commit'
            $lookups | Should -BeNullOrEmpty
        }

        It 'Doesn''t count a label when the release comment is for an earlier commit' {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'release'); LabelEvents = @(Get-TestLabelEvent -Login 'alice'); Comments = @(Get-TestReleaseComment -Sha $oldSha); Permission = (Get-TestAccess @{ alice = 'write' }) }
            $result.Release | Should -BeFalse
            $result.Asked | Should -BeTrue
            $result.Notes | Should -Contain 'Not counted: the release label from alice, as there''s no release comment for the last commit to show it came after it'
        }

        It 'Doesn''t count a label when there''s no release comment at all' {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'release'); LabelEvents = @(Get-TestLabelEvent -Login 'alice'); Comments = @(); Permission = (Get-TestAccess @{ alice = 'write' }) }
            $result.Release | Should -BeFalse
            $result.Asked | Should -BeTrue
        }
    }

    Context 'Access' {
        It 'Counts <Level> access' -ForEach @(
            @{ Level = 'admin' }
            @{ Level = 'maintain' }
            @{ Level = 'write' }
            @{ Level = 'Write' }
        ) {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @(Get-TestReleaseComment -Reactions @(Get-TestReaction -Login 'alice')); Permission = (Get-TestAccess @{ alice = $Level }) }
            $result.Release | Should -BeTrue
        }

        It 'Doesn''t count <Level> access' -ForEach @(
            @{ Level = 'triage' }
            @{ Level = 'read' }
        ) {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @(Get-TestReleaseComment -Reactions @(Get-TestReaction -Login 'alice')); Permission = (Get-TestAccess @{ alice = $Level }) }
            $result.Release | Should -BeFalse
            $result.Notes | Should -Contain "Not counted: a $rocket from alice, who has $Level access, not write"
        }

        It 'Treats an access lookup that returns <Name> as no access' -ForEach @(
            @{ Name = 'nothing'; Answer = $null }
            @{ Name = 'an error body'; Answer = '{"message":"Resource not accessible by integration","status":"403"}' }
            @{ Name = 'a word containing write'; Answer = 'overwrite' }
        ) {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @(Get-TestReleaseComment -Reactions @(Get-TestReaction -Login 'alice')); Permission = (Get-TestAccess @{ alice = $Answer }) }
            $result.Release | Should -BeFalse
            $result.Notes | Should -Contain "Not counted: a $rocket from alice, who doesn't have write access"
        }
    }
}

Describe 'Release Handover workflow template' {
    BeforeAll{
        $root = Split-Path -Path $PSScriptRoot -Parent
        $workflows = Join-Path -Path $root -ChildPath 'source' -AdditionalChildPath 'resource','github','workflows'
        $template = (Get-Content -Path (Join-Path $workflows 'releaseHandover.yml.example') -Raw) -replace '\r\n', "`n"
        $buildAndRelease = Join-Path $workflows 'buildandrelease.yml'
        #Each run: block's script, to check nothing from the event is written into the code
        $runBlocks = [regex]::Matches($template, '(?ms)^\s+run: \|\n(.*?)(?=^\s{0,6}- name:|^\s{2}[a-z]+:|\z)') | ForEach-Object { $_.Groups[1].Value }
    }

    It 'Should be marked as beta, and say how to turn it on' {
        $template | Should -Match '# BETA'
        $template | Should -Match 'Add-MFProjectWorkflow -Name ReleaseHandover'
        $template | Should -Match 'CODEOWNERS'
        $template | Should -Match '_For commit ``\$short``\. Beta\._'
    }

    It 'Should run on pull_request, never pull_request_target' {
        $template | Should -Match '(?m)^  pull_request:'
        $template | Should -Not -Match 'pull_request_target:'
    }

    It 'Should pass event values through env:, never in a script' {
        $runBlocks.Count | Should -Be 3
        foreach($block in $runBlocks){ $block | Should -Not -Match '\$\{\{' }
    }

    It 'Should call scripts that ship in scripts/' {
        foreach($name in 'Get-ReleaseHandoverDecision.ps1', 'Get-MFCommitSummary.ps1')
        {
            $template | Should -Match ([regex]::Escape("./scripts/$name"))
            Join-Path -Path $root -ChildPath 'source' -AdditionalChildPath 'resource','scripts',$name | Should -Exist
        }
        $template | Should -Not -Match 'source/resource/scripts'
        $template | Should -Not -Match '\.github/scripts'
    }

    It 'Should start Build and Release on the branch merged to, not a fixed one' {
        $template | Should -Match ([regex]::Escape('gh workflow run buildandrelease.yml --ref $env:REF'))
        $template | Should -Match ([regex]::Escape('REF: ${{ github.ref_name }}'))
        $template | Should -Match ([regex]::Escape('$env:GITHUB_REF_NAME -clike $_'))
    }

    It 'Should not mention the downstream test repositories, which only ModuleForge has' {
        $template | Should -Not -Match 'downstream'
    }

    It 'Should find the Release choices it can start in the Build and Release template' {
        #The same pattern the decide step reads Build and Release with
        $options = Select-String -Path $buildAndRelease -Pattern "^\s+-\s+'(.+)'\s*$" | ForEach-Object { $_.Matches[0].Groups[1].Value -replace "''", "'" }
        foreach($choice in 'Next Prerelease', 'New Prerelease Series: minor', 'New Prerelease Series: major')
        {
            @($options | Where-Object { ($_ -split '\(')[0].Trim() -eq $choice }).Count | Should -Be 1 -Because "$choice should be a Release choice"
        }
    }

    It 'Should find the handover input in the Build and Release template, as its check does' {
        Select-String -Path $buildAndRelease -Pattern '^\s+handover:\s*$' -Quiet | Should -BeTrue
        $template | Should -Match ([regex]::Escape("Select-String -Path .github/workflows/buildandrelease.yml -Pattern '^\s+handover:\s*$' -Quiet"))
    }

    It 'Should be an optional workflow Add-MFProjectWorkflow can turn on' {
        $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'source/functions/scaffold/Add-MFProjectWorkflow.ps1'), [ref]$null, [ref]$null)
        $validateSet = $ast.Find({ param($node) $node -is [Management.Automation.Language.AttributeAst] -and $node.TypeName.Name -eq 'ValidateSet' }, $true)
        $validateSet.PositionalArguments.Value | Should -Contain 'ReleaseHandover'
    }
}
