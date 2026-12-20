# NOTE: This lives in the dedicated /tests folder as the script under test is a resource template,
# and neither source/resource nor its tests are discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/Install-MFBuildDependencies.ps1'
    $templatePath = join-path -path $projectRoot -childPath 'source/resource/projectRoot/BuildDependencies.psd1'

    function New-TestProject
    {
        PARAM([string]$Dependencies)
        $root = join-path -path $TestDrive -childPath ([guid]::NewGuid().Guid)
        $null = new-item -Path $root -ItemType Directory -Force
        $null = new-item -Path (join-path $root 'moduleForgeConfig.xml') -ItemType File
        if($Dependencies)
        {
            Set-Content -LiteralPath (join-path $root 'BuildDependencies.psd1') -Value $Dependencies
        }
        $root
    }

    function Set-TestDependencies
    {
        PARAM([string]$Path,[string]$Value)
        $config = [PSCustomObject]@{ moduleName = 'TestModule' }
        if($Value){ $config | Add-Member -NotePropertyName 'testDependencies' -NotePropertyValue $Value }
        $config | Export-Clixml -Path (join-path $Path 'moduleForgeConfig.xml')
    }

    $allFour = @"
@{
    'ModuleForge' = @{ version = '1.4.0'; repository = 'PSGallery' }
    'Pester' = @{ version = '[6.0.0, 7.0.0)'; repository = 'PSGallery' }
    'PSScriptAnalyzer' = @{ version = '[1.25.0, 2.0.0)'; repository = 'PSGallery' }
    'Microsoft.PowerShell.PlatyPS' = @{ version = '[1.0.3, 2.0.0)'; repository = 'PSGallery' }
}
"@

    $pinned = @"
@{
    'Pester' = @{ version = '[6.0.0, 7.0.0)'; repository = 'PSGallery' }
    'ModuleForge' = @{ version = '1.4.0'; repository = 'PSGallery' }
}
"@
}

Describe 'Install-MFBuildDependencies' {
    BeforeEach{
        #Never install anything for real
        Mock Install-PSResource {}
        Mock Install-Module {}
        Mock Get-InstalledPSResource { [PSCustomObject]@{ Name = $Name; Version = [version]'1.0.0'; Prerelease = $null } }
    }

    It 'Should install everything in the file, at the pinned versions' {
        $null = & $scriptPath -ProjectPath (New-TestProject $pinned)
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter {
            $RequiredResource.Count -eq 2 -and $RequiredResource['Pester'].version -eq '[6.0.0, 7.0.0)' -and $RequiredResource['ModuleForge'].version -eq '1.4.0'
        }
    }

    It 'Should install only the modules asked for, matching names case-insensitively' {
        $null = & $scriptPath -ProjectPath (New-TestProject $pinned) -Name 'pester'
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter {
            $RequiredResource -and $RequiredResource.Count -eq 1 -and $RequiredResource.ContainsKey('Pester')
        }
    }

    It 'Should ignore the pinned versions when installing from PSGallery' {
        $null = & $scriptPath -ProjectPath (New-TestProject $pinned) -Source PSGallery
        Should -Invoke Install-PSResource -Times 0 -Exactly -ParameterFilter { $RequiredResource }
        Should -Invoke Install-PSResource -Times 2 -Exactly -ParameterFilter { $Name -and !$Prerelease -and $Repository -eq 'PSGallery' }
    }

    It 'Should allow prereleases when asked' {
        $null = & $scriptPath -ProjectPath (New-TestProject $pinned) -Source PSGalleryPrerelease -Name ModuleForge
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter { $Name -eq 'ModuleForge' -and $Prerelease }
    }

    It 'Should fall back to PSGallery for a module the file does not pin' {
        $null = & $scriptPath -ProjectPath (New-TestProject $pinned) -Name 'Pester','PSScriptAnalyzer' -WarningVariable warned
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter { $RequiredResource -and $RequiredResource.ContainsKey('Pester') }
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter { $Name -eq 'PSScriptAnalyzer' }
        "$warned" | Should -Match 'PSScriptAnalyzer is not pinned'
    }

    It 'Should install the essential modules from PSGallery when there is no file' {
        $null = & $scriptPath -ProjectPath (New-TestProject) -WarningVariable warned
        Should -Invoke Install-PSResource -Times 3 -Exactly -ParameterFilter { $Name -in 'ModuleForge','Pester','PSScriptAnalyzer' }
        "$warned" | Should -Match 'No BuildDependencies.psd1'
    }

    It 'Should report the version each module resolved to' {
        $result = & $scriptPath -ProjectPath (New-TestProject $pinned) -Name Pester
        $result.Name | Should -Be 'Pester'
        $result.Version | Should -Be '1.0.0'
        $result.ModuleVersion | Should -Be '1.0.0'
    }

    It 'Should say where each module came from' {
        $result = & $scriptPath -ProjectPath (New-TestProject $pinned) -Name 'Pester','PSScriptAnalyzer'
        ($result | Where-Object Name -eq 'Pester').Description | Should -Be 'pinned [6.0.0, 7.0.0) in BuildDependencies.psd1'
        ($result | Where-Object Name -eq 'PSScriptAnalyzer').Description | Should -Be 'latest from PSGallery, not pinned in BuildDependencies.psd1'
        (& $scriptPath -ProjectPath (New-TestProject) -Name Pester).Description | Should -Be 'latest from PSGallery, no BuildDependencies.psd1'
        (& $scriptPath -ProjectPath (New-TestProject $pinned) -Name Pester -Source PSGallery).Description | Should -Be 'latest from PSGallery'
        (& $scriptPath -ProjectPath (New-TestProject $pinned) -Name Pester -Source PSGalleryPrerelease).Description | Should -Be 'latest from PSGallery, prereleases included'
    }

    It 'Should resolve a pinned module to the newest copy the pin allows, not the newest installed' {
        $null = & $scriptPath -ProjectPath (New-TestProject $pinned) -Name Pester
        Should -Invoke Get-InstalledPSResource -Times 1 -Exactly -ParameterFilter { $Name -eq 'Pester' -and $Version -eq '[6.0.0, 7.0.0)' }
    }

    It 'Should bootstrap PSResourceGet only when it is missing' {
        $null = & $scriptPath -ProjectPath (New-TestProject $pinned) -Name Pester
        Should -Invoke Install-Module -Times 0 -Exactly
    }

    It 'Should stop when an install fails' {
        Mock Install-PSResource { throw 'feed unavailable' }
        { & $scriptPath -ProjectPath (New-TestProject $pinned) -Name Pester } | Should -Throw '*feed unavailable*'
    }
}

Describe 'Install-MFBuildDependencies when the feed has a brief outage' {
    BeforeAll{
        #What PSResourceGet said when PSGallery had a brief outage
        $badGateway = "Response status code does not indicate success: 502 (Bad Gateway).`nRequest sent: 'https://www.powershellgallery.com/api/v2/FindPackagesById()'"
    }
    BeforeEach{
        Mock Install-Module {}
        Mock Get-InstalledPSResource { [PSCustomObject]@{ Name = $Name; Version = [version]'1.0.0'; Prerelease = $null } }
        Mock Start-Sleep {}
        $script:calls = 0
    }

    It 'Should try a pinned install again after a 502, waiting 10 seconds, and carry on when it works' {
        Mock Install-PSResource { $script:calls++; if($script:calls -eq 1){ throw $badGateway } }
        $result = & $scriptPath -ProjectPath (New-TestProject $pinned) -Name Pester -WarningVariable warned -WarningAction SilentlyContinue
        $result.Version | Should -Be '1.0.0'
        Should -Invoke Install-PSResource -Times 2 -Exactly
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 10 }
        "$warned" | Should -BeLike '*Installing Pester failed, in a way that looks temporary: Response status code does not indicate success: 502 (Bad Gateway).*again in 10 seconds, 1 of 2*'
    }

    It 'Should try an install from PSGallery again too' {
        Mock Install-PSResource { $script:calls++; if($script:calls -eq 1){ throw 'The operation has timed out.' } }
        $null = & $scriptPath -ProjectPath (New-TestProject $pinned) -Name Pester -Source PSGallery -WarningAction SilentlyContinue
        Should -Invoke Install-PSResource -Times 2 -Exactly -ParameterFilter { $Name -eq 'Pester' }
    }

    It 'Should give up after three tries, 10 then 20 seconds apart, with the feed''s error' {
        Mock Install-PSResource { $script:calls++; throw $badGateway }
        { & $scriptPath -ProjectPath (New-TestProject $pinned) -Name Pester -WarningAction SilentlyContinue } | Should -Throw '*502 (Bad Gateway)*'
        Should -Invoke Install-PSResource -Times 3 -Exactly
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 10 }
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 20 }
    }

    It 'Should not try again for an error that isn''t temporary, such as a pin no version matches' {
        Mock Install-PSResource { throw 'Package(s) Pester could not be installed from repository PSGallery.' }
        { & $scriptPath -ProjectPath (New-TestProject $pinned) -Name Pester } | Should -Throw '*could not be installed*'
        Should -Invoke Install-PSResource -Times 1 -Exactly
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }

    It 'Should still give the prerelease range hint when it gives up' {
        Mock Install-PSResource { throw 'Package(s) ModuleForge could not be installed from repository PSGallery.' }
        $project = New-TestProject "@{ 'ModuleForge' = @{ version = '[1.5.0-prev005, 2.0.0)'; repository = 'PSGallery' } }"
        { & $scriptPath -ProjectPath $project -Name ModuleForge } | Should -Throw '*prerelease = ''true''*'
    }
}

Describe 'Install-MFBuildDependencies -ForTests' {
    BeforeEach{
        Mock Install-PSResource {}
        Mock Install-Module {}
        Mock Get-InstalledPSResource { [PSCustomObject]@{ Name = $Name; Version = [version]'1.0.0'; Prerelease = $null } }
    }

    It 'Should install nothing when testDependencies is None' {
        $project = New-TestProject $allFour
        Set-TestDependencies -Path $project -Value 'None'
        $result = & $scriptPath -ProjectPath $project -ForTests -InformationAction SilentlyContinue
        Should -Invoke Install-PSResource -Times 0 -Exactly
        #It still reports what the runner has, so the workflow can import it by exact version
        $result.Name | Should -Be @('Pester','PSScriptAnalyzer')
        $result.Source | Should -Be @('Runner','Runner')
        $result[0].Description | Should -Be "the runner's own copy, as testDependencies is None"
    }

    It 'Should install only Pester and PSScriptAnalyzer, pinned, when testDependencies is PesterAndScriptAnalyzer' {
        $project = New-TestProject $allFour
        Set-TestDependencies -Path $project -Value 'PesterAndScriptAnalyzer'
        $null = & $scriptPath -ProjectPath $project -ForTests
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter {
            $RequiredResource -and $RequiredResource.Count -eq 2 -and $RequiredResource.ContainsKey('Pester') -and $RequiredResource.ContainsKey('PSScriptAnalyzer')
        }
    }

    It 'Should default to Pester and PSScriptAnalyzer when the setting is missing' {
        $project = New-TestProject $allFour
        Set-TestDependencies -Path $project
        $null = & $scriptPath -ProjectPath $project -ForTests
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter {
            $RequiredResource -and $RequiredResource.Count -eq 2 -and $RequiredResource.ContainsKey('Pester') -and $RequiredResource.ContainsKey('PSScriptAnalyzer')
        }
    }

    It 'Should install everything except ModuleForge when testDependencies is All' {
        $project = New-TestProject $allFour
        Set-TestDependencies -Path $project -Value 'All'
        $null = & $scriptPath -ProjectPath $project -ForTests
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter {
            $RequiredResource -and $RequiredResource.Count -eq 3 -and !$RequiredResource.ContainsKey('ModuleForge') -and $RequiredResource.ContainsKey('Microsoft.PowerShell.PlatyPS')
        }
        Should -Invoke Install-PSResource -Times 0 -Exactly -ParameterFilter { $Name -eq 'ModuleForge' }
    }

    It 'Should still install Pester and PSScriptAnalyzer for All when the file does not pin them' {
        $project = New-TestProject "@{ 'Az.Accounts' = @{ version = '[5.0.0, 6.0.0)'; repository = 'PSGallery' } }"
        Set-TestDependencies -Path $project -Value 'All'
        $null = & $scriptPath -ProjectPath $project -ForTests -WarningVariable warned
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter {
            $RequiredResource -and $RequiredResource.Count -eq 1 -and $RequiredResource.ContainsKey('Az.Accounts')
        }
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter { $Name -eq 'Pester' }
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter { $Name -eq 'PSScriptAnalyzer' }
        "$warned" | Should -Match 'Pester is not pinned'
    }

    It 'Should throw for an unknown testDependencies value' {
        $project = New-TestProject $allFour
        Set-TestDependencies -Path $project -Value 'Everything'
        { & $scriptPath -ProjectPath $project -ForTests } | Should -Throw '*Unknown testDependencies value*'
    }

    It 'Should not take -Name and -ForTests together' {
        { & $scriptPath -ProjectPath (New-TestProject $allFour) -ForTests -Name Pester } | Should -Throw '*can not be used together*'
    }
}

Describe 'Install-MFBuildDependencies -ForBuildTest' {
    BeforeEach{
        Mock Install-PSResource {}
        Mock Install-Module {}
        Mock Get-InstalledPSResource { [PSCustomObject]@{ Name = $Name; Version = [version]'1.0.0'; Prerelease = $null } }
    }

    It 'Should install everything except ModuleForge when testDependencies is <Setting>, as the built module needs its dependencies' -ForEach @(
        @{ Setting = 'None' }
        @{ Setting = 'PesterAndScriptAnalyzer' }
        @{ Setting = $null }
    ) {
        $project = New-TestProject $allFour
        Set-TestDependencies -Path $project -Value $Setting
        $null = & $scriptPath -ProjectPath $project -ForBuildTest
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter {
            $RequiredResource -and $RequiredResource.Count -eq 3 -and !$RequiredResource.ContainsKey('ModuleForge') -and $RequiredResource.ContainsKey('Microsoft.PowerShell.PlatyPS')
        }
        Should -Invoke Install-PSResource -Times 0 -Exactly -ParameterFilter { $Name -eq 'ModuleForge' }
    }

    It 'Should not take -<Other> with -ForBuildTest' -ForEach @(
        @{ Other = 'Name'; Splat = @{ Name = 'Pester' } }
        @{ Other = 'ForTests'; Splat = @{ ForTests = $true } }
    ) {
        { & $scriptPath -ProjectPath (New-TestProject $allFour) -ForBuildTest @Splat } | Should -Throw '*-ForBuildTest can not be used with*'
    }
}

Describe 'BuildDependencies.psd1 template' {
    BeforeAll{
        $template = Import-PowerShellDataFile -LiteralPath $templatePath
    }
    It 'Should be a valid data file' {
        $template | Should -BeOfType [hashtable]
    }
    It 'Should pin <_> to a version range on PSGallery' -ForEach @('ModuleForge','Pester','PSScriptAnalyzer') {
        $template[$_].version | Should -Match '^\[.+\)$'
        $template[$_].repository | Should -Be 'PSGallery'
    }
    It 'Should not list PSResourceGet, which installs everything else' {
        $template.ContainsKey('Microsoft.PowerShell.PSResourceGet') | Should -BeFalse
    }
    It 'Should not list PlatyPS, which Add-MFProjectWorkflow pins when it turns on DocsUpdate, the only workflow that needs it' {
        $template.ContainsKey('Microsoft.PowerShell.PlatyPS') | Should -BeFalse
    }
}
