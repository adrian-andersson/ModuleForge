[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    #Dependencies by filename anywhere under source/, loaded in this order. Throws if a name is missing or found more than once
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFFolderItems.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    $functionName = 'Get-MFMissingBuildFunction'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A small source folder: two public functions (one with a nested helper), one private, and one ignored by .mfignore
    $testSource = Join-Path $TestDrive 'source'
    $null = New-Item -ItemType Directory -Path (Join-Path $testSource 'functions') -Force
    $null = New-Item -ItemType Directory -Path (Join-Path $testSource 'private') -Force
    @'
function Get-Thing {
    function Format-Inner { 'nested, not exported' }
    Format-Inner
}
'@ | Set-Content (Join-Path $testSource 'functions' 'Get-Thing.ps1')
    'function Set-Thing { }' | Set-Content (Join-Path $testSource 'functions' 'Set-Thing.ps1')
    'function Get-Helper { }' | Set-Content (Join-Path $testSource 'private' 'Get-Helper.ps1')
    'function Get-Ignored { }' | Set-Content (Join-Path $testSource 'functions' 'Get-Ignored.ps1')
    'get-ignored.ps1' | Set-Content (Join-Path $testSource 'functions' '.mfignore')

    #Write a built module containing the named functions
    $writeModule = {
        param([string[]]$Name)
        $path = Join-Path $TestDrive "$(New-Guid).psm1"
        ($Name.ForEach{ "function $_ { }" } -join "`n") | Set-Content -Path $path
        $path
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (get-command $functionName).source | should -BeNullOrEmpty
    }
}

Describe 'Get-MFMissingBuildFunction' {
    It 'Should return nothing when every function is built and every public function is exported' {
        $module = & $writeModule 'Get-Thing','Set-Thing','Get-Helper'
        Get-MFMissingBuildFunction -SourcePath $testSource -ModuleFile $module -FunctionsToExport 'Get-Thing','Set-Thing' | Should -BeNullOrEmpty
    }

    It 'Should look in every file it is given, and report what none of them has' {
        $modules = @((& $writeModule 'Get-Thing'), (& $writeModule 'Set-Thing'))
        $result = Get-MFMissingBuildFunction -SourcePath $testSource -ModuleFile $modules -FunctionsToExport 'Get-Thing','Set-Thing'
        $result.Function | Should -Be 'Get-Helper'
    }

    It 'Should check exported functions in source/public too' {
        $publicSource = Join-Path $TestDrive 'publicSource'
        $null = New-Item -ItemType Directory -Path (Join-Path $publicSource 'public') -Force
        'function Get-Public { }' | Set-Content (Join-Path $publicSource 'public' 'Get-Public.ps1')
        $module = & $writeModule 'Get-Public'
        $result = Get-MFMissingBuildFunction -SourcePath $publicSource -ModuleFile $module -FunctionsToExport @()
        $result.Function | Should -Be 'Get-Public'
        $result.Problem | Should -Be 'Not exported'
        Get-MFMissingBuildFunction -SourcePath $publicSource -ModuleFile $module -FunctionsToExport 'Get-Public' | Should -BeNullOrEmpty
    }

    It 'Should report a public function missing from the module' {
        $module = & $writeModule 'Get-Thing','Get-Helper'
        $result = Get-MFMissingBuildFunction -SourcePath $testSource -ModuleFile $module -FunctionsToExport 'Get-Thing','Set-Thing'
        $result.Function | Should -Be 'Set-Thing'
        $result.File | Should -Be 'Set-Thing.ps1'
        $result.Problem | Should -Be 'Not in the module'
    }

    It 'Should report a private function missing from the module' {
        $module = & $writeModule 'Get-Thing','Set-Thing'
        $result = Get-MFMissingBuildFunction -SourcePath $testSource -ModuleFile $module -FunctionsToExport 'Get-Thing','Set-Thing'
        $result.Function | Should -Be 'Get-Helper'
        $result.Problem | Should -Be 'Not in the module'
    }

    It 'Should report a public function that is built but not exported' {
        $module = & $writeModule 'Get-Thing','Set-Thing','Get-Helper'
        $result = Get-MFMissingBuildFunction -SourcePath $testSource -ModuleFile $module -FunctionsToExport 'Get-Thing'
        $result.Function | Should -Be 'Set-Thing'
        $result.Problem | Should -Be 'Not exported'
    }

    It 'Should not expect private functions to be exported' {
        $module = & $writeModule 'Get-Thing','Set-Thing','Get-Helper'
        (Get-MFMissingBuildFunction -SourcePath $testSource -ModuleFile $module -FunctionsToExport 'Get-Thing','Set-Thing').Function | Should -Not -Contain 'Get-Helper'
    }

    It 'Should not expect functions nested inside other functions, or files the build ignores' {
        $module = & $writeModule 'Get-Thing','Set-Thing','Get-Helper'
        $result = Get-MFMissingBuildFunction -SourcePath $testSource -ModuleFile $module -FunctionsToExport 'Get-Thing','Set-Thing'
        $result.Function | Should -Not -Contain 'Format-Inner'
        $result.Function | Should -Not -Contain 'Get-Ignored'
    }

    It 'Should throw when the built module does not exist' {
        { Get-MFMissingBuildFunction -SourcePath $testSource -ModuleFile (Join-Path $TestDrive 'missing.psm1') } | Should -Throw '*Unable to find the built module*'
    }
}
