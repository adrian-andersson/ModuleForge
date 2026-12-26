[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Reference paths for loading the dependency function
    $currentPath = $(get-location).path
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    #Dependencies by filename anywhere under source/, loaded in this order. Throws if a name is missing or found more than once
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Add-MFProjectScripts.ps1'
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File (the function lives alongside this test in source/private)
    $fileName = ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $functionName = 'Add-MFFilesAndFolders'
    . $fileName

    #Temp working folder. Use GetTempPath for cross-platform safety (env:TEMP is null on Linux CI)
    $testRoot = join-path -path ([System.IO.Path]::GetTempPath()) -childPath "mfTest_FilesAndFolders_$(New-Guid)"
    new-item -ItemType Directory -Path $testRoot | out-null

    $expectedSubDirs = @('functions','enums','classes','validationClasses','private','bin','resource')
    $expectedFiles = @('.gitignore','.mfignore')

}

AfterAll{
    Remove-Item $testRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (get-command $functionName).source | should -BeNullOrEmpty
    }
}

Describe 'Add-MFFilesAndFolders' {
    BeforeAll{
        Add-MFFilesAndFolders -moduleRoot $testRoot
        $sourceFolder = join-path -path $testRoot -childPath 'source'
    }

    It 'Creates the source folder' {
        Test-Path $sourceFolder | Should -BeTrue
    }

    It 'Creates every expected source subfolder' {
        foreach($dir in $expectedSubDirs){
            Test-Path (join-path -path $sourceFolder -childPath $dir) | Should -BeTrue
        }
    }

    It 'Creates the empty ignore files in each subfolder' {
        foreach($dir in $expectedSubDirs){
            foreach($file in $expectedFiles){
                Test-Path (join-path -path $sourceFolder -childPath $dir -AdditionalChildPath $file) | Should -BeTrue
            }
        }
    }

    It 'Creates source/about/en-US for about topics, with the files that keep it in git' {
        $enUs = join-path -path $sourceFolder -childPath 'about' -AdditionalChildPath 'en-US'
        Test-Path $enUs | Should -BeTrue
        foreach($file in $expectedFiles){ Test-Path (join-path -path $enUs -childPath $file) | Should -BeTrue }
    }

    It 'Does not create a filters subfolder (removed in v1.3.0)' {
        Test-Path (join-path -path $sourceFolder -childPath 'filters') | Should -BeFalse
    }
}

Describe 'Add-MFFilesAndFolders when a folder can''t be made' {
    It 'Names the <Name> folder in the error' -ForEach @(
        @{ Name = 'source'; Folder = @('source') }
        @{ Name = 'functions'; Folder = @('source', 'functions') }
    ) {
        $root = Join-Path $TestDrive ([guid]::NewGuid().Guid)
        $parent = $root
        foreach($part in ($Folder | Select-Object -SkipLast 1)){ $parent = Join-Path $parent $part }
        $expected = Join-Path $parent $Folder[-1]
        #Everything above the folder is there already, so only making this one fails
        $null = New-Item -ItemType Directory -Path $parent -Force
        Mock New-Item { throw 'Access denied' }
        { Add-MFFilesAndFolders -moduleRoot $root } | Should -Throw "Unable to make new directory: $expected. *"
    }
}

Describe 'Add-MFFilesAndFolders is idempotent' {
    It 'Does not throw when run again against an existing structure' {
        #Exercises the "directory is OK" / "file is OK" branches where everything already exists
        $kept = join-path -path $testRoot -childPath 'source' -AdditionalChildPath 'private', '.mfignore'
        Set-Content -LiteralPath $kept -Value 'Keep-Me.ps1'
        Add-MFFilesAndFolders -moduleRoot $testRoot
        Get-Content -LiteralPath $kept | Should -Be 'Keep-Me.ps1'
        Test-Path (join-path -path $testRoot -childPath 'source' -AdditionalChildPath 'about', 'en-US') | Should -BeTrue
    }
}

Describe 'Add-MFFilesAndFolders root .gitignore' {
    BeforeAll{
        $newRoot = {
            param([string[]]$Ignore)
            $path = Join-Path $TestDrive ([guid]::NewGuid().Guid)
            $null = New-Item -ItemType Directory -Path $path
            if($Ignore){ Set-Content -Path (Join-Path $path '.gitignore') -Value $Ignore }
            $path
        }
    }

    It 'Creates one that ignores local builds and coverage' {
        $root = & $newRoot
        Add-MFFilesAndFolders -moduleRoot $root
        $lines = Get-Content (Join-Path $root '.gitignore')
        $lines | Should -Contain '/build/'
        $lines | Should -Contain 'coverage.xml'
    }

    It 'Ignores only the build folder at the root, not a source folder named build' {
        $root = Join-Path ([IO.Path]::GetTempPath()) "mfIgnore-$([guid]::NewGuid().Guid.Substring(0,8))"
        $null = New-Item -ItemType Directory -Path $root
        try{
            git -C $root init -q
            Add-MFFilesAndFolders -moduleRoot $root
            git -C $root check-ignore -q 'build/MyModule/MyModule.psm1'
            $LASTEXITCODE | Should -Be 0 -Because 'the build output is ignored'
            git -C $root check-ignore -q 'source/private/build/Get-Thing.ps1'
            $LASTEXITCODE | Should -Be 1 -Because 'a function in a folder named build is not'
        }finally{
            Remove-Item -LiteralPath $root -Recurse -Force
        }
    }

    It 'Adds only the lines an existing one is missing, keeping what it has' {
        $root = & $newRoot -Ignore '*.log','/build'
        Add-MFFilesAndFolders -moduleRoot $root
        $lines = Get-Content (Join-Path $root '.gitignore')
        $lines[0..1] | Should -Be @('*.log','/build')
        $lines | Should -Not -Contain '/build/'
        $lines | Should -Contain 'coverage.xml'
    }

    It 'Leaves an existing build/ line as it is, as the file is the project''s own' {
        $root = & $newRoot -Ignore 'build/'
        Add-MFFilesAndFolders -moduleRoot $root
        $lines = Get-Content (Join-Path $root '.gitignore')
        $lines[0] | Should -Be 'build/'
        $lines | Should -Not -Contain '/build/'
    }

    It 'Adds nothing when run again' {
        $root = & $newRoot
        Add-MFFilesAndFolders -moduleRoot $root
        $first = Get-Content (Join-Path $root '.gitignore') -Raw
        Add-MFFilesAndFolders -moduleRoot $root
        Get-Content (Join-Path $root '.gitignore') -Raw | Should -Be $first
    }
}

Describe 'Add-MFFilesAndFolders accepts pipeline input' {
    It 'Creates the structure from a piped path' {
        $pipeRoot = join-path -path ([System.IO.Path]::GetTempPath()) -childPath "mfTest_FilesAndFoldersPipe_$(New-Guid)"
        new-item -ItemType Directory -Path $pipeRoot | out-null
        try{
            $pipeRoot | Add-MFFilesAndFolders
            Test-Path (join-path -path $pipeRoot -childPath 'source' -AdditionalChildPath 'functions') | Should -BeTrue
        }finally{
            Remove-Item $pipeRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
