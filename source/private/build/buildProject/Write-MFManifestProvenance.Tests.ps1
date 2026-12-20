[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Write-MFManifestProvenance'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Format-MFManifestBlock.ps1'
    )
    $dependencies.ForEach{ . $_ }

    $placeholder = 'ModuleForgeProvenancePlaceholder'
    $provenance = [ordered]@{
        Version    = '1.6.0-prev013'
        Psd1SHA256 = 'aa11'
        Psm1SHA256 = 'bb22'
        BuildDate  = '2026-12-21T09:00:00+10:00'
        Source     = [ordered]@{ Commit = 'abc123' }
    }
    #A manifest as New-ModuleManifest writes it, with the placeholder in PrivateData
    $newManifest = {
        param($Name, $Newline = "`r`n", $Line = "        ModuleForge = '$placeholder'")
        $path = Join-Path $TestDrive "$Name.psd1"
        $text = @('@{', "    ModuleVersion = '1.0.0'", '    PrivateData = @{', $Line, '        PSData = @{', "            Tags = @('a')", '        }', '    }', '}') -join $Newline
        [IO.File]::WriteAllText($path, $text)
        $path
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Write-MFManifestProvenance' {
    It 'Replaces the placeholder with the provenance, which the manifest then holds' {
        $path = & $newManifest 'crlf'
        Write-MFManifestProvenance -ManifestFile $path -Placeholder $placeholder -Provenance $provenance
        $data = Import-PowerShellDataFile -LiteralPath $path
        $data.PrivateData.ModuleForge.Version | Should -Be '1.6.0-prev013'
        $data.PrivateData.ModuleForge.Source.Commit | Should -Be 'abc123'
        $data.PrivateData.PSData.Tags | Should -Be @('a')
        Get-Content -LiteralPath $path -Raw | Should -Not -BeLike "*$placeholder*"
    }

    It 'Keeps the line endings the manifest has' {
        $path = & $newManifest 'lf' -Newline "`n"
        Write-MFManifestProvenance -ManifestFile $path -Placeholder $placeholder -Provenance $provenance
        (Get-Content -LiteralPath $path -Raw).Contains("`r`n") | Should -BeFalse
    }

    It 'Stops when the manifest has no placeholder' {
        $path = & $newManifest 'missing' -Line "        Other = 'value'"
        { Write-MFManifestProvenance -ManifestFile $path -Placeholder $placeholder -Provenance $provenance } |
            Should -Throw 'Unable to find where to write the ModuleForge build provenance*'
    }
}
