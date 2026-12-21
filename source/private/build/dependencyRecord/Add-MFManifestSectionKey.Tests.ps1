[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory, wherever the test is
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'

    $functionName = 'Add-MFManifestSectionKey'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Format-MFManifestBlock.ps1'
        'Format-MFManifestList.ps1'
        'ConvertTo-MFComparableText.ps1'
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }

    $manifestLines = @(
        '@{'
        "    ModuleVersion = '1.2.0'"
        '    PrivateData = @{'
        '        PSData = @{'
        "            Tags = @('one', 'two')"
        '        }'
        '        ModuleForge = @{'
        "            Version = '1.6.0'"
        '            Source = @{'
        "                Commit = 'abc123'"
        '            }'
        '        }'
        '    }'
        '}'
    )
    $manifest = $manifestLines -join "`n"
    $data = [ordered]@{ Dependencies = @([ordered]@{ Name = 'Top'; Direct = $true }); Environment = [ordered]@{ OS = 'Linux' } }
    #A manifest's text, read as data
    $read = {
        param([string]$Text)
        $path = Join-Path $TestDrive "$(New-Guid).psd1"
        Set-Content -LiteralPath $path -Value $Text -NoNewline -Encoding utf8
        Import-PowerShellDataFile -LiteralPath $path
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Add-MFManifestSectionKey' {
    It 'Should add the keys to the section, and keep what the manifest held' {
        $newText = Add-MFManifestSectionKey -ManifestText $manifest -Section 'ModuleForge' -Data $data
        $after = & $read $newText
        $after.PrivateData.ModuleForge.Dependencies[0].Name | Should -Be 'Top'
        $after.PrivateData.ModuleForge.Dependencies[0].Direct | Should -BeExactly $true
        $after.PrivateData.ModuleForge.Environment.OS | Should -Be 'Linux'
        $after.PrivateData.ModuleForge.Version | Should -Be '1.6.0'
        $after.PrivateData.ModuleForge.Source.Commit | Should -Be 'abc123'
        $after.PrivateData.PSData.Tags | Should -Be @('one', 'two')
        $after.ModuleVersion | Should -Be '1.2.0'
    }
    It 'Should only add lines, at the end of the section, at the indent its keys have' {
        $newLines = (Add-MFManifestSectionKey -ManifestText $manifest -Section 'ModuleForge' -Data $data) -split "`n"
        $newLines[0..10] | Should -Be $manifestLines[0..10]
        $newLines[-3..-1] | Should -Be $manifestLines[-3..-1]
        $newLines[11] | Should -BeExactly '            Dependencies = @('
        $newLines[-4] | Should -BeExactly '            }'
    }
    It 'Should keep Windows line endings, and write the new lines with them' {
        $newText = Add-MFManifestSectionKey -ManifestText ($manifestLines -join "`r`n") -Section 'ModuleForge' -Data $data
        $newText | Should -Not -Match "(?<!`r)`n"
        (& $read $newText).PrivateData.ModuleForge.Environment.OS | Should -Be 'Linux'
    }
    It 'Should add to a section written on one line, or with nothing in it: <Section>' -ForEach @(
        @{ Section = "ModuleForge = @{ Version = '1.6.0' }" }
        @{ Section = 'ModuleForge = @{}' }
        @{ Section = "ModuleForge = @{ Version = '1.6.0'`n        }" }
    ) {
        $newText = Add-MFManifestSectionKey -ManifestText "@{`n    PrivateData = @{`n        $Section`n    }`n}" -Section 'ModuleForge' -Data $data
        (& $read $newText).PrivateData.ModuleForge.Dependencies[0].Name | Should -Be 'Top'
    }
    It 'Should add to a section indented with tabs' {
        $newText = Add-MFManifestSectionKey -ManifestText "@{`n`tPrivateData = @{`n`t`tModuleForge = @{`n`t`t`tVersion = '1.6.0'`n`t`t}`n`t}`n}" -Section 'ModuleForge' -Data $data
        $newText | Should -Match "(?m)^`t`t    Dependencies = @\($"
        (& $read $newText).PrivateData.ModuleForge.Version | Should -Be '1.6.0'
    }
    It 'Should leave out a key with no value, as the block writer does' {
        $newText = Add-MFManifestSectionKey -ManifestText $manifest -Section 'ModuleForge' -Data ([ordered]@{ Kept = 'yes'; Empty = ''; Missing = $null; Group = [ordered]@{}; None = @() })
        @((& $read $newText).PrivateData.ModuleForge.Keys | Sort-Object) | Should -Be @('Kept', 'None', 'Source', 'Version')
    }
    It 'Should give nothing when <Case>' -ForEach @(
        @{ Case = 'PrivateData has no such section'; Text = "@{`n    PrivateData = @{`n        PSData = @{}`n    }`n}" }
        @{ Case = 'the manifest has no PrivateData'; Text = "@{`n    ModuleVersion = '1.0.0'`n}" }
        @{ Case = 'the section is a string, not a block'; Text = "@{`n    PrivateData = @{`n        ModuleForge = 'Placeholder'`n    }`n}" }
        @{ Case = 'only a nested block has the name'; Text = "@{`n    PrivateData = @{`n        PSData = @{`n            ModuleForge = @{}`n        }`n    }`n}" }
    ) {
        Add-MFManifestSectionKey -ManifestText $Text -Section 'ModuleForge' -Data $data | Should -BeNullOrEmpty
    }
    It 'Should refuse a section that already has one of the keys, naming it' {
        $once = Add-MFManifestSectionKey -ManifestText $manifest -Section 'ModuleForge' -Data $data
        { Add-MFManifestSectionKey -ManifestText $once -Section 'ModuleForge' -Data $data -Source 'Test.nupkg' } | Should -Throw '*Test.nupkg already has Dependencies, Environment in PrivateData.ModuleForge*'
        { Add-MFManifestSectionKey -ManifestText $manifest -Section 'ModuleForge' -Data ([ordered]@{ Version = '2.0.0' }) } | Should -Throw '*already has Version*'
    }
    It 'Should refuse a manifest that <Case>' -ForEach @(
        @{ Case = 'holds more than data'; Text = "@{`n    ModuleVersion = (Get-Date).Year`n    PrivateData = @{`n        ModuleForge = @{}`n    }`n}"; Message = '*Cannot generate a PowerShell object for a ScriptBlock evaluating dynamic expressions*' }
        @{ Case = 'does not parse'; Text = "@{`n    ModuleVersion = '1.0.0'"; Message = "*can't be read*" }
        @{ Case = 'is not a hashtable'; Text = "'text'"; Message = "*isn't a hashtable*" }
    ) {
        { Add-MFManifestSectionKey -ManifestText $Text -Section 'ModuleForge' -Data $data } | Should -Throw $Message
    }
    It 'Should refuse when there is nothing to add' {
        { Add-MFManifestSectionKey -ManifestText $manifest -Section 'ModuleForge' -Data ([ordered]@{ Empty = '' }) } | Should -Throw '*nothing to add*'
    }
    It 'Should write a value holding quotes as that value, never as a key of its own' {
        $odd = "x'; Injected = 'y"
        $newText = Add-MFManifestSectionKey -ManifestText $manifest -Section 'ModuleForge' -Data ([ordered]@{ Name = $odd; List = @("a', 'b'); Injected = @('c") })
        $section = (& $read $newText).PrivateData.ModuleForge
        $section.Name | Should -BeExactly $odd
        $section.ContainsKey('Injected') | Should -BeFalse
    }
}
