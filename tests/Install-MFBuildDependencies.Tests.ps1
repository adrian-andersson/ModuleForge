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
        Mock Get-PSResourceRepository { [PSCustomObject]@{ Name = 'PSGallery'; Uri = [uri]'https://www.powershellgallery.com/api/v2' } }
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
        Mock Get-PSResourceRepository { [PSCustomObject]@{ Name = 'PSGallery'; Uri = [uri]'https://www.powershellgallery.com/api/v2' } }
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
        Mock Get-PSResourceRepository { [PSCustomObject]@{ Name = 'PSGallery'; Uri = [uri]'https://www.powershellgallery.com/api/v2' } }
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
        Mock Get-PSResourceRepository { [PSCustomObject]@{ Name = 'PSGallery'; Uri = [uri]'https://www.powershellgallery.com/api/v2' } }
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

Describe 'Install-MFBuildDependencies -Bootstrap' {
    BeforeEach{
        Mock Install-PSResource {}
        Mock Install-Module {}
        Mock Get-InstalledPSResource { [PSCustomObject]@{ Name = $Name; Version = [version]'1.0.0'; Prerelease = $null } }
        Mock Get-PSResourceRepository { [PSCustomObject]@{ Name = 'PSGallery'; Uri = [uri]'https://www.powershellgallery.com/api/v2' } }
        Mock Register-PSResourceRepository {}
        Mock Unregister-PSResourceRepository {}
    }

    It 'Should install only the build tools the file lists, at their pins, leaving what the module depends on' {
        $project = New-TestProject "@{ 'ModuleForge' = @{ version = '1.6.0'; repository = 'PSGallery' }; 'Pester' = @{ version = '6.3.0'; repository = 'PSGallery' }; 'PSScriptAnalyzer' = @{ version = '1.25.0'; repository = 'PSGallery' }; 'Microsoft.PowerShell.PlatyPS' = @{ version = '1.0.3'; repository = 'PSGallery' }; 'ImportExcel' = @{ version = '7.8.10'; repository = 'PSGallery' } }"
        $result = & $scriptPath -ProjectPath $project -Bootstrap -OnRunner $false
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter { $RequiredResource.Count -eq 4 -and !$RequiredResource.ContainsKey('ImportExcel') }
        $result.Name | Should -Be @('Microsoft.PowerShell.PlatyPS','ModuleForge','Pester','PSScriptAnalyzer')
    }

    It 'Should still install ModuleForge, Pester and PSScriptAnalyzer when the file leaves one out' {
        $null = & $scriptPath -ProjectPath (New-TestProject $pinned) -Bootstrap -OnRunner $false -WarningVariable warned -WarningAction SilentlyContinue
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter { $RequiredResource -and $RequiredResource.Count -eq 2 }
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter { $Name -eq 'PSScriptAnalyzer' -and $Repository -eq 'PSGallery' }
        "$warned" | Should -Match 'PSScriptAnalyzer is not pinned'
    }

    It 'Should install only the tools named' {
        $null = & $scriptPath -ProjectPath (New-TestProject $allFour) -Bootstrap -Name Pester -OnRunner $false
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter { $RequiredResource.Count -eq 1 -and $RequiredResource.ContainsKey('Pester') }
    }

    It 'Should not take a module that is not a build tool' {
        { & $scriptPath -ProjectPath (New-TestProject $allFour) -Bootstrap -Name ImportExcel -OnRunner $false } | Should -Throw "*-Bootstrap installs build tools only, and ImportExcel isn't one*"
    }

    It 'Should not take -<Other> with -Bootstrap' -ForEach @(
        @{ Other = 'ForTests'; Splat = @{ ForTests = $true } }
        @{ Other = 'ForBuildTest'; Splat = @{ ForBuildTest = $true } }
    ) {
        { & $scriptPath -ProjectPath (New-TestProject $allFour) -Bootstrap @Splat } | Should -Throw '*-Bootstrap can not be used with*'
    }

    It 'Should change no repository under the Default policy, on a runner or off it' {
        $null = & $scriptPath -ProjectPath (New-TestProject $allFour) -Bootstrap -OnRunner $true
        Should -Invoke Register-PSResourceRepository -Times 0 -Exactly
        Should -Invoke Unregister-PSResourceRepository -Times 0 -Exactly
    }
}

Describe 'Install-MFBuildDependencies and the repository policy' {
    BeforeAll{
        function New-PolicyProject
        {
            PARAM([string]$Policy,[string]$Dependencies,[string]$Feeds = "@{ Name = 'Vetted'; Uri = 'https://registry.example.org'; Type = 'ContainerRegistry'; Priority = 20 }")
            $root = New-TestProject $Dependencies
            Set-Content -LiteralPath (join-path $root 'BuildRepositories.psd1') -Value "@{ Policy = '$Policy'; Feeds = @( $Feeds ) }"
            $root
        }
        $tools = "'ModuleForge' = @{ version = '1.6.0'; repository = 'PSGallery' }; 'Pester' = @{ version = '6.3.0'; repository = 'PSGallery' }; 'PSScriptAnalyzer' = @{ version = '1.25.0'; repository = 'PSGallery' }"
        $gallery = [PSCustomObject]@{ Name = 'PSGallery'; Uri = [uri]'https://www.powershellgallery.com/api/v2' }
        #Captured before any mock, as a mock of Get-Module with no default fails every other call, and one that calls Get-Module calls itself
        $realGetModule = Get-Command -Name Get-Module -CommandType Cmdlet
    }
    AfterAll{
        $env:MFTestOrder = $null
    }
    BeforeEach{
        Mock Install-PSResource {}
        Mock Install-Module {}
        Mock Get-InstalledPSResource { [PSCustomObject]@{ Name = $Name; Version = [version]'1.0.0'; Prerelease = $null } }
        Mock Get-PSResourceRepository { $gallery }
        Mock Register-PSResourceRepository {}
        Mock Unregister-PSResourceRepository {}
    }

    It 'Should stop before installing anything when the files break the policy, naming what does' {
        $project = New-PolicyProject -Policy 'SemiStrict' -Dependencies "@{ $tools; 'ImportExcel' = @{ version = '7.8.10'; repository = 'PSGallery' } }"
        { & $scriptPath -ProjectPath $project -OnRunner $false } | Should -Throw '*ImportExcel in BuildDependencies.psd1 comes from PSGallery*'
        Should -Invoke Install-PSResource -Times 0 -Exactly
    }

    It 'Should register the declared feeds and MAR on a runner, install the tools, then unregister PSGallery, under SemiStrict' {
        $env:MFTestOrder = $null
        Mock Register-PSResourceRepository { $env:MFTestOrder += "register $Name;" }
        Mock Install-PSResource { $env:MFTestOrder += 'install;' }
        Mock Unregister-PSResourceRepository { $env:MFTestOrder += "unregister $Name;" }
        $project = New-PolicyProject -Policy 'SemiStrict' -Dependencies "@{ $tools; 'ImportExcel' = @{ version = '7.8.10'; repository = 'Vetted' } }"
        $null = & $scriptPath -ProjectPath $project -Bootstrap -OnRunner $true -InformationAction SilentlyContinue
        $env:MFTestOrder | Should -Be 'register Vetted;register MAR;install;unregister PSGallery;'
        Should -Invoke Register-PSResourceRepository -Times 1 -Exactly -ParameterFilter { $Name -eq 'Vetted' -and "$Uri" -eq 'https://registry.example.org' -and $Priority -eq 20 -and "$ApiVersion" -eq 'ContainerRegistry' -and !$Trusted }
        Should -Invoke Register-PSResourceRepository -Times 1 -Exactly -ParameterFilter { $Name -eq 'MAR' -and "$Uri" -eq 'https://mcr.microsoft.com' -and $Priority -eq 40 -and $Trusted }
    }

    It 'Should unregister PSGallery before installing anything under Strict, and take an unlisted build tool from the runner' {
        $env:MFTestOrder = $null
        Mock Install-PSResource { $env:MFTestOrder += 'install;' }
        Mock Unregister-PSResourceRepository { $env:MFTestOrder += "unregister $Name;" }
        Mock Get-Module { & $realGetModule @PesterBoundParameters }
        Mock Get-Module { [PSCustomObject]@{ Name = $Name; Version = [version]'6.3.0'; PrivateData = @{ PSData = @{} } } } -ParameterFilter { $ListAvailable -and $Name -in 'Pester','PSScriptAnalyzer' }
        $project = New-PolicyProject -Policy 'Strict' -Dependencies "@{ 'ModuleForge' = @{ version = '1.6.0'; repository = 'Vetted' } }"
        $result = & $scriptPath -ProjectPath $project -Bootstrap -OnRunner $true -InformationAction SilentlyContinue
        $env:MFTestOrder | Should -Be 'unregister PSGallery;install;'
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter { $RequiredResource.Count -eq 1 -and $RequiredResource['ModuleForge'].repository -eq 'Vetted' }
        Should -Invoke Install-PSResource -Times 0 -Exactly -ParameterFilter { $Repository -eq 'PSGallery' }
        $pester = $result | Where-Object Name -eq 'Pester'
        $pester.Source | Should -Be 'Runner'
        $pester.Version | Should -Be '6.3.0'
        $pester.Description | Should -BeLike "the runner's own copy, as the repository policy is Strict*"
    }

    It 'Should fail under Strict when an unlisted build tool is not on the runner' {
        Mock Get-Module { & $realGetModule @PesterBoundParameters }
        Mock Get-Module {} -ParameterFilter { $ListAvailable -and $Name -in 'Pester','PSScriptAnalyzer' }
        $project = New-PolicyProject -Policy 'Strict' -Dependencies "@{ 'ModuleForge' = @{ version = '1.6.0'; repository = 'Vetted' } }"
        { & $scriptPath -ProjectPath $project -Bootstrap -OnRunner $true -InformationAction SilentlyContinue } | Should -Throw "*isn't on the runner*Under the Strict policy nothing comes from PSGallery*"
    }

    It 'Should not fall back to PSGallery for <Module> under <Policy>' -ForEach @(
        @{ Policy = 'SemiStrict'; Module = 'ImportExcel'; Expected = "*ImportExcel is not pinned*under the SemiStrict policy it can't come from PSGallery*" }
        @{ Policy = 'Strict'; Module = 'ImportExcel'; Expected = "*ImportExcel is not pinned*under the Strict policy it can't come from PSGallery*" }
    ) {
        $project = New-PolicyProject -Policy $Policy -Dependencies "@{ 'ModuleForge' = @{ version = '1.6.0'; repository = 'Vetted' } }"
        { & $scriptPath -ProjectPath $project -Name $Module -OnRunner $false } | Should -Throw $Expected
        Should -Invoke Install-PSResource -Times 0 -Exactly
    }

    It 'Should still fall back to PSGallery for a build tool under SemiStrict, with a warning' {
        $project = New-PolicyProject -Policy 'SemiStrict' -Dependencies "@{ 'ModuleForge' = @{ version = '1.6.0'; repository = 'PSGallery' } }"
        $null = & $scriptPath -ProjectPath $project -Name Pester -OnRunner $false -WarningVariable warned -WarningAction SilentlyContinue
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter { $Name -eq 'Pester' -and $Repository -eq 'PSGallery' }
        "$warned" | Should -Match 'Pester is not pinned'
    }

    It 'Should refuse -Source <Source> for <Module> under <Policy>' -ForEach @(
        @{ Policy = 'Strict'; Source = 'PSGallery'; Module = 'ModuleForge' }
        @{ Policy = 'SemiStrict'; Source = 'PSGalleryPrerelease'; Module = 'ImportExcel' }
    ) {
        $project = New-PolicyProject -Policy $Policy -Dependencies "@{ 'ModuleForge' = @{ version = '1.6.0'; repository = 'Vetted' }; 'ImportExcel' = @{ version = '7.8.10'; repository = 'Vetted' } }"
        { & $scriptPath -ProjectPath $project -Source $Source -Name $Module -OnRunner $false } | Should -Throw "*-Source $Source takes $Module from PSGallery, which the $Policy policy doesn't allow*"
    }

    It 'Should use a build tool pinned to PSGallery as it is installed, once the bootstrap has unregistered PSGallery' {
        Mock Get-PSResourceRepository { [PSCustomObject]@{ Name = 'Vetted'; Uri = [uri]'https://registry.example.org' } }
        $project = New-PolicyProject -Policy 'SemiStrict' -Dependencies "@{ $tools; 'ImportExcel' = @{ version = '7.8.10'; repository = 'Vetted' } }"
        $result = & $scriptPath -ProjectPath $project -ForBuildTest -OnRunner $true
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter { $RequiredResource.Count -eq 1 -and $RequiredResource.ContainsKey('ImportExcel') }
        ($result | Where-Object Name -eq 'Pester').Description | Should -Be 'pinned 6.3.0 in BuildDependencies.psd1'
    }

    It 'Should say to bootstrap first when PSGallery is gone and a build tool pinned to it is not installed' {
        Mock Get-PSResourceRepository { [PSCustomObject]@{ Name = 'Vetted'; Uri = [uri]'https://registry.example.org' } }
        Mock Get-InstalledPSResource {}
        $project = New-PolicyProject -Policy 'SemiStrict' -Dependencies "@{ $tools }"
        { & $scriptPath -ProjectPath $project -Name Pester -OnRunner $true } | Should -Throw "*Pester comes from PSGallery, which isn't registered*-Bootstrap first*"
    }

    It 'Should register nothing, and unregister nothing, off a runner' {
        $project = New-PolicyProject -Policy 'SemiStrict' -Dependencies "@{ $tools; 'ImportExcel' = @{ version = '7.8.10'; repository = 'Vetted' } }"
        $null = & $scriptPath -ProjectPath $project -Bootstrap -OnRunner $false
        Should -Invoke Register-PSResourceRepository -Times 0 -Exactly
        Should -Invoke Unregister-PSResourceRepository -Times 0 -Exactly
    }

    It 'Should stop when a declared feed is already registered at another address, rather than overwrite it' {
        Mock Get-PSResourceRepository { $gallery; [PSCustomObject]@{ Name = 'Vetted'; Uri = [uri]'https://elsewhere.example.org' } }
        $project = New-PolicyProject -Policy 'Default' -Dependencies "@{ $tools }"
        { & $scriptPath -ProjectPath $project -Bootstrap -OnRunner $true } | Should -Throw '*The feed Vetted is already registered, at https://elsewhere.example.org, not the https://registry.example.org*'
        Should -Invoke Register-PSResourceRepository -Times 0 -Exactly
    }

    It 'Should leave a declared feed already registered at the same address alone' {
        Mock Get-PSResourceRepository { $gallery; [PSCustomObject]@{ Name = 'Vetted'; Uri = [uri]'https://Registry.example.org/' } }
        $project = New-PolicyProject -Policy 'Default' -Dependencies "@{ $tools }"
        $null = & $scriptPath -ProjectPath $project -Bootstrap -OnRunner $true
        Should -Invoke Register-PSResourceRepository -Times 0 -Exactly
    }

    It 'Should <Outcome> when the repository registered as PSGallery is another feed, under <Policy>' -ForEach @(
        @{ Policy = 'Default'; Outcome = 'warn' }
        @{ Policy = 'SemiStrict'; Outcome = 'stop' }
    ) {
        Mock Get-PSResourceRepository { [PSCustomObject]@{ Name = 'PSGallery'; Uri = [uri]'https://mirror.example.org/api/v2' } }
        $project = New-PolicyProject -Policy $Policy -Dependencies "@{ $tools }"
        $run = { & $scriptPath -ProjectPath $project -Bootstrap -OnRunner $false -WarningVariable warned -WarningAction SilentlyContinue; $script:warnedText = "$warned" }
        $expected = '*The repository registered as PSGallery is at https://mirror.example.org/api/v2, not https://www.powershellgallery.com/api/v2*'
        if($Outcome -eq 'warn')
        {
            $null = & $run
            $script:warnedText | Should -BeLike $expected
            Should -Invoke Install-PSResource -Times 1 -Exactly
        }else{
            $run | Should -Throw $expected
            Should -Invoke Install-PSResource -Times 0 -Exactly
        }
    }

    It 'Should stop when the project has a BuildRepositories.psd1 and no script to read it with' {
        $project = New-PolicyProject -Policy 'Strict' -Dependencies "@{ $tools }"
        $scripts = join-path $project 'scripts'
        $null = new-item -Path $scripts -ItemType Directory
        Copy-Item -LiteralPath $scriptPath -Destination $scripts
        { & (join-path $scripts 'Install-MFBuildDependencies.ps1') -OnRunner $false } | Should -Throw '*has a BuildRepositories.psd1, but no scripts/Get-MFBuildRepository.ps1*'
    }
}