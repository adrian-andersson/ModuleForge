[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Write-MFBuildModuleContent'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    . (Join-Path $PSScriptRoot 'Get-MFTypeHelper.ps1')
    . (Join-Path $PSScriptRoot 'Get-MFTypeExportContent.ps1')

    #Source files as Get-MFFolderItemDetails returns them
    $newItem = {
        param($Group, $Name, $Content, [string[]]$Functions = @(), [string[]]$Aliases = @(), [object[]]$ScriptAliases = @())
        [PSCustomObject]@{
            group              = $Group
            name               = $Name
            content            = $Content
            functionDetails    = [PSCustomObject]@{ functionName = $Functions; aliases = $Aliases }
            ScriptLevelAliases = $ScriptAliases
        }
    }
    $items = @(
        & $newItem 'enums' 'Colour.ps1' 'enum Colour { Red }'
        & $newItem 'classes' 'Thing.ps1' 'class Thing {}'
        & $newItem 'validationClasses' 'ValidateThing.ps1' 'class ValidateThing {}'
        & $newItem 'private' 'Get-Helper.ps1' 'function Get-Helper {}'
        & $newItem 'functions' 'Get-Thing.ps1' 'function Get-Thing {}' -Functions 'Get-Thing' -Aliases 'gt'
        & $newItem 'public' 'Set-Thing.ps1' 'function Set-Thing {}' -Functions 'Set-Thing' -ScriptAliases @([PSCustomObject]@{ Name = 'st'; Text = 'Set-Alias st Set-Thing' })
    )
    $withoutValidators = $items.Where({ $_.group -ne 'validationClasses' })
    $newBuild = {
        param($Name)
        $folder = Join-Path $TestDrive $Name
        $null = New-Item -ItemType Directory -Path $folder
        $moduleFile = Join-Path $folder 'MyModule.psm1'
        $null = New-Item -ItemType File -Path $moduleFile
        @{ ModuleFile = $moduleFile; ModuleOutputFolder = $folder; ModuleName = 'MyModule' }
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Write-MFBuildModuleContent' {
    Context 'With no validators' {
        BeforeAll{
            $build = & $newBuild 'default'
            $result = Write-MFBuildModuleContent -Item $withoutValidators @build -Header '#header'
            $module = Get-Content -LiteralPath $build.ModuleFile -Raw
        }

        It 'Writes functions, private functions, classes and enums into the module file, in order' {
            $module | Should -Match '(?s)enum Colour.*class Thing \{\}.*function Get-Helper.*function Get-Thing.*function Set-Thing'
        }

        It 'Writes no other file, and leaves the module file''s start to what made it' {
            (Get-ChildItem -LiteralPath $build.ModuleOutputFolder).Name | Should -Be 'MyModule.psm1'
            $module | Should -Not -BeLike '*#header*'
            $result.ScriptsToProcess | Should -BeNullOrEmpty
            $result.LoadsFiles | Should -BeFalse
            $result.FunctionFile | Should -Be $build.ModuleFile
        }

        It 'Exports the functions from functions and public, but not private ones' {
            $result.FunctionsToExport | Should -Be @('Get-Thing', 'Set-Thing')
        }

        It 'Exports aliases from [Alias()] and from Set-Alias in the file' {
            $result.AliasesToExport | Should -Be @('gt', 'st')
        }
    }

    Context 'With validators' {
        BeforeAll{
            $build = & $newBuild 'validators'
            Set-Content -LiteralPath $build.ModuleFile -Value '#header'
            $result = Write-MFBuildModuleContent -Item $items @build -Header '#header'
            $types = Get-Content -LiteralPath (Join-Path $build.ModuleOutputFolder 'MyModule.Types.ps1') -Raw
            $main = Get-Content -LiteralPath (Join-Path $build.ModuleOutputFolder 'MyModule.Main.ps1') -Raw
        }

        It 'Has the module file load the types, then the rest, and nothing more' {
            Get-Content -LiteralPath $build.ModuleFile | Should -Be '#header', '#Validators have to load before the code that uses them, so the types come first', '. "$PSScriptRoot/MyModule.Types.ps1"', '. "$PSScriptRoot/MyModule.Main.ps1"'
            $result.ScriptsToProcess | Should -BeNullOrEmpty
            $result.LoadsFiles | Should -BeTrue
        }

        It 'Writes enums, then validators, into the types' {
            $types | Should -Match '(?s)^#header\r?\nenum Colour.*class ValidateThing \{\}\s*$'
        }

        It 'Writes everything else into the main file, which the functions are checked in' {
            $main | Should -Match '(?s)^#header\r?\nclass Thing \{\}.*function Get-Helper.*function Get-Thing.*function Set-Thing'
            $main | Should -Not -Match 'Colour|ValidateThing'
            $result.FunctionFile | Should -Contain (Join-Path $build.ModuleOutputFolder 'MyModule.Main.ps1')
        }

        It 'Exports the same functions and aliases' {
            $result.FunctionsToExport | Should -Be @('Get-Thing', 'Set-Thing')
            $result.AliasesToExport | Should -Be @('gt', 'st')
        }

        It 'Uses ScriptsToProcess for them with <_>, the way back to how they loaded before' -ForEach 'ExportEnums', 'ExportClasses' {
            $build = & $newBuild "validators$_"
            $switch = @{ $_ = $true }
            $result = Write-MFBuildModuleContent -Item $items @build @switch
            $result.ScriptsToProcess | Should -Contain 'MyModule.Validators.ps1'
            $result.LoadsFiles | Should -BeFalse
            Get-Content -LiteralPath $build.ModuleFile -Raw | Should -BeLike '*function Get-Thing*'
            Join-Path $build.ModuleOutputFolder 'MyModule.Main.ps1' | Should -Not -Exist
        }
    }

    Context 'With -ExportClasses and -ExportEnums' {
        BeforeAll{
            $build = & $newBuild 'exported'
            $result = Write-MFBuildModuleContent -Item $items @build -ExportClasses -ExportEnums
            $module = Get-Content -LiteralPath $build.ModuleFile -Raw
        }

        It 'Writes classes and enums into scripts of their own, run through ScriptsToProcess' {
            $module | Should -Not -BeLike '*class Thing*'
            $module | Should -Not -BeLike '*enum Colour*'
            Get-Content -LiteralPath (Join-Path $build.ModuleOutputFolder 'MyModule.Classes.ps1') -Raw | Should -BeLike '*class Thing*'
            Get-Content -LiteralPath (Join-Path $build.ModuleOutputFolder 'MyModule.Enums.ps1') -Raw | Should -BeLike '*enum Colour*'
            $result.ScriptsToProcess | Should -Be @('MyModule.Enums.ps1', 'MyModule.Classes.ps1', 'MyModule.Validators.ps1')
        }
    }

    Context 'With -NoExternalFiles' {
        It 'Keeps everything in the module file, warning about the validators' {
            $build = & $newBuild 'single'
            $result = Write-MFBuildModuleContent -Item $items @build -ExportClasses -ExportEnums -NoExternalFiles -WarningVariable warnings -WarningAction SilentlyContinue
            Get-Content -LiteralPath $build.ModuleFile -Raw | Should -Match '(?s)enum Colour.*class Thing \{\}.*class ValidateThing'
            $result.ScriptsToProcess | Should -BeNullOrEmpty
            @(Get-ChildItem -LiteralPath $build.ModuleOutputFolder -Filter '*.ps1').Count | Should -Be 0
            ($warnings -join ' ') | Should -BeLike '*NoExternalFiles*validationClasses*'
        }
    }

    Context 'With types exported by a comment' {
        BeforeAll{
            $comment = '<#ModuleForgeTypeHelper: ExportAsTypeAccelerator=true; #>'
            $helped = @($items | ForEach-Object { $_ | Select-Object * })
            foreach($source in $helped.Where({ $_.group -in 'enums', 'classes' })){ $source.content = "$comment`n$($source.content)" }
            $oneFile = $helped.Where({ $_.group -ne 'validationClasses' })
        }

        It 'Exports them at the end of the module file, after everything else, without the comments' {
            $build = & $newBuild 'helped'
            $result = Write-MFBuildModuleContent -Item $oneFile @build
            $result.TypesToExport | Should -Be 'Colour', 'Thing'
            $result.ScriptsToProcess | Should -BeNullOrEmpty
            $module = Get-Content -LiteralPath $build.ModuleFile -Raw
            $module | Should -Match '(?s)function Set-Thing.*foreach\(\$type in \[Colour\], \[Thing\]\)'
            $module | Should -Not -BeLike "*$comment*"
        }

        It 'Exports them from the main file of a module with validators' {
            $build = & $newBuild 'helpedValidators'
            $null = Write-MFBuildModuleContent -Item $helped @build
            Get-Content -LiteralPath (Join-Path $build.ModuleOutputFolder 'MyModule.Main.ps1') -Raw | Should -BeLike '*foreach($type in *Colour*Thing*)*'
            Get-Content -LiteralPath (Join-Path $build.ModuleOutputFolder 'MyModule.Types.ps1') -Raw | Should -Not -BeLike '*TypeAccelerator*'
        }

        It 'Leaves one the switch already exports to the switch, with a warning' {
            $build = & $newBuild 'helpedSwitch'
            $result = Write-MFBuildModuleContent -Item $oneFile @build -ExportEnums -WarningVariable warnings -WarningAction SilentlyContinue
            $result.TypesToExport | Should -Be 'Thing'
            $warnings | Should -BeLike 'Colour.ps1 asks for Colour as a type accelerator, but -ExportEnums already exports it*'
        }

        It 'Adds nothing to a module with none' {
            $build = & $newBuild 'unhelped'
            $result = Write-MFBuildModuleContent -Item $withoutValidators @build
            $result.TypesToExport | Should -BeNullOrEmpty
            Get-Content -LiteralPath $build.ModuleFile -Raw | Should -Not -BeLike '*TypeAccelerator*'
        }
    }

    Context 'Files it does not build' {
        It 'Stops at a DSC class' {
            $build = & $newBuild 'dsc'
            { Write-MFBuildModuleContent -Item @(& $newItem 'dscClasses' 'MyResource.ps1' 'class MyResource {}') @build } |
                Should -Throw 'DSC Classes currently not supported*'
        }

        It 'Skips a file from a folder it does not know, with a warning' {
            $build = & $newBuild 'unknown'
            $null = Write-MFBuildModuleContent -Item @(& $newItem 'mystery' 'Odd.ps1' 'function Odd {}') @build -WarningVariable warnings -WarningAction SilentlyContinue
            Get-Content -LiteralPath $build.ModuleFile -Raw | Should -BeNullOrEmpty
            "$warnings" | Should -BeLike '*mystery grouptype is unknown*Odd.ps1*'
        }

        It 'Warns about an alias whose name is only known at runtime, and does not export it' {
            $build = & $newBuild 'runtimeAlias'
            $item = & $newItem 'functions' 'Get-Other.ps1' 'function Get-Other {}' -Functions 'Get-Other' -ScriptAliases @([PSCustomObject]@{ Name = $null; Text = 'Set-Alias $name Get-Other' })
            #Written from inside .ForEach{}, which -WarningVariable doesn't collect, so read the warning stream
            $output = Write-MFBuildModuleContent -Item @($item) @build 3>&1
            $result = $output.Where({ $_ -isnot [System.Management.Automation.WarningRecord] })
            $warnings = $output.Where({ $_ -is [System.Management.Automation.WarningRecord] })
            $result.AliasesToExport | Should -BeNullOrEmpty
            "$warnings" | Should -BeLike '*Get-Other.ps1 creates an alias whose name is only known at runtime*'
        }
    }
}
