[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll {
    $sourcePath = $PSScriptRoot
    while($sourcePath -and (Split-Path -Path $sourcePath -Leaf) -ne 'source'){ $sourcePath = Split-Path -Path $sourcePath -Parent }
    foreach($name in 'Get-MFTemplateHash.ps1', 'Get-MFTemplateStatus.ps1')
    {
        . (Get-ChildItem -Path $sourcePath -Filter $name -Recurse).FullName
    }

    #A template with an alternative, and an earlier version of each
    $folder = (New-Item -ItemType Directory -Path (Join-Path $TestDrive 'templates')).FullName
    $source = Join-Path $folder 'short.md'
    $alternative = Join-Path $folder 'detailed.md'
    Set-Content -LiteralPath $source -Value 'short, now'
    Set-Content -LiteralPath $alternative -Value 'detailed, now'
    $template = [PSCustomObject]@{ ProjectPath = 'template.md'; Source = $source; Optional = $false; Alternative = [PSCustomObject]@{ Source = $alternative } }

    $file = Join-Path $TestDrive 'template.md'
    $hashOf = { param($Text) Set-Content -LiteralPath $file -Value $Text; Get-MFTemplateHash -Path $file }
    $history = @{
        'template.md' = @{ (& $hashOf 'short, before') = @('1.4.0', '1.5.2') }
        'template.md|alternative' = @{ (& $hashOf 'detailed, before') = @('1.5.0', '1.6.1') }
    }
}

Describe 'Get-MFTemplateStatus' {
    It 'Calls "<Text>" <Status>, <Because>' -ForEach @(
        @{ Text = 'short, now'; Status = 'Current'; Version = $null; Updates = 'short.md'; Because = 'as it is the template' }
        @{ Text = 'detailed, now'; Status = 'Current'; Version = $null; Updates = 'detailed.md'; Because = 'as it is the alternative' }
        @{ Text = 'short, before'; Status = 'Outdated'; Version = '1.5.2'; Updates = 'short.md'; Because = 'naming the last release with it' }
        @{ Text = 'detailed, before'; Status = 'Outdated'; Version = '1.6.1'; Updates = 'detailed.md'; Because = 'and updates it to the alternative it has' }
        @{ Text = 'my own'; Status = 'Customised'; Version = $null; Updates = 'short.md'; Because = 'as no release had it' }
    ) {
        Set-Content -LiteralPath $file -Value $Text
        $result = Get-MFTemplateStatus -Template $template -Path $file -History $history
        $result.Status | Should -Be $Status
        $result.Version | Should -Be $Version
        Split-Path -Path $result.Source -Leaf | Should -Be $Updates
    }

    It 'Calls a file that is not there <Status> when Optional is <Optional>' -ForEach @(
        @{ Optional = $false; Status = 'Missing' }
        @{ Optional = $true; Status = 'NotEnabled' }
    ) {
        $wanted = [PSCustomObject]@{ ProjectPath = 'gone.md'; Source = $source; Optional = $Optional; Alternative = $null }
        $result = Get-MFTemplateStatus -Template $wanted -Path (Join-Path $TestDrive 'gone.md') -History $history
        $result.Status | Should -Be $Status
        $result.Source | Should -Be $source
    }

    It 'Takes a template with no history or alternative' {
        Set-Content -LiteralPath $file -Value 'my own'
        $plain = [PSCustomObject]@{ ProjectPath = 'other.md'; Source = $source; Optional = $false; Alternative = $null }
        (Get-MFTemplateStatus -Template $plain -Path $file -History @{}).Status | Should -Be 'Customised'
    }

    Context 'releaseModule.yml, which has a template for each ReleaseBehaviour' {
        BeforeAll{
            $plain = Join-Path $folder 'releaseModule.yml'
            $signs = Join-Path $folder 'releaseModule.simpleSign.yml.example'
            Set-Content -LiteralPath $plain -Value '# ReleaseBehaviour: NoSign', 'now'
            Set-Content -LiteralPath $signs -Value '# ReleaseBehaviour: SimpleSign', 'now'
            $release = [PSCustomObject]@{ ProjectPath = 'releaseModule.yml'; Source = $plain; Optional = $false; Alternative = $null; Variants = [ordered]@{ NoSign = $plain; SimpleSign = $signs } }
            #Each with an earlier version
            $releaseHistory = @{
                'releaseModule.yml' = @{ (& $hashOf 'plain, before') = @('1.7.0') }
                'releaseModule.yml|SimpleSign' = @{ (& $hashOf 'signs, before') = @('1.7.1') }
            }
        }

        It 'Calls the one for <Has> <Status> when the setting is "<Setting>"' -ForEach @(
            @{ Setting = 'NoSign'; Has = 'NoSign'; Status = 'Current' }
            @{ Setting = 'SimpleSign'; Has = 'SimpleSign'; Status = 'Current' }
            @{ Setting = 'simplesign'; Has = 'SimpleSign'; Status = 'Current' }
            #A project from before the setting, or one a newer ModuleForge named
            @{ Setting = ''; Has = 'NoSign'; Status = 'Current' }
            @{ Setting = 'Later'; Has = 'NoSign'; Status = 'Current' }
            @{ Setting = 'SimpleSign'; Has = 'NoSign'; Status = 'Outdated' }
            @{ Setting = 'NoSign'; Has = 'SimpleSign'; Status = 'Outdated' }
        ) {
            Copy-Item -LiteralPath $release.Variants[$Has] -Destination $file
            $result = Get-MFTemplateStatus -Template $release -Path $file -History $releaseHistory -ReleaseBehaviour $Setting
            $result.Status | Should -Be $Status
            $wanted = if($Setting -eq 'SimpleSign'){ $signs }else{ $plain }
            $result.Source | Should -Be $wanted -Because 'an update writes the one the setting asks for'
            if($Status -eq 'Current'){ $result.Note | Should -BeNullOrEmpty }else{ $result.Note | Should -BeLike "This is the one for $Has, *ReleaseBehaviour is $Setting, so Build and Release stops. Update-MFProjectTemplate replaces it" }
        }

        It 'Knows an earlier version of either, and what replaces it' {
            Set-Content -LiteralPath $file -Value 'signs, before'
            $result = Get-MFTemplateStatus -Template $release -Path $file -History $releaseHistory -ReleaseBehaviour SimpleSign
            $result.Status, $result.Version, $result.Source, $result.Note | Should -Be 'Outdated', '1.7.1', $signs, $null
            Set-Content -LiteralPath $file -Value 'plain, before'
            $result = Get-MFTemplateStatus -Template $release -Path $file -History $releaseHistory -ReleaseBehaviour SimpleSign
            $result.Status, $result.Version, $result.Source | Should -Be 'Outdated', '1.7.0', $signs
            $result.Note | Should -BeLike 'This is the one for NoSign,*'
        }

        It 'Keeps one the project changed, and says so only when it''s for another behaviour' {
            Set-Content -LiteralPath $file -Value '# ReleaseBehaviour: SimpleSign', 'my own'
            $result = Get-MFTemplateStatus -Template $release -Path $file -History $releaseHistory -ReleaseBehaviour SimpleSign
            $result.Status, $result.Source, $result.Note | Should -Be 'Customised', $signs, $null
            $result = Get-MFTemplateStatus -Template $release -Path $file -History $releaseHistory -ReleaseBehaviour NoSign
            $result.Status, $result.Source | Should -Be 'Customised', $plain
            $result.Note | Should -BeLike '*the one for SimpleSign*It has your changes, so it''s kept*'
            #One with no such line is from before the line, so it doesn't sign
            Set-Content -LiteralPath $file -Value 'my own'
            (Get-MFTemplateStatus -Template $release -Path $file -History $releaseHistory -ReleaseBehaviour SimpleSign).Note | Should -BeLike 'This is the one for NoSign,*'
        }
    }
}
