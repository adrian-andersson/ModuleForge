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
}
