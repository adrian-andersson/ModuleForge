[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $scriptPath = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'source' -AdditionalChildPath 'resource','scripts','pull-request','Get-ReleaseHandoverDecision.ps1'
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
    function Get-TestReaction([string]$Login, [datetime]$At = $before, [string]$Content = 'rocket', [string]$Name, [switch]$Service, [string]$Text){ [PSCustomObject]@{ Content = $Content; Login = $Login; CreatedAt = $At; Name = $Name; Service = [bool]$Service; Text = $Text } }
    #An Azure DevOps reply, built from code points so this file needs nothing but ASCII
    function Get-TestReply([string]$Login, [string]$Text, [string]$Name){ Get-TestReaction -Login $Login -Name $Name -Content 'rocket-reply' -Text $Text }
    function ConvertFrom-TestCodePoint([int[]]$CodePoints){ -join ($CodePoints | ForEach-Object { [char]::ConvertFromUtf32($_) }) }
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
        It 'Doesn''t count a rocket on a release comment for an earlier commit, but says so' {
            $comment = Get-TestReleaseComment -Sha $oldSha -Reactions @(Get-TestReaction -Login 'alice')
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ alice = 'write' }) }
            $result.Release | Should -BeFalse
            $result.Asked | Should -BeTrue
            ($result.Notes -join "`n") | Should -BeLike "*is for $oldSha, not the pull request's last commit*"
            $result.Notes | Should -Contain "Not counted: a $rocket from alice, on the release comment for an earlier commit, bbbbbbb"
            $lookups | Should -BeNullOrEmpty
        }

        It 'Says why a rocket on an earlier release comment didn''t count, beside one that did on the latest' {
            $old = Get-TestReleaseComment -Sha $oldSha -Reactions @(Get-TestReaction -Login 'bob')
            $new = Get-TestReleaseComment -Reactions @(Get-TestReaction -Login 'alice')
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($old, $new); Permission = (Get-TestAccess @{ alice = 'write'; bob = 'write' }) }
            $result.Requested | Should -BeExactly "alice (a $rocket)"
            $result.Notes | Should -Contain "Not counted: a $rocket from bob, on the release comment for an earlier commit, bbbbbbb"
        }

        It 'Doesn''t read a comment that only quotes the marker, such as a commit summary, as the release comment' {
            $quoting = [PSCustomObject]@{ Id = 2; Author = 'github-actions[bot]'; CreatedAt = $posted; Reactions = @(Get-TestReaction -Login 'alice')
                Body = "### Commit Summary`n| abc1234 | chore: <!-- moduleforge:release-handover sha=$headSha --> |" }
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($quoting); Permission = (Get-TestAccess @{ alice = 'write' }) }
            $result.Release | Should -BeFalse
            $result.Asked | Should -BeFalse
            $lookups | Should -BeNullOrEmpty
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

    Context 'Azure DevOps' {
        BeforeAll{
            $completer = [PSCustomObject]@{ Login = 'id-bob'; Name = 'Bob Jones' }
        }

        It 'Names someone by their display name, and looks up their access by their id' {
            $comment = Get-TestReleaseComment -Author 'Build Service' -Reactions @(Get-TestReaction -Login 'id-alice' -Name 'Alice Smith')
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); CommentAuthor = 'Build Service'; Permission = (Get-TestAccess @{ 'id-alice' = 'write' }) }
            $result.Release | Should -BeTrue
            $result.Requested | Should -BeExactly "Alice Smith (a $rocket)"
            $lookups | Should -Be @('id-alice')
        }

        It 'Names someone by their display name when they don''t count' {
            $comment = Get-TestReleaseComment -Reactions @(Get-TestReaction -Login 'id-mallory' -Name 'Mallory')
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ 'id-mallory' = 'read' }) }
            $result.Notes | Should -Contain "Not counted: a $rocket from Mallory, who has read access, not write"
        }

        It 'Never counts a reply with a rocket and other text, as it may not be asking, but says so' {
            $comment = Get-TestReleaseComment -Reactions @(Get-TestReply -Login 'id-alice' -Name 'Alice Smith' -Text "$rocket sdfsdf")
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ 'id-alice' = 'admin' }) }
            $result.Release | Should -BeFalse
            $result.Asked | Should -BeTrue
            $result.Notes | Should -Contain "Not counted: a reply from Alice Smith with a $rocket and other text, so it may not be asking for a release. Reply with a $rocket alone"
            $lookups | Should -BeNullOrEmpty
        }

        It 'Counts a reply holding only <Case>' -ForEach @(
            @{ Case = 'a rocket'; Points = @(0x1F680) }
            @{ Case = 'a rocket with spaces and new lines around it'; Points = @(0x20, 0x0A, 0x1F680, 0x20, 0x0D, 0x0A) }
            @{ Case = 'a rocket and ! . ,'; Points = @(0x1F680, 0x21, 0x21, 0x2E, 0x2C) }
            @{ Case = 'several rockets'; Points = @(0x1F680, 0x1F680, 0x20, 0x1F680) }
            @{ Case = 'a rocket and other emoji, joined and with variation selectors and skin tones'; Points = @(0x1F389, 0x1F680, 0x2728, 0x2764, 0xFE0F, 0x1F44D, 0x1F3FD, 0x1F468, 0x200D, 0x1F4BB) }
            @{ Case = 'the :rocket: shortcode, with another'; Points = @(0x3A, 0x72, 0x6F, 0x63, 0x6B, 0x65, 0x74, 0x3A, 0x20, 0x3A, 0x74, 0x61, 0x64, 0x61, 0x3A) }
        ) {
            $comment = Get-TestReleaseComment -Reactions @(Get-TestReply -Login 'id-alice' -Text (ConvertFrom-TestCodePoint $Points))
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ 'id-alice' = 'write' }) }
            $result.Release | Should -BeTrue
            $result.Notes | Should -BeNullOrEmpty
        }

        It 'Doesn''t count, but notes, a reply with a rocket and <Case>' -ForEach @(
            @{ Case = 'words'; Points = @(0x73, 0x64, 0x66, 0x73, 0x64, 0x66) }
            @{ Case = 'a question mark'; Points = @(0x3F) }
            @{ Case = 'a question mark emoji'; Points = @(0x2753) }
            @{ Case = 'a cross'; Points = @(0x274C) }
            @{ Case = 'a thumbs down'; Points = @(0x1F44E) }
            @{ Case = 'a stop sign'; Points = @(0x1F6D1) }
            @{ Case = 'a question shortcode'; Points = @(0x3A, 0x71, 0x75, 0x65, 0x73, 0x74, 0x69, 0x6F, 0x6E, 0x3A) }
            @{ Case = 'a number'; Points = @(0x32) }
        ) {
            $comment = Get-TestReleaseComment -Reactions @(Get-TestReply -Login 'id-alice' -Name 'Alice Smith' -Text "$rocket $(ConvertFrom-TestCodePoint $Points)")
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ 'id-alice' = 'write' }) }
            $result.Release | Should -BeFalse
            $result.Asked | Should -BeTrue
            $result.Notes | Should -Contain "Not counted: a reply from Alice Smith with a $rocket and other text, so it may not be asking for a release. Reply with a $rocket alone"
        }

        It 'Ignores a reply without a rocket' {
            $comment = Get-TestReleaseComment -Reactions @(Get-TestReply -Login 'id-alice' -Text "looks good $(ConvertFrom-TestCodePoint 0x1F389)")
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ 'id-alice' = 'write' }) }
            $result.Asked | Should -BeFalse
            $result.Notes | Should -BeNullOrEmpty
        }

        It 'Releases for a clean rocket reply beside an unclear one, noting the unclear one' {
            $comment = Get-TestReleaseComment -Reactions @((Get-TestReply -Login 'id-alice' -Name 'Alice Smith' -Text "$rocket now?"), (Get-TestReply -Login 'id-bob' -Name 'Bob Jones' -Text $rocket))
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ 'id-bob' = 'write' }) }
            $result.Release | Should -BeTrue
            $result.Requested | Should -BeExactly "Bob Jones (a $rocket)"
            $result.Notes | Should -HaveCount 1
        }

        It 'Puts the release tag down to whoever completed the pull request, with -LabelSource Completer' {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'release'); LabelSource = 'Completer'; CompletedBy = $completer; LabelKind = 'tag'; Permission = (Get-TestAccess @{ 'id-bob' = 'write' }) }
            $result.Release | Should -BeTrue
            $result.Requested | Should -BeExactly 'Bob Jones (the release tag)'
            $lookups | Should -Be @('id-bob')
        }

        It 'Doesn''t count the tag when whoever completed the pull request hasn''t got write access' {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'release'); LabelSource = 'Completer'; CompletedBy = $completer; LabelKind = 'tag'; Permission = (Get-TestAccess @{ 'id-bob' = 'read' }) }
            $result.Release | Should -BeFalse
            $result.Notes | Should -Contain 'Not counted: the release tag from Bob Jones, who has read access, not write'
        }

        It 'Doesn''t count the tag without a release comment for the last commit, as nothing shows it was cleared since' {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'release'); Comments = @(Get-TestReleaseComment -Sha $oldSha); LabelSource = 'Completer'; CompletedBy = $completer; LabelKind = 'tag'; Permission = (Get-TestAccess @{ 'id-bob' = 'write' }) }
            $result.Release | Should -BeFalse
            $result.Asked | Should -BeTrue
            $result.Notes | Should -Contain 'Not counted: the release tag from Bob Jones, as there''s no release comment for the last commit to show it came after it'
        }

        It 'Doesn''t count the tag with -LabelSource Off, and says to reply with a rocket' {
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'release'); LabelSource = 'Off'; CompletedBy = $completer; LabelKind = 'tag'; Permission = (Get-TestAccess @{ 'id-bob' = 'write' }) }
            $result.Release | Should -BeFalse
            $result.Asked | Should -BeTrue
            $result.Notes | Should -Contain "Not counted: the release tag, as allowAZDTagRelease is off, and a tag doesn't say who added it. Reply with a $rocket under the release comment instead, or turn it on with ``Update-MFProject -AllowAZDTagRelease `$true``, which puts the tag down to whoever completes the pull request"
            $lookups | Should -BeNullOrEmpty
        }

        It 'Never counts a rocket from a service identity, such as the build service, whatever its access' {
            $comment = Get-TestReleaseComment -Reactions @(Get-TestReaction -Login 'id-build' -Name 'ModuleForge Build Service (org)' -Service)
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ 'id-build' = 'write' }) }
            $result.Release | Should -BeFalse
            $result.Asked | Should -BeTrue
            $result.Notes | Should -Contain "Not counted: a $rocket from ModuleForge Build Service (org), a service identity, such as a build service, which never counts"
            $lookups | Should -BeNullOrEmpty
        }

        It 'Never counts the tag when a service identity completed the pull request' {
            $service = [PSCustomObject]@{ Login = 'id-build'; Name = 'Project Collection Build Service (org)'; Service = $true }
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'release'); LabelSource = 'Completer'; CompletedBy = $service; LabelKind = 'tag'; Permission = (Get-TestAccess @{ 'id-build' = 'admin' }) }
            $result.Release | Should -BeFalse
            $result.Notes | Should -Contain 'Not counted: the release tag from Project Collection Build Service (org), a service identity, such as a build service, which never counts'
        }

        It 'Still releases for a person beside a service identity that doesn''t count' {
            $comment = Get-TestReleaseComment -Reactions @((Get-TestReaction -Login 'id-build' -Name 'Build Service' -Service), (Get-TestReaction -Login 'id-alice' -Name 'Alice Smith'))
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest); Comments = @($comment); Permission = (Get-TestAccess @{ 'id-build' = 'write'; 'id-alice' = 'write' }) }
            $result.Release | Should -BeTrue
            $result.Requested | Should -BeExactly "Alice Smith (a $rocket)"
        }

        It 'Still releases for a rocket with -LabelSource Off' {
            $comment = Get-TestReleaseComment -Reactions @(Get-TestReaction -Login 'id-alice' -Name 'Alice Smith')
            $result = Get-Decision @{ PullRequest = (Get-TestPullRequest -Labels 'release'); Comments = @($comment); LabelSource = 'Off'; LabelKind = 'tag'; Permission = (Get-TestAccess @{ 'id-alice' = 'write' }) }
            $result.Release | Should -BeTrue
            $result.Requested | Should -BeExactly "Alice Smith (a $rocket)"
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

    It 'Should say how to turn it on, and not call itself beta' {
        $template | Should -Match 'Add-MFProjectWorkflow -Name ReleaseHandover'
        $template | Should -Match 'CODEOWNERS'
        $template | Should -Match '_For commit ``\$short``\._'
        $template | Should -Not -Match '(?i)\bbeta\b'
    }

    It 'Should only post the release comment on a pull request into a branch whose merge it acts on' {
        $triggers = [regex]::Match($template, '(?ms)^on:\n(.*?)^jobs:').Groups[1].Value
        $pullRequest = [regex]::Match($triggers, '(?ms)^  pull_request:\n(.*?)^  push:').Groups[1].Value
        $push = $triggers.Substring($triggers.IndexOf('  push:'))
        $branches = '(?m)^    branches: (\[[^\]]+\])'
        [regex]::Match($pullRequest, $branches).Groups[1].Value | Should -Be '[main]'
        [regex]::Match($pullRequest, $branches).Groups[1].Value | Should -Be ([regex]::Match($push, $branches).Groups[1].Value)
    }

    It 'Should make the release label only when there isn''t one, in <File>, so a project''s own colour and description stay' -ForEach @(
        @{ File = 'the template'; Relative = 'source/resource/github/workflows/releaseHandover.yml.example' }
        @{ File = 'ModuleForge''s own'; Relative = '.github/workflows/releaseHandover.yml' }
    ) {
        $text = (Get-Content -Path (Join-Path $root $Relative) -Raw) -replace '\r\n', "`n"
        $step = [scriptblock]::Create([regex]::Match($text, '(?s)#So the label is there to add\..*?(?=\n\s*\n)').Value)
        $calls = [Collections.Generic.List[string]]::new()
        $repo = 'owner/repo'
        $exists = $true
        $refuse = $false
        function gh
        {
            $calls.Add($args -join ' ')
            if($args[0] -eq 'api'){ $global:LASTEXITCODE = [int]!$exists; if($exists){ 'release' }else{ '{"message":"Not Found"}' }; return }
            $global:LASTEXITCODE = [int]$refuse
        }
        & $step
        $calls | Should -Be @('api repos/owner/repo/labels/release --jq .name')

        $calls.Clear()
        $exists = $false
        & $step 6>$null
        $calls | Should -HaveCount 2
        $calls[1] | Should -BeLike 'label create release --color*'
        $calls[1] | Should -Not -Match '--force'

        $refuse = $true
        & $step 3>&1 6>$null | Should -BeLike 'Unable to make the release label*'
    }

    It 'Should only read a comment that starts with the marker as a release comment' {
        [regex]::Matches($template, 'startswith\("<!-- moduleforge:release-handover"\)').Count | Should -Be 2
        $template | Should -Not -Match 'contains\("<!-- moduleforge:release-handover'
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
            $template | Should -Match ([regex]::Escape("./scripts/pull-request/$name"))
            Join-Path -Path $root -ChildPath 'source' -AdditionalChildPath 'resource','scripts','pull-request',$name | Should -Exist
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

Describe 'Release Handover Azure DevOps pipeline template' {
    BeforeAll{
        $root = Split-Path -Path $PSScriptRoot -Parent
        $pipelines = Join-Path -Path $root -ChildPath 'source' -AdditionalChildPath 'resource','azureDevOps','pipelines'
        $template = (Get-Content -Path (Join-Path $pipelines 'releaseHandover.yml.example') -Raw) -replace '\r\n', "`n"
        $buildAndRelease = Join-Path $pipelines 'buildAndRelease.yml'
        #Each job's first script, by the job it's in, and every step's script and the YAML after it, for start's two steps
        $scripts = @{}
        $steps = @{}
        foreach($job in [regex]::Matches($template, '(?ms)^- job: (\w+)\n(.*?)(?=^- job:|\z)'))
        {
            $steps[$job.Groups[1].Value] = @(foreach($step in [regex]::Matches($job.Groups[2].Value, '(?ms)^  - pwsh: \|\n(.*?)^(    (?:displayName|name):.*?)(?=^  - |\z)'))
            {
                [PSCustomObject]@{ Script = $step.Groups[1].Value -replace '(?m)^      ', ''; Yaml = $step.Groups[2].Value }
            })
            $scripts[$job.Groups[1].Value] = $steps[$job.Groups[1].Value][0].Script
        }
    }

    It 'Should say how to turn it on and set it up, and not call itself testing' {
        $template | Should -Match 'Add-MFProjectWorkflow -Name ReleaseHandover -Platform AzureDevOps'
        $template | Should -Match 'build validation'
        $template | Should -Match 'Queue builds and Edit\s+#?\s*queue build configuration to Allow'
        $template | Should -Match '_For commit ``\$short``\._'
        $template | Should -Not -Match '(?i)use at your own risk'
    }

    It 'Should have prepare, decide and start, each with a script that parses' {
        $scripts.Keys | Sort-Object | Should -Be @('decide','prepare','start')
        foreach($name in $scripts.Keys)
        {
            $errors = $null
            $null = [Management.Automation.Language.Parser]::ParseInput($scripts[$name], [ref]$null, [ref]$errors)
            $errors | Should -BeNullOrEmpty -Because "$name's script should parse"
        }
    }

    It 'Should pass pipeline values through env:, never as macros in a script' {
        foreach($name in $scripts.Keys)
        {
            $scripts[$name] | Should -Not -Match '\$\((System|Build|Agent)\.' -Because "$name should read them from env:"
            $scripts[$name] | Should -Not -Match '\$\{\{'
        }
    }

    It 'Should post for the pull request''s last commit, not the merge commit the run checks out' {
        $template | Should -Match ([regex]::Escape('SOURCE_COMMIT: $(System.PullRequest.SourceCommitId)'))
        $scripts.prepare | Should -Not -Match 'SOURCE_VERSION'
    }

    It 'Should change nothing when the release comment is already there for the last commit, or a newer commit has come' {
        $scripts.prepare | Should -Match ([regex]::Escape('if($current){'))
        $scripts.prepare | Should -Match ([regex]::Escape('if($pr.lastMergeSourceCommit.commitId -ne $head)'))
    }

    It 'Should only take a release comment its own identity posted, as anyone can set a thread''s properties' {
        foreach($name in 'prepare','decide'){ $scripts[$name] | Should -Match ([regex]::Escape('/_apis/connectionData')) }
        $scripts.prepare | Should -Match ([regex]::Escape('@($_.comments)[0].author.id -eq $me.id'))
        $scripts.decide | Should -Match ([regex]::Escape('CommentAuthor = $me.id'))
    }

    It 'Should pass each rocket reply with its text, for the decision script to judge' {
        $scripts.decide | Should -Match ([regex]::Escape("Content = 'rocket-reply'; Text = `"`$(`$_.content)`""))
    }

    It 'Should start Build and Release in one step, and say why not in another, so only one runs and shows' {
        $steps.start | Should -HaveCount 2
        $steps.start[0].Yaml | Should -Match "displayName: 'Start Build and Release'"
        $steps.start[0].Yaml | Should -Match ([regex]::Escape("condition: and(succeeded(), eq(variables['RUN'], 'true'))"))
        $steps.start[1].Yaml | Should -Match "displayName: 'Say on the pull request why nothing was released'"
        $steps.start[1].Yaml | Should -Match ([regex]::Escape("condition: and(succeeded(), ne(variables['RUN'], 'true'))"))
        $scripts.start | Should -Not -Match ([regex]::Escape("if(`$env:RUN -ne 'true')"))
        $errors = $null
        $null = [Management.Automation.Language.Parser]::ParseInput($steps.start[1].Script, [ref]$null, [ref]$errors)
        $errors | Should -BeNullOrEmpty
        $steps.start[1].Script | Should -Not -Match '\$\((System|Build|Agent)\.'
        $steps.start[1].Script | Should -Match ([regex]::Escape("status = 'wontFix'"))
    }

    It 'Should check Queue builds and Edit queue build configuration before queueing, as a run with parameters needs both' {
        $scripts.start | Should -Match ([regex]::Escape("128 = 'Queue builds'; 65536 = 'Edit queue build configuration'"))
        $scripts.start.IndexOf('$missing') | Should -BeLessThan $scripts.start.IndexOf('/runs"')
    }

    It 'Should ask connectionData for a preview version, as it refuses 7.1, and give every other call 7.1' {
        foreach($name in 'prepare','decide','start'){
            $calls = [regex]::Matches($scripts[$name], '_apis/connectionData[^"]*') | ForEach-Object Value
            $calls | Should -Not -BeNullOrEmpty
            $calls | ForEach-Object { $_ | Should -Match 'api-version=7\.1-preview' }
            $scripts[$name] | Should -Match ([regex]::Escape("if(`$Uri -notmatch '[?&]api-version='){"))
        }
    }

    It 'Should reply on an earlier release comment with a link to the new one, then close it' {
        $scripts.prepare | Should -Match 'discussionId='
        $scripts.prepare | Should -Match ([regex]::Escape("status = 'closed'"))
    }

    It 'Should mark service identities, which never count, and read the tag setting' {
        $scripts.decide | Should -Match ([regex]::Escape("-like 'svc.*'"))
        $scripts.decide | Should -Match 'allowAZDTagRelease'
        $scripts.decide | Should -Match ([regex]::Escape("LabelKind = 'tag'"))
    }

    It 'Should call scripts that ship in scripts/' {
        foreach($name in 'Get-ReleaseHandoverDecision.ps1', 'Get-MFCommitSummary.ps1')
        {
            $scripts.decide | Should -Match ([regex]::Escape("./scripts/pull-request/$name"))
            Join-Path -Path $root -ChildPath 'source' -AdditionalChildPath 'resource','scripts','pull-request',$name | Should -Exist
        }
    }

    It 'Should not mention the downstream test repositories, which only ModuleForge has' {
        $template | Should -Not -Match 'downstream'
    }

    It 'Should find the Release choices it can start in the Azure DevOps Build and Release template' {
        $options = Select-String -Path $buildAndRelease -Pattern "^\s+-\s+'(.+)'\s*$" | ForEach-Object { $_.Matches[0].Groups[1].Value -replace "''", "'" }
        foreach($choice in 'Next Prerelease', 'New Prerelease Series: minor', 'New Prerelease Series: major')
        {
            @($options | Where-Object { ($_ -split '\(')[0].Trim() -eq $choice }).Count | Should -Be 1 -Because "$choice should be a Release choice"
        }
    }

    It 'Should find the handover parameter in the Azure DevOps Build and Release template, as its check does' {
        Select-String -Path $buildAndRelease -Pattern '^\s+-\s+name:\s+handover\s*$' -Quiet | Should -BeTrue
        $scripts.decide | Should -Match ([regex]::Escape("-Pattern '^\s+-\s+name:\s+handover\s*$' -Quiet"))
    }
}
