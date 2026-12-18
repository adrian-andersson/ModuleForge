<#
    Build test: checks the published ModuleForge ships every file in source/resource.

    The templates, scripts, rule sets and template history there are what most commands work from, but the unit
    tests read them from source/, so they can't see a file the build leaves out. Only the package can.

    Runs with Module.Build.Tests.ps1, in Build and Release's build-test job, against the package before it's
    released, and in Invoke-MFPreFlight's BuildTest step. To run it locally, see that file's header.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    $resourceFolder = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'source' -AdditionalChildPath 'resource'
    #One test for each folder, and one for the files at the top, so a failure names where to look without a test for every file
    $folders = @(Get-ChildItem -Path $resourceFolder -Directory | ForEach-Object { @{ Name = $_.Name } })
}

BeforeAll{
    $resourceFolder = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'source' -AdditionalChildPath 'resource'
    $imported = Import-Module -Name ModuleForge -Force -PassThru -ErrorAction Stop
    $module = $imported | Where-Object { $_.Name -eq 'ModuleForge' } | Select-Object -First 1
    $shipped = Join-Path -Path $module.ModuleBase -ChildPath 'resource'

    #The resource folder's own ignore files, and any names its .mfignore lists, stay behind by design
    $ignorePath = Join-Path -Path $resourceFolder -ChildPath '.mfignore'
    $leftOut = @('.gitignore', '.mfignore') + @(if(Test-Path -Path $ignorePath){ Get-Content -Path $ignorePath | Where-Object { $_.Trim() } | ForEach-Object { $_.Trim() } })

    #Paths relative to the resource folder, with / on every platform
    function Get-ResourceFile
    {
        param([string]$Root, [string]$Path, [switch]$TopOnly)
        $files = if($TopOnly){ Get-ChildItem -Path $Path -File -Force }else{ Get-ChildItem -Path $Path -File -Recurse -Force }
        @($files | Where-Object { $_.Name -notin $leftOut } | ForEach-Object { [IO.Path]::GetRelativePath($Root, $_.FullName) -replace '\\', '/' } | Sort-Object)
    }
}

Describe 'Published ModuleForge resources' {
    It 'Ships the resource folder' {
        $shipped | Should -Exist
    }

    It 'Ships every file in resource/<Name>' -ForEach $folders {
        $expected = Get-ResourceFile -Root $resourceFolder -Path (Join-Path -Path $resourceFolder -ChildPath $Name)
        $actual = Get-ResourceFile -Root $shipped -Path (Join-Path -Path $shipped -ChildPath $Name)
        @($expected | Where-Object { $_ -notin $actual }) | Should -BeNullOrEmpty -Because "the package should ship everything in source/resource/$Name"
    }

    It 'Ships every file at the top of resource' {
        $expected = Get-ResourceFile -Root $resourceFolder -Path $resourceFolder -TopOnly
        $actual = Get-ResourceFile -Root $shipped -Path $shipped -TopOnly
        @($expected | Where-Object { $_ -notin $actual }) | Should -BeNullOrEmpty -Because 'the package should ship everything at the top of source/resource, such as templateHistory.psd1'
    }
}

Describe 'Published ModuleForge version' {
    It 'Get-MFVersion reports the version its manifest gives, prerelease label included' {
        $prerelease = $module.PrivateData.PSData.Prerelease
        (Get-MFVersion).Version | Should -Be "$($module.Version)$(if($prerelease){ "-$prerelease" })"
    }

    It 'Get-MFVersion reads its features and schemas from the package' {
        $version = Get-MFVersion
        $version.Features | Should -Contain 'TestScope.Affected'
        $version.OutputSchemas.'Get-MFProject' | Should -BeGreaterThan 0
        (Get-MFVersion -Schema Get-MFProject).title | Should -Be 'Get-MFProject -AsJson'
    }

    It 'Get-MFProject checks the CI pin against the version its manifest gives' {
        $prerelease = $module.PrivateData.PSData.Prerelease
        $pinStatus = (Get-MFProject -ModulePath (Split-Path -Path $PSScriptRoot -Parent)).ModuleForgePinStatus
        $pinStatus.Loaded | Should -Be "$($module.Version)$(if($prerelease){ "-$prerelease" })"
        $pinStatus.Status | Should -BeIn 'Passed', 'Warning'
    }
}

AfterAll{
    $imported | Remove-Module -Force -ErrorAction SilentlyContinue
}
