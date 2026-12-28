[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    $currentPath = $(Get-Location).path
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path $projectRoot 'source'
    $mockPsScriptRoot = $sourcePath

    $testPath = join-path -path ([System.IO.Path]::GetTempPath()) -childPath "mfTest_scriptScaffoldTest_$(New-Guid)"
    if(!(Test-Path $testPath)){
        New-Item -ItemType Directory -Path $testPath
    }

    Set-Location $testPath

    $scriptsFolder  = Join-Path $testPath 'scripts'
    $pesterScript   = Join-Path $scriptsFolder 'Invoke-MFPester.ps1'

    $fileName     = ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $functionName = 'Add-MFProjectScripts'
    . $fileName
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
    )
    $dependencies.ForEach{ . $_ }

}

Describe 'Check Clean Environment' {
    BeforeAll {
        Write-Warning "PSCommandPath: $PSCommandPath; scriptToLoad: $(($PSCommandPath -replace '\.tests\.ps1$','.ps1'))"
    }
    It 'Should have loaded the script directly, not from the module' {
        ($PSCommandPath -replace '\.tests\.ps1$','.ps1') | Should -be $fileName
        (Get-Command $functionName).source | Should -BeNullOrEmpty
    }
}

Describe 'Add-MFProjectScripts should Copy Files' {
    BeforeAll{
        Add-MFProjectScripts -WarningAction SilentlyContinue
    }
    It 'Should have created the scripts folder' {
        Get-Item $scriptsFolder -Force | Should -Not -BeNullOrEmpty
    }
    It 'Should have created the Invoke-MFPester script' {
        Get-Item $pesterScript | Should -Not -BeNullOrEmpty
        Get-Content $pesterScript | Should -Not -BeNullOrEmpty
    }
    It 'Should have created the Invoke-MFProjectRules script' {
        Join-Path $scriptsFolder 'Invoke-MFProjectRules.ps1' | Should -Exist
    }
    It 'Should have created the Install-MFBuildDependencies script' {
        Join-Path $scriptsFolder 'Install-MFBuildDependencies.ps1' | Should -Exist
    }
    It 'Should have created the Get-MFTestDependency script' {
        Join-Path $scriptsFolder 'Get-MFTestDependency.ps1' | Should -Exist
    }
    It 'Should have added BuildDependencies.psd1 to the project root, not the scripts folder' {
        Join-Path $testPath 'BuildDependencies.psd1' | Should -Exist
        Join-Path $scriptsFolder 'BuildDependencies.psd1' | Should -Not -Exist
    }
    It 'Should leave the ModuleForge pin as the template has it when not run from the module' {
        #Dot-sourced here, so there is no running module to pin to
        (Import-PowerShellDataFile (Join-Path $testPath 'BuildDependencies.psd1')).ModuleForge.version | Should -Be '[1.5.2, 2.0.0)'
    }
}

Describe 'Add-MFProjectScripts pins ModuleForge to the running version' {
    BeforeAll{
        #Run it from inside a throwaway module, as it would be from ModuleForge itself
        $pinPath = Join-Path $TestDrive 'pinProject'
        $null = New-Item -ItemType Directory -Path $pinPath -Force
        $functionText = @($PSCommandPath -replace '\.tests\.ps1$','.ps1') + @($dependencies) | ForEach-Object { Get-Content -LiteralPath $_ -Raw } | Out-String
        $fakeModule = New-Module -Name 'FakeModuleForge' -ScriptBlock ([scriptblock]::Create("$functionText`nExport-ModuleMember -Function Add-MFProjectScripts"))
        $pinVersion = $fakeModule.Version
    }
    It 'Should pin ModuleForge from the running version up to the next major' {
        & $fakeModule { param($root,$path) $mockPsScriptRoot = $root; Add-MFProjectScripts -ModulePath $path -WarningAction SilentlyContinue } $mockPsScriptRoot $pinPath
        $pin = (Import-PowerShellDataFile (Join-Path $pinPath 'BuildDependencies.psd1')).ModuleForge
        $pin.version | Should -Be "[$($pinVersion.Major).$($pinVersion.Minor).$($pinVersion.Build), $($pinVersion.Major + 1).0.0)"
        $pin.repository | Should -Be 'PSGallery'
    }
}

Describe 'Add-MFProjectScripts should NOT copy if files exist' {
    BeforeAll{
        $endOfFileString = "`n#### End of File Change"
        $endOfFileString | Out-File $pesterScript -Append
        Add-MFProjectScripts -WarningAction SilentlyContinue
    }

    It 'Rerunning should not overwrite our end of file message in the Pester script' {
        Get-Item $pesterScript | Should -Not -BeNullOrEmpty
        Get-Content $pesterScript | Should -Not -BeNullOrEmpty
        Get-Content $pesterScript | Should -Contain '#### End of File Change'
    }
}

Describe 'Add-MFProjectScripts should copy if files exist and -Force is used' {
    BeforeAll{
        Add-MFProjectScripts -Force -WarningAction SilentlyContinue
    }

    It 'Rerunning with -Force should remove our end of file message from the Pester script' {
        Get-Item $pesterScript | Should -Not -BeNullOrEmpty
        Get-Content $pesterScript | Should -Not -BeNullOrEmpty
        Get-Content $pesterScript | Should -Not -Contain '#### End of File Change'
    }
}


AfterAll{
    Remove-Variable mockPsScriptRoot -ErrorAction Ignore
    Set-Location $currentPath
    Remove-Item $testPath -Force -Recurse -ProgressAction SilentlyContinue
}

Describe 'Add-MFProjectScripts and the scripts only a workflow runs' {
    BeforeEach{
        $project = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path (Join-Path $project '.github/workflows') -Force
    }

    It 'Should leave them all out of a project with no workflows, which still gets the ones it runs itself' {
        Add-MFProjectScripts -ModulePath $project -WarningAction SilentlyContinue
        @(Get-ChildItem (Join-Path $project 'scripts') -Directory).Count | Should -Be 0
        foreach($name in 'Invoke-MFPester','Get-MFTestDependency','Install-MFBuildDependencies'){ Join-Path $project "scripts/$name.ps1" | Should -Exist }
    }

    It 'Should copy only what each workflow there calls' {
        Copy-Item (Join-Path $sourcePath 'resource/github/workflows/buildandrelease.yml') (Join-Path $project '.github/workflows')
        Add-MFProjectScripts -ModulePath $project -WarningAction SilentlyContinue
        (Get-ChildItem (Join-Path $project 'scripts') -Directory).Name | Should -Be 'release-checks'
        (Get-ChildItem (Join-Path $project 'scripts/release-checks') -File).Name | Should -Be 'Test-MFDependencyRecord.ps1'
    }

    It 'Should copy the ones its platform needs into a project that does' {
        Copy-Item (Join-Path $sourcePath 'resource/github/workflows/simpleSigning.yml.example') (Join-Path $project '.github/workflows/simpleSigning.yml')
        Add-MFProjectScripts -ModulePath $project -WarningAction SilentlyContinue
        Join-Path $project 'scripts/signing/Get-MFSigningRun.ps1' | Should -Exist
        Join-Path $project 'scripts/signing/Get-MFSigningFile.ps1' | Should -Exist
        Join-Path $project 'scripts/signing/Get-MFAzureSigningRun.ps1' | Should -Not -Exist
    }
}
