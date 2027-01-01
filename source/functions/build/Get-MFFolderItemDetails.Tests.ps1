[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Reference Current Path
    $currentPath = $(get-location).path
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    $mockPsScriptRoot = $sourcePath

    #Dependencies by filename anywhere under source/, loaded in this order. Throws if a name is missing or found more than once
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFFolderItems.ps1'
        'Get-MFTypeFileOrder.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

}

Describe 'Get-MFFolderItemDetails' {

    BeforeAll {
        $folderItemDetails = Get-MFFolderItemDetails -path $sourcePath
    }

    It 'Should have returned more than 10 of items' {
        $folderItemDetails.Count | Should -BeGreaterThan 10
    }
    It 'Should have function and private groups' {
        $folderItemDetails.group | Should -Contain 'functions'
        $folderItemDetails.group | Should -Contain 'private'
    }
    It 'Should have the correct function names' {
        $folderItemDetails.FunctionDetails.functionName | Should -contain 'Add-MFRepositoryXmlData'
        $folderItemDetails.FunctionDetails.functionName | Should -contain 'Build-MFProject'
        $folderItemDetails.FunctionDetails.functionName | Should -contain 'Get-MFDependencyTree'
        $folderItemDetails.FunctionDetails.functionName | Should -contain 'Get-MFFolderItemDetails'
        $folderItemDetails.FunctionDetails.functionName | Should -contain 'Get-MFFolderItems'
        $folderItemDetails.FunctionDetails.functionName | Should -contain 'Get-MFNextSemver'
        $folderItemDetails.FunctionDetails.functionName | Should -contain 'New-MFProject'
        $folderItemDetails.FunctionDetails.functionName | Should -contain 'Register-MFLocalPsResourceRepository'
        $folderItemDetails.FunctionDetails.functionName | Should -contain 'Remove-MFLocalPsResourceRepository'
        $folderItemDetails.FunctionDetails.functionName | Should -contain 'Update-MFProject'
        $folderItemDetails.FunctionDetails.functionName | Should -contain 'Add-MFFilesAndFolders'
    }
    It 'Should return appropriate dependencies' {
        $folderItemDetails.where{$_.name -eq 'Get-MFFolderItemDetails.ps1'}.Dependencies.Reference | Should -Be 'Get-MFFolderItems', 'Get-MFTypeFileOrder'
    }

}

Describe 'Get-MFFolderItemDetails scriptblock - function analysis' {
    BeforeAll {
        $sbPath = Join-Path $sourcePath 'resource' 'scriptBlocks' 'Get-MFFolderItemDetails.scriptblock.ps1'
        [scriptblock]$sb = [scriptblock]::Create((Get-Content $sbPath -Raw))

        $testRoot = Join-Path ([System.IO.Path]::GetTempPath()) "MFSbTest_$([System.IO.Path]::GetRandomFileName())"
        $testFunctionsDir = Join-Path $testRoot 'source' 'functions'
        New-Item -ItemType Directory -Path $testFunctionsDir -Force | Out-Null

        @'
function Do-Something {
    param([string]$InputValue)
    process { return $InputValue }
}
'@ | Set-Content (Join-Path $testFunctionsDir 'Do-Something.ps1')

        @'
function Do-Other {
    param([string]$InputValue)
    process { return Do-Something $InputValue }
}
'@ | Set-Content (Join-Path $testFunctionsDir 'Do-Other.ps1')

        $testFolderItems = Get-MFFolderItems -Path $testFunctionsDir -PSScriptsOnly
        $sbResult = & $sb $testFunctionsDir $testFolderItems
    }

    AfterAll {
        Remove-Item $testRoot -Recurse -Force -ErrorAction SilentlyContinue -ProgressAction SilentlyContinue
    }

    It 'Should return one result per file' {
        $sbResult.Count | Should -Be 2
    }
    It 'Should identify function names correctly' {
        $sbResult.FunctionDetails.functionName | Should -Contain 'Do-Something'
        $sbResult.FunctionDetails.functionName | Should -Contain 'Do-Other'
    }
    It 'Should detect the cross-file dependency' {
        $sbResult.Where{$_.Name -eq 'Do-Other.ps1'}.Dependencies.Reference | Should -Contain 'Do-Something'
    }
    It 'Should populate relativePath on each item' {
        $sbResult | ForEach-Object { $_.relativePath | Should -Not -BeNullOrEmpty }
    }
}

Describe 'Get-MFFolderItemDetails - a file that cannot be read fails the build' {
    BeforeAll {
        $newSource = {
            $root = Join-Path $TestDrive "source$([System.IO.Path]::GetRandomFileName())"
            $null = New-Item -ItemType Directory -Path (Join-Path $root 'functions') -Force
            $null = New-Item -ItemType Directory -Path (Join-Path $root 'classes') -Force
            'function Get-Fine { }' | Set-Content (Join-Path $root 'functions' 'Get-Fine.ps1')
            $root
        }
    }

    It 'Should throw, naming the file, when a source file has a syntax error' {
        $root = & $newSource
        "function Get-Broken {`n    if(`$true){`n}" | Set-Content (Join-Path $root 'functions' 'Get-Broken.ps1')
        { Get-MFFolderItemDetails -Path $root } | Should -Throw '*Get-Broken.ps1*'
    }

    It 'Should not throw when a class refers to a type defined in another file' {
        $root = & $newSource
        "class Zebra {`n    [string]`$Name`n}" | Set-Content (Join-Path $root 'classes' 'Zebra.ps1')
        #Aardvark is read before Zebra, so Zebra isn't loaded when Aardvark is parsed
        "class Aardvark {`n    [Zebra]`$Friend`n}" | Set-Content (Join-Path $root 'classes' 'Aardvark.ps1')
        $result = Get-MFFolderItemDetails -Path $root
        $result.Count | Should -Be 3
        $result.ClassDetails.className | Should -Contain 'Aardvark'
    }

    It 'Should read classes as classes when the project is stored under a folder named private or functions' {
        #macOS's temp folder is under /private/var, which a full-path match read as the private functions folder
        $root = Join-Path $TestDrive 'private' 'functions' "source$([System.IO.Path]::GetRandomFileName())"
        $null = New-Item -ItemType Directory -Path (Join-Path $root 'classes') -Force
        "class Badger {`n    [string]`$Name`n}" | Set-Content (Join-Path $root 'classes' 'Badger.ps1')
        $result = Get-MFFolderItemDetails -Path $root
        $result.ClassDetails.className | Should -Contain 'Badger'
        $result.group | Should -Be 'classes'
    }

    It 'Should throw when a file found in the source folder can no longer be read' {
        $sbPath = Join-Path $sourcePath 'resource' 'scriptBlocks' 'Get-MFFolderItemDetails.scriptblock.ps1'
        [scriptblock]$sb = [scriptblock]::Create((Get-Content $sbPath -Raw))
        $root = & $newSource
        'function Get-Gone { }' | Set-Content (Join-Path $root 'functions' 'Get-Gone.ps1')
        $items = Get-MFFolderItems -Path (Join-Path $root 'functions') -PSScriptsOnly
        Remove-Item (Join-Path $root 'functions' 'Get-Gone.ps1')
        { & $sb $root $items } | Should -Throw '*Get-Gone.ps1*'
    }
}

Describe 'Get-MFFolderItemDetails - reads in a runspace of its own' {
    BeforeAll {
        $root = Join-Path $TestDrive "own [1]$([System.IO.Path]::GetRandomFileName())" 'source'
        'functions','validationClasses','enums' | ForEach-Object { [void][IO.Directory]::CreateDirectory((Join-Path $root $_)) }
        "class ValidateRunspaceBadger : System.Management.Automation.ValidateArgumentsAttribute {`n    [void] Validate([object]`$a,[System.Management.Automation.EngineIntrinsics]`$e){ }`n}" | Set-Content -LiteralPath (Join-Path $root 'validationClasses' 'ValidateRunspaceBadger.ps1')
        "function Get-Badger {`n    param([ValidateRunspaceBadger()][string]`$Name)`n    Get-Quiet`n}" | Set-Content -LiteralPath (Join-Path $root 'functions' 'Get-Badger.ps1')
        'function Get-Quiet { }' | Set-Content -LiteralPath (Join-Path $root 'functions' 'Get-Quiet.ps1')
        $before = (Get-Location).Path
        $details = Get-MFFolderItemDetails -Path $root
        $after = (Get-Location).Path
        $badger = $details.Where({ $_.Name -eq 'Get-Badger.ps1' })[0]
        $quiet = $details.Where({ $_.Name -eq 'Get-Quiet.ps1' })[0]
    }

    It 'Should recognise a validator from the project, without loading it into this session' {
        $badger.FunctionDetails.Validators.Name | Should -Be 'ValidateRunspaceBadger'
        $badger.Dependencies.Reference | Should -Be @('Get-Quiet','ValidateRunspaceBadger')
        'ValidateRunspaceBadger' -as [type] | Should -BeNullOrEmpty
    }
    It 'Should leave the current location alone' {
        $after | Should -Be $before
    }
    It 'Should give nothing for what a function has none of, and an array of dependencies' {
        $quiet.FunctionDetails.Validators | Should -BeNullOrEmpty
        , $quiet.Dependencies | Should -BeOfType [array]
        $quiet.Dependencies.Count | Should -Be 0
    }
    It 'Should pass on the warning when a type file will not load, and still read it' {
        'enum LoudBadger { One }','throw ''not today''' | Set-Content -LiteralPath (Join-Path $root 'enums' 'LoudBadger.ps1')
        $result = Get-MFFolderItemDetails -Path $root -WarningVariable warned -WarningAction SilentlyContinue
        "$warned" | Should -BeLike '*LoudBadger.ps1*not today*'
        $result.ClassDetails.className | Should -Contain 'LoudBadger'
    }
    It 'Should list a parent before its child, and load both, for <_>' -ForEach 'classes', 'validationClasses' {
        $family = Join-Path $TestDrive "family$([System.IO.Path]::GetRandomFileName())"
        [void][IO.Directory]::CreateDirectory((Join-Path $family $_))
        'class AntOtter : ZooOtter { }' | Set-Content (Join-Path $family $_ 'AntOtter.ps1')
        'class ZooOtter { }' | Set-Content (Join-Path $family $_ 'ZooOtter.ps1')
        $result = Get-MFFolderItemDetails -Path $family -WarningVariable warned -WarningAction SilentlyContinue
        $result.Name | Should -Be 'ZooOtter.ps1', 'AntOtter.ps1'
        $warned -match 'Unable to load types' | Should -BeNullOrEmpty
    }
    It 'Should throw, with the message, when a type file writes an error without stopping' {
        $loud = Join-Path $TestDrive "loud$([System.IO.Path]::GetRandomFileName())"
        [void][IO.Directory]::CreateDirectory((Join-Path $loud 'classes'))
        'class LoudOtter { }','Write-Error ''cannot find the otter''' | Set-Content (Join-Path $loud 'classes' 'LoudOtter.ps1')
        { Get-MFFolderItemDetails -Path $loud } | Should -Throw '*cannot find the otter*'
    }
    It 'Should finish when as many run at once as thread jobs can' {
        #A thread job inside each of these would wait for one of them to end, and none would
        $functionFile = Join-Path $sourcePath 'functions' 'build' 'Get-MFFolderItemDetails.ps1'
        $jobs = 1..5 | ForEach-Object {
            Start-ThreadJob -ArgumentList $sourcePath, @($dependencies), $functionFile, $root -ScriptBlock {
                param($mockPsScriptRoot, $files, $functionFile, $root)
                $WarningPreference = 'SilentlyContinue'
                $files.ForEach{ . $_ }
                . $functionFile
                @(Get-MFFolderItemDetails -Path $root).Count
            }
        }
        $finished = @($jobs | Wait-Job -Timeout 20)
        $finished.Count | Should -Be 5
        $jobs | Receive-Job | Should -BeGreaterThan 2
        $jobs | Remove-Job -Force
    }
}
Describe 'Get-MFFolderItemDetails scriptblock - class analysis' {
    BeforeAll {
        $sbPath = Join-Path $sourcePath 'resource' 'scriptBlocks' 'Get-MFFolderItemDetails.scriptblock.ps1'
        [scriptblock]$sb = [scriptblock]::Create((Get-Content $sbPath -Raw))

        $testRoot = Join-Path ([System.IO.Path]::GetTempPath()) "MFSbClassTest_$([System.IO.Path]::GetRandomFileName())"
        $testClassDir = Join-Path $testRoot 'source' 'classes'
        New-Item -ItemType Directory -Path $testClassDir -Force | Out-Null

        @'
class MyTestClass {
    [string]$Name
    [int]$Count
    MyTestClass([string]$n) { $this.Name = $n }
    [string] GetName() { return $this.Name }
}
'@ | Set-Content (Join-Path $testClassDir 'MyTestClass.ps1')

        $testFolderItems = Get-MFFolderItems -Path $testClassDir -PSScriptsOnly
        $sbResult = & $sb $testClassDir $testFolderItems
    }

    AfterAll {
        Remove-Item $testRoot -Recurse -Force -ErrorAction SilentlyContinue -ProgressAction SilentlyContinue
    }

    It 'Should return a result for the class file' {
        $sbResult | Should -Not -BeNullOrEmpty
    }
    It 'Should identify the class name' {
        $sbResult.ClassDetails.className | Should -Contain 'MyTestClass'
    }
    It 'Should identify class methods' {
        $sbResult.ClassDetails.Where{$_.className -eq 'MyTestClass'}.methods.Name | Should -Contain 'GetName'
    }
    It 'Should identify class properties' {
        $sbResult.ClassDetails.Where{$_.className -eq 'MyTestClass'}.properties.Name | Should -Contain 'Name'
        $sbResult.ClassDetails.Where{$_.className -eq 'MyTestClass'}.properties.Name | Should -Contain 'Count'
    }
}
