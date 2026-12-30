# NOTE: This lives in the dedicated /tests folder as the script under test is a resource template,
# and neither source/resource nor its tests are discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/Get-MFBuildRepository.ps1'
    $templatePath = join-path -path $projectRoot -childPath 'source/resource/projectRoot/BuildRepositories.psd1'

    function New-TestProject
    {
        PARAM([string]$Repositories,[string]$Dependencies)
        $root = join-path -path $TestDrive -childPath ([guid]::NewGuid().Guid)
        $null = new-item -Path $root -ItemType Directory -Force
        $null = new-item -Path (join-path $root 'moduleForgeConfig.xml') -ItemType File
        if($Repositories){ Set-Content -LiteralPath (join-path $root 'BuildRepositories.psd1') -Value $Repositories }
        if($Dependencies){ Set-Content -LiteralPath (join-path $root 'BuildDependencies.psd1') -Value $Dependencies }
        $root
    }

    $galleryOnly = @"
@{
    'ModuleForge' = @{ version = '[1.6.0, 2.0.0)'; repository = 'PSGallery' }
    'Pester' = @{ version = '[6.3.0, 7.0.0)'; repository = 'PSGallery' }
    'ImportExcel' = @{ version = '[7.8.0, 8.0.0)'; repository = 'PSGallery' }
}
"@
    $oneFeed = "@{ Policy = 'POLICY'; Feeds = @( @{ Name = 'Vetted'; Uri = 'https://registry.example.org'; Type = 'ContainerRegistry' } ) }"
}

Describe 'Get-MFBuildRepository with no BuildRepositories.psd1' {
    It 'Should give the Default policy, with MAR and PSGallery usable for everything' {
        $result = & $scriptPath -ProjectPath (New-TestProject -Dependencies $galleryOnly)
        $result.Policy | Should -Be 'Default'
        $result.File | Should -BeNullOrEmpty
        $result.Valid | Should -BeTrue
        $result.Feeds.Name | Should -Be @('MAR','PSGallery')
        $result.Feeds.UsedFor | Should -Be @('Everything','Everything')
        ($result.Feeds | Where-Object Name -eq 'MAR').Type | Should -Be 'ContainerRegistry'
    }

    It 'Should say where each dependency comes from, and which are build tools' {
        $result = & $scriptPath -ProjectPath (New-TestProject -Dependencies $galleryOnly)
        $result.Dependencies.Name | Should -Be @('ImportExcel','ModuleForge','Pester')
        $result.Dependencies.Feed | Should -Be @('PSGallery','PSGallery','PSGallery')
        $result.Dependencies.BuildTool | Should -Be @($false,$true,$true)
        ($result.Dependencies | Where-Object Name -eq 'Pester').Version | Should -Be '[6.3.0, 7.0.0)'
    }

    It 'Should warn, not fail, when an entry names no repository, as PSResourceGet then looks everywhere' {
        $result = & $scriptPath -ProjectPath (New-TestProject -Dependencies "@{ 'Pester' = @{ version = '6.3.0' } }")
        $result.Valid | Should -BeTrue
        $result.Dependencies[0].Feed | Should -Be 'Unnamed'
        $result.Warnings | Should -HaveCount 1
        $result.Warnings[0] | Should -BeLike 'Pester in BuildDependencies.psd1 names no repository*'
    }

    It 'Should leave a repository the project registers itself alone' {
        $result = & $scriptPath -ProjectPath (New-TestProject -Dependencies "@{ 'Internal.Tools' = @{ version = '1.0.0'; repository = 'CompanyFeed' } }")
        $result.Valid | Should -BeTrue
        $result.Warnings | Should -HaveCount 0
        $result.Dependencies[0].Feed | Should -Be 'Undeclared'
    }

    It 'Should read a bare version, prerelease and skipDependencyCheck' {
        $result = & $scriptPath -ProjectPath (New-TestProject -Dependencies "@{ 'A' = '1.2.3'; 'B' = @{ version = '[1.0.0-prev001, 2.0.0)'; prerelease = 'true'; repository = 'PSGallery'; skipDependencyCheck = `$true } }")
        $result.Dependencies[0].Version | Should -Be '1.2.3'
        $result.Dependencies[1].Prerelease | Should -BeTrue
        $result.Dependencies[1].SkipDependencyCheck | Should -BeTrue
        $result.Dependencies[0].SkipDependencyCheck | Should -BeFalse
    }

    It 'Should work in a project with neither file' {
        $result = & $scriptPath -ProjectPath (New-TestProject)
        $result.Valid | Should -BeTrue
        $result.Dependencies | Should -HaveCount 0
    }
}

Describe 'Get-MFBuildRepository feeds' {
    It 'Should read a feed, with NuGet and priority 30 unless it says otherwise, ahead of MAR and PSGallery' {
        $project = New-TestProject -Repositories "@{ Feeds = @( @{ Name = 'Community'; Uri = 'HTTPS://Feeds.Example.org/powershell/v3/index.json/' } ) }"
        $result = & $scriptPath -ProjectPath $project
        $result.Valid | Should -BeTrue
        $result.File | Should -BeLike '*BuildRepositories.psd1'
        $result.Feeds.Name | Should -Be @('Community','MAR','PSGallery')
        $feed = $result.Feeds[0]
        $feed.Type | Should -Be 'NuGet'
        $feed.Priority | Should -Be 30
        $feed.Kind | Should -Be 'Declared'
        #Lowercase scheme and host, and no trailing slash, so the same feed always reads the same
        $feed.Uri | Should -BeExactly 'https://feeds.example.org/powershell/v3/index.json'
    }

    It 'Should read Type and Priority, and order the feeds by priority' {
        $project = New-TestProject -Repositories "@{ Feeds = @( @{ Name = 'Later'; Uri = 'https://later.example.org'; Priority = 45 }; @{ Name = 'Vetted'; Uri = 'https://registry.example.org'; Type = 'containerregistry'; Priority = 0 } ) }"
        $result = & $scriptPath -ProjectPath $project
        $result.Valid | Should -BeTrue
        $result.Feeds.Name | Should -Be @('Vetted','MAR','Later','PSGallery')
        $result.Feeds[0].Type | Should -BeExactly 'ContainerRegistry'
        $result.Feeds[0].Priority | Should -Be 0
    }

    It 'Should name the feed when <Case>' -ForEach @(
        @{ Case = 'its Uri is not HTTPS'; Feed = "@{ Name = 'Plain'; Uri = 'http://feeds.example.org/v3/index.json' }"; Expected = "Feed 'Plain'*isn't HTTPS" }
        @{ Case = 'its Uri is a folder'; Feed = "@{ Name = 'Folder'; Uri = 'C:\feeds\local' }"; Expected = "Feed 'Folder'*isn't HTTPS" }
        @{ Case = 'its Uri holds a user name and password'; Feed = "@{ Name = 'Token'; Uri = 'https://user:word@feeds.example.org/v3/index.json' }"; Expected = "Feed 'Token'*user name or password*" }
        @{ Case = 'its Uri has a query string'; Feed = "@{ Name = 'Query'; Uri = 'https://feeds.example.org/v3/index.json?key=1' }"; Expected = "Feed 'Query'*query string*" }
        @{ Case = 'its Uri has a fragment'; Feed = "@{ Name = 'Frag'; Uri = 'https://feeds.example.org/v3/index.json#part' }"; Expected = "Feed 'Frag'*fragment*" }
        @{ Case = 'it has no Uri'; Feed = "@{ Name = 'Nowhere' }"; Expected = "Feed 'Nowhere'*needs a Uri*" }
        @{ Case = 'it has no Name'; Feed = "@{ Uri = 'https://feeds.example.org' }"; Expected = 'Feed 1*needs a Name*' }
        @{ Case = 'its Name has a space'; Feed = "@{ Name = 'My Feed'; Uri = 'https://feeds.example.org' }"; Expected = "Feed 'My Feed'*needs a Name*" }
        @{ Case = 'it takes the name PSGallery'; Feed = "@{ Name = 'psgallery'; Uri = 'https://feeds.example.org' }"; Expected = "Feed 'psgallery'*name that is taken*" }
        @{ Case = 'it takes the name MAR'; Feed = "@{ Name = 'MAR'; Uri = 'https://feeds.example.org' }"; Expected = "Feed 'MAR'*name that is taken*" }
        @{ Case = 'it is PSGallery under another name'; Feed = "@{ Name = 'Mirror'; Uri = 'https://www.PowerShellGallery.com/api/v2' }"; Expected = "Feed 'Mirror'*has PSGallery's Uri*" }
        @{ Case = 'it is MAR under another name'; Feed = "@{ Name = 'Microsoft'; Uri = 'https://mcr.microsoft.com' }"; Expected = "Feed 'Microsoft'*has MAR's Uri*" }
        @{ Case = 'its Type is unknown'; Feed = "@{ Name = 'Odd'; Uri = 'https://feeds.example.org'; Type = 'Docker' }"; Expected = "Feed 'Odd'*Type 'Docker'*NuGet or ContainerRegistry" }
        @{ Case = 'its Priority is text'; Feed = "@{ Name = 'Text'; Uri = 'https://feeds.example.org'; Priority = '20' }"; Expected = "Feed 'Text'*Priority '20'*whole number from 0 to 100*" }
        @{ Case = 'its Priority is out of range'; Feed = "@{ Name = 'Far'; Uri = 'https://feeds.example.org'; Priority = 101 }"; Expected = "Feed 'Far'*Priority '101'*" }
        @{ Case = 'it has a Credential, not a Token'; Feed = "@{ Name = 'Private'; Uri = 'https://feeds.example.org'; Credential = 'Stored' }"; Expected = "Feed 'Private'*has a Credential*Token = 'MF_FEED_TOKEN_1'" }
        @{ Case = 'its Token is a sixth slot'; Feed = "@{ Name = 'Sixth'; Uri = 'https://feeds.example.org'; Token = 'MF_FEED_TOKEN_6' }"; Expected = "Feed 'Sixth'*isn't MF_FEED_TOKEN_1 to MF_FEED_TOKEN_5*" }
        @{ Case = 'it is a ContainerRegistry with a Token'; Feed = "@{ Name = 'Registry'; Uri = 'https://registry.example.org'; Type = 'ContainerRegistry'; Token = 'MF_FEED_TOKEN_1' }"; Expected = "Feed 'Registry'*PSResourceGet can't use*Azure*" }
        @{ Case = 'its Expires is not year first'; Feed = "@{ Name = 'Date'; Uri = 'https://feeds.example.org'; Expires = '31/01/2030' }"; Expected = "Feed 'Date'*Expires '31/01/2030'*year first*" }
        @{ Case = 'it has a misspelt key'; Feed = "@{ Name = 'Typo'; Url = 'https://feeds.example.org'; Uri = 'https://feeds.example.org' }"; Expected = "Feed 'Typo'*doesn't read, 'Url'*" }
        @{ Case = 'it is not a hashtable'; Feed = "'https://feeds.example.org'"; Expected = "Feed 1*isn't a hashtable*" }
    ) {
        $result = & $scriptPath -ProjectPath (New-TestProject -Repositories "@{ Feeds = @( $Feed ) }")
        $result.Valid | Should -BeFalse
        $result.Problems | Should -HaveCount 1
        $result.Problems[0] | Should -BeLike $Expected
    }

    It 'Should leave a feed with a problem out of the feeds, so nothing downstream uses it' {
        $result = & $scriptPath -ProjectPath (New-TestProject -Repositories "@{ Feeds = @( @{ Name = 'Plain'; Uri = 'http://feeds.example.org' } ) }")
        $result.Feeds.Name | Should -Be @('MAR','PSGallery')
    }

    It 'Should name a feed declared twice, whatever its case' {
        $result = & $scriptPath -ProjectPath (New-TestProject -Repositories "@{ Feeds = @( @{ Name = 'Vetted'; Uri = 'https://a.example.org' }; @{ Name = 'vetted'; Uri = 'https://b.example.org' } ) }")
        $result.Problems | Should -HaveCount 1
        $result.Problems[0] | Should -BeLike "Feed 'vetted' is in BuildRepositories.psd1 more than once"
        $result.Feeds.Where({ $_.Kind -eq 'Declared' }).Uri | Should -Be 'https://a.example.org'
    }

    It 'Should name a key the file does not read, so a misspelt Policy is never ignored' {
        $result = & $scriptPath -ProjectPath (New-TestProject -Repositories "@{ Polcy = 'Strict' }")
        $result.Valid | Should -BeFalse
        $result.Problems[0] | Should -BeLike "*doesn't read, 'Polcy'*"
    }

    It 'Should report a file that is not data as a problem, not an error' {
        $result = & $scriptPath -ProjectPath (New-TestProject -Repositories "@{ Policy = (Get-Date) }")
        $result.Valid | Should -BeFalse
        $result.Problems[0] | Should -BeLike "BuildRepositories.psd1 can't be read as a data file*"
    }
}

Describe 'Get-MFBuildRepository feed tokens and expiry' {
    BeforeAll{
        #A feed that expires on 2030-01-31, with one module from it, or none
        function Get-ExpiringFeed
        {
            PARAM([string]$Today, [string[]]$Module = 'TeamTools', [string]$Extra = '')
            $dependencies = "@{ $(@($Module | Where-Object { $_ } | ForEach-Object { "'$_' = @{ version = '1.0.0'; repository = 'Team' }" }) -join '; ') }"
            $project = New-TestProject -Dependencies $dependencies -Repositories "@{ $Extra Feeds = @( @{ Name = 'Team'; Uri = 'https://feeds.example.org'; Expires = '2030-01-31' } ) }"
            & $scriptPath -ProjectPath $project -Today $Today
        }
    }

    It 'Should give the name of each feed''s secret, whatever its case, and nothing for a feed without one' {
        $project = New-TestProject -Repositories "@{ Feeds = @( @{ Name = 'Team'; Uri = 'https://feeds.example.org'; Token = 'mf_feed_token_2' }; @{ Name = 'Open'; Uri = 'https://open.example.org' } ) }"
        $result = & $scriptPath -ProjectPath $project
        $result.Valid | Should -BeTrue
        $result.Feeds.Where({ $_.Name -eq 'Team' }).Token | Should -BeExactly 'MF_FEED_TOKEN_2'
        @($result.Feeds.Where({ $_.Name -ne 'Team' }).Token | Where-Object { $_ }) | Should -HaveCount 0
    }

    It 'Should never repeat a Token that is not one of the names, as it may be the token itself' {
        $pasted = 'not' + '-a-real-' + 'token'
        $project = New-TestProject -Repositories "@{ Feeds = @( @{ Name = 'Team'; Uri = 'https://feeds.example.org'; Token = '$pasted' } ) }"
        $result = & $scriptPath -ProjectPath $project
        $result.Problems | Should -HaveCount 1
        $result.Problems[0] | Should -BeLike "Feed 'Team'*the name of the secret, not the token*revoke it*"
        ($result | ConvertTo-Json -Depth 5).Contains($pasted) | Should -BeFalse
    }

    It 'Should say nothing until 30 days before a feed expires' {
        $result = Get-ExpiringFeed -Today '2029-12-31'
        $result.Valid | Should -BeTrue
        $result.Warnings | Should -BeNullOrEmpty
    }

    It 'Should warn <Case>, naming what comes from the feed' -ForEach @(
        @{ Case = '30 days before'; Today = '2030-01-01'; When = 'in 30 days' }
        @{ Case = 'the day before'; Today = '2030-01-30'; When = 'tomorrow' }
        @{ Case = 'on its last day'; Today = '2030-01-31'; When = 'today' }
    ) {
        $result = Get-ExpiringFeed -Today $Today
        $result.Valid | Should -BeTrue
        $result.Warnings | Should -BeLike "Feed 'Team' expires $When, on 2030-01-31. TeamTools still comes from it. *"
    }

    It 'Should be a problem once it has expired, naming every module that still comes from it' {
        $result = Get-ExpiringFeed -Today '2030-02-01' -Module 'TeamTools', 'TeamReports'
        $result.Valid | Should -BeFalse
        $result.Problems | Should -BeLike "Feed 'Team' expired on 2030-01-31, and TeamReports, TeamTools still come from it.*"
    }

    It 'Should only warn once it has expired when nothing comes from it' {
        $result = Get-ExpiringFeed -Today '2030-02-01' -Module @()
        $result.Valid | Should -BeTrue
        $result.Warnings | Should -BeLike "Feed 'Team' expired on 2030-01-31, and nothing comes from it.*remove the feed*"
    }

    It 'Should warn from ExpiryWarningDays before, when the file sets it' {
        (Get-ExpiringFeed -Today '2029-12-31' -Extra 'ExpiryWarningDays = 60;').Warnings | Should -BeLike '*in 31 days*'
        (Get-ExpiringFeed -Today '2030-01-30' -Extra 'ExpiryWarningDays = 0;').Warnings | Should -BeNullOrEmpty
    }

    It 'Should name an ExpiryWarningDays it can not use' {
        (Get-ExpiringFeed -Today '2029-01-01' -Extra "ExpiryWarningDays = 'soon';").Problems | Should -BeLike "ExpiryWarningDays*'soon'*whole number from 0 to 365*"
    }
}

Describe 'Get-MFBuildRepository policies' {
    It 'Should read the policy whatever its case, from a file with no Feeds' {
        $result = & $scriptPath -ProjectPath (New-TestProject -Repositories "@{ Policy = 'semistrict' }")
        $result.Policy | Should -BeExactly 'SemiStrict'
        $result.Problems | Should -HaveCount 0
        $result.Feeds.Name | Should -Be @('MAR','PSGallery')
    }

    It 'Should name an unknown policy, and treat it as the strictest' {
        $result = & $scriptPath -ProjectPath (New-TestProject -Repositories "@{ Policy = 'Loose' }" -Dependencies $galleryOnly)
        $result.Problems[0] | Should -BeLike "Policy in BuildRepositories.psd1 is 'Loose'. It should be Default, SemiStrict or Strict"
        $result.Policy | Should -Be 'Strict'
        ($result.Feeds | Where-Object Name -eq 'PSGallery').UsedFor | Should -Be 'Nothing'
    }

    It 'Should let only the build tools come from PSGallery under SemiStrict' {
        $result = & $scriptPath -ProjectPath (New-TestProject -Repositories $oneFeed.Replace('POLICY','SemiStrict') -Dependencies $galleryOnly)
        ($result.Feeds | Where-Object Name -eq 'PSGallery').UsedFor | Should -Be 'BuildTools'
        $result.Problems | Should -HaveCount 1
        $result.Problems[0] | Should -BeLike 'ImportExcel in BuildDependencies.psd1 comes from PSGallery. Under the SemiStrict policy only the build tools do*'
    }

    It 'Should pass under SemiStrict when everything but the build tools comes from MAR or a declared feed' {
        $dependencies = "@{ 'ModuleForge' = @{ version = '1.6.0'; repository = 'PSGallery' }; 'ImportExcel' = @{ version = '7.8.10'; repository = 'vetted' }; 'Az.Accounts' = @{ version = '5.0.0'; repository = 'MAR' } }"
        $result = & $scriptPath -ProjectPath (New-TestProject -Repositories $oneFeed.Replace('POLICY','SemiStrict') -Dependencies $dependencies)
        $result.Valid | Should -BeTrue
        $result.Dependencies.Feed | Should -Be @('MAR','Declared','PSGallery')
    }

    It 'Should let nothing come from PSGallery under Strict, build tools included' {
        $result = & $scriptPath -ProjectPath (New-TestProject -Repositories $oneFeed.Replace('POLICY','Strict') -Dependencies $galleryOnly)
        ($result.Feeds | Where-Object Name -eq 'PSGallery').UsedFor | Should -Be 'Nothing'
        $result.Problems | Should -HaveCount 3
        ($result.Problems -like 'ModuleForge in BuildDependencies.psd1 comes from PSGallery. Under the Strict policy nothing does*leave it out when the runner already has it') | Should -HaveCount 1
    }

    It 'Should fail an entry with no repository, or one that is not declared, under <Policy>' -ForEach @(
        @{ Policy = 'SemiStrict' }
        @{ Policy = 'Strict' }
    ) {
        $dependencies = "@{ 'Loose' = @{ version = '1.0.0' }; 'Elsewhere' = @{ version = '1.0.0'; repository = 'CompanyFeed' } }"
        $result = & $scriptPath -ProjectPath (New-TestProject -Repositories $oneFeed.Replace('POLICY',$Policy) -Dependencies $dependencies)
        $result.Problems | Should -HaveCount 2
        ($result.Problems -like "Elsewhere in BuildDependencies.psd1 comes from 'CompanyFeed', which BuildRepositories.psd1 doesn't declare*") | Should -HaveCount 1
        ($result.Problems -like "Loose in BuildDependencies.psd1 names no repository. Under the $Policy policy every entry names one*") | Should -HaveCount 1
        $result.Warnings | Should -HaveCount 0
    }
}

Describe 'Get-MFBuildRepository -FailOnProblem' {
    It 'Should fail, naming every problem' {
        $project = New-TestProject -Repositories "@{ Policy = 'Strict'; Feeds = @( @{ Name = 'Plain'; Uri = 'http://feeds.example.org' } ) }" -Dependencies "@{ 'Pester' = @{ version = '6.3.0'; repository = 'PSGallery' } }"
        { & $scriptPath -ProjectPath $project -FailOnProblem } | Should -Throw "The project's repositories break 2 rules:*Feed 'Plain'*Pester in BuildDependencies.psd1 comes from PSGallery*"
    }

    It 'Should return the result when nothing is wrong' {
        (& $scriptPath -ProjectPath (New-TestProject -Dependencies $galleryOnly) -FailOnProblem).Valid | Should -BeTrue
    }
}

Describe 'BuildRepositories.psd1 template' {
    It 'Should be a data file with the Default policy and no feeds, so a new project builds as before' {
        $template = Import-PowerShellDataFile -LiteralPath $templatePath
        $template.Policy | Should -Be 'Default'
        @($template.Feeds) | Should -HaveCount 0
    }

    It 'Should pass its own rules' {
        $project = New-TestProject -Repositories (Get-Content -LiteralPath $templatePath -Raw) -Dependencies $galleryOnly
        $result = & $scriptPath -ProjectPath $project
        $result.Valid | Should -BeTrue
        $result.Warnings | Should -HaveCount 0
    }
}
