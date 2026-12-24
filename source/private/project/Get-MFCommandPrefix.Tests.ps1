[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name 'Read-MFProjectConfig.ps1'
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Get-MFCommandPrefix'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A project with these exported function files, each name a file in source/<folder>, and these settings
    $newProject = {
        param([string]$Name, [string[]]$Functions, [hashtable]$Config = @{}, [string]$Folder = 'functions')
        $root = Join-Path $TestDrive $Name
        $exported = Join-Path $root "source/$Folder"
        $null = New-Item -ItemType Directory -Path $exported -Force
        foreach($function in $Functions){ Set-Content -LiteralPath (Join-Path $exported "$function.ps1") -Value "function $function {}" }
        ([PSCustomObject](@{ moduleName = $Name } + $Config)) | Export-Clixml (Join-Path $root 'moduleForgeConfig.xml')
        $root
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFCommandPrefix' {
    It 'Should find <Expected> shared by <Functions>' -ForEach @(
        @{ Functions = 'Get-MFProject', 'Set-MFThing', 'New-MFProjectTemplate'; Expected = 'MF' }
        @{ Functions = 'Get-ABCReport', 'Set-ABCOwner'; Expected = 'ABC' }
        @{ Functions = 'Get-ABCReport', 'Set-ABXOwner'; Expected = 'AB' }
        @{ Functions = 'Get-DNSRecord', 'Resolve-DNSName'; Expected = 'DNS' }
        @{ Functions = 'Get-Jnl', 'Open-Jnl', 'Get-JnlEntry', 'Get-JnlEditor', 'Set-JnlConfig'; Expected = 'Jnl' }
        @{ Functions = 'Get-JnlEntry', 'Get-JnlEditor'; Expected = 'Jnl' }
        @{ Functions = 'Get-PsDnsName', 'Resolve-PsDnsName'; Expected = 'PsDns' }
        @{ Functions = 'Get-MFProject', 'Set-MFProject'; Expected = 'MF' }
    ) {
        $prefix = Get-MFCommandPrefix -ModulePath (& $newProject "shared$($Expected)$($Functions.Count)" $Functions)
        $prefix.Shared | Should -BeExactly $Expected
        $prefix.Prefix | Should -BeExactly $Expected
        $prefix.Kind | Should -Be 'Static'
        $prefix.Functions | Should -Be $Functions.Count
        $prefix.Setting | Should -BeNullOrEmpty
    }

    It 'Should find no shared prefix for <Case>' -ForEach @(
        @{ Case = 'nouns without one'; Functions = 'Get-Report', 'Set-Owner' }
        @{ Case = 'one function without one'; Functions = 'Get-MFProject', 'Get-Report' }
        @{ Case = 'different prefixes'; Functions = 'Get-MFProject', 'Get-HWGreeting' }
        @{ Case = 'one capital in common'; Functions = 'Get-MReport', 'Get-MXOwner' }
        @{ Case = 'the same whole noun'; Functions = 'Get-Thing', 'Set-Thing', 'Remove-Thing' }
        @{ Case = 'a shared word longer than a prefix'; Functions = 'Get-ReportItem', 'Set-ReportOwner' }
        @{ Case = 'a start that isn''t a word'; Functions = 'Get-Reports', 'Get-Reporter' }
        @{ Case = 'a single function'; Functions = @('Get-MFProject') }
        @{ Case = 'no functions'; Functions = @() }
    ) {
        $prefix = Get-MFCommandPrefix -ModulePath (& $newProject "none$($Case -replace '\W')" $Functions)
        $prefix.Shared | Should -BeNullOrEmpty
        $prefix.Prefix | Should -BeNullOrEmpty
        $prefix.Kind | Should -BeNullOrEmpty
        $prefix.Functions | Should -Be $Functions.Count
    }

    It 'Should give the DefaultCommandPrefix setting' {
        $prefix = Get-MFCommandPrefix -ModulePath (& $newProject 'setting' @('Get-Report', 'Set-Owner') @{ DefaultCommandPrefix = 'ABC' })
        $prefix.Setting | Should -Be 'ABC'
        $prefix.Shared | Should -BeNullOrEmpty
        $prefix.Prefix | Should -Be 'ABC'
        $prefix.Kind | Should -Be 'Dynamic'
    }

    It 'Should give the functionPrefix setting, before any function has it and over one they share' {
        $prefix = Get-MFCommandPrefix -ModulePath (& $newProject 'functionPrefix' @('Get-OldReport', 'Set-OldOwner') @{ functionPrefix = 'ABC' })
        $prefix.Prefix | Should -BeExactly 'ABC'
        $prefix.Kind | Should -Be 'Static'
        $prefix.Shared | Should -Be 'Old'
        $prefix.Setting | Should -BeNullOrEmpty
    }

    It 'Should read source/public, and leave out tests and skipped files' {
        $root = & $newProject 'public' @('Get-ABCReport', 'Set-ABCOwner') -Folder 'public'
        Set-Content -LiteralPath (Join-Path $root 'source/public/Get-ABCReport.Tests.ps1') -Value '#a test'
        Set-Content -LiteralPath (Join-Path $root 'source/public/Get-Other.skip.ps1') -Value '#skipped'
        $null = New-Item -ItemType Directory -Path (Join-Path $root 'source/public/reports')
        Set-Content -LiteralPath (Join-Path $root 'source/public/reports/Get-ABCSummary.ps1') -Value 'function Get-ABCSummary {}'
        $prefix = Get-MFCommandPrefix -ModulePath $root
        $prefix.Functions | Should -Be 3
        $prefix.Shared | Should -Be 'ABC'
    }

    It 'Should leave private functions out' {
        $root = & $newProject 'private' @('Get-ABCReport', 'Set-ABCOwner')
        $null = New-Item -ItemType Directory -Path (Join-Path $root 'source/private')
        Set-Content -LiteralPath (Join-Path $root 'source/private/Get-Helper.ps1') -Value 'function Get-Helper {}'
        (Get-MFCommandPrefix -ModulePath $root).Shared | Should -Be 'ABC'
    }
}
