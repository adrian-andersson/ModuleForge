[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Copy-MFBuildContent'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFFolderItems.ps1'
    )
    $dependencies.ForEach{ . $_ }

    $newFile = {
        param($Path)
        $null = New-Item -ItemType File -Path $Path -Value 'content' -Force
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Copy-MFBuildContent' {
    Context 'resource and bin' {
        BeforeAll{
            $source = Join-Path $TestDrive 'folders/source'
            $output = Join-Path $TestDrive 'folders/build/MyModule'
            $null = New-Item -ItemType Directory -Path $output -Force
            & $newFile (Join-Path $source 'resource/data/settings.json')
            $null = New-Item -ItemType Directory -Path (Join-Path $source 'bin') -Force
            Copy-MFBuildContent -SourceFolder $source -ModuleOutputFolder $output -InformationVariable copied
        }

        It 'Copies resource, keeping its subfolders' {
            Test-Path -LiteralPath (Join-Path $output 'resource/data/settings.json') | Should -BeTrue
        }

        It 'Makes no folder for an empty bin' {
            Test-Path -LiteralPath (Join-Path $output 'bin') | Should -BeFalse
        }

        It 'Says what it copied' {
            ($copied | Where-Object { $_.Tags -contains 'FoldersCopied' }).MessageData | Should -Be @('Copied resource, containing 1 items, to the module')
        }
    }

    Context 'About topics' {
        BeforeAll{
            $source = Join-Path $TestDrive 'about/source'
            $output = Join-Path $TestDrive 'about/build/MyModule'
            #resource and bin, as every project has them
            $null = New-Item -ItemType Directory -Path $output, (Join-Path $source 'resource'), (Join-Path $source 'bin') -Force
            & $newFile (Join-Path $source 'about/en-US/about_MyModule.help.txt')
            & $newFile (Join-Path $source 'about/notaculture/about_MyModule.help.txt')
            $null = New-Item -ItemType Directory -Path (Join-Path $source 'about/de-DE') -Force
            Copy-MFBuildContent -SourceFolder $source -ModuleOutputFolder $output -WarningVariable warnings -WarningAction SilentlyContinue
        }

        It 'Copies a culture folder beside the manifest' {
            Test-Path -LiteralPath (Join-Path $output 'en-US/about_MyModule.help.txt') | Should -BeTrue
        }

        It 'Leaves out a folder not named for a culture, with a warning' {
            Test-Path -LiteralPath (Join-Path $output 'notaculture') | Should -BeFalse
            "$warnings" | Should -BeLike "*source/about/notaculture isn't named for a culture*"
        }

        It 'Makes no folder for an empty culture' {
            Test-Path -LiteralPath (Join-Path $output 'de-DE') | Should -BeFalse
        }

        It 'Copies nothing, and does not fail, when there is no about folder' {
            $bare = Join-Path $TestDrive 'bare'
            $null = New-Item -ItemType Directory -Path (Join-Path $bare 'source/resource'), (Join-Path $bare 'source/bin'), (Join-Path $bare 'out') -Force
            Copy-MFBuildContent -SourceFolder (Join-Path $bare 'source') -ModuleOutputFolder (Join-Path $bare 'out')
            @(Get-ChildItem -LiteralPath (Join-Path $bare 'out')).Count | Should -Be 0
        }
    }
}
