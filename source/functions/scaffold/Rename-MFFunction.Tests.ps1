[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory, wherever the test is
    $projectRoot = $PSScriptRoot
    while(!(Test-Path (Join-Path -Path $projectRoot -ChildPath 'moduleForgeConfig.xml'))){ $projectRoot = Split-Path -Path $projectRoot -Parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = Join-Path -Path $projectRoot -ChildPath 'source'
    #Functions that read source/resource use this in place of the built module's folder
    $mockPsScriptRoot = $sourcePath

    #The function under test, and anything it needs, by file name anywhere under source/, loaded in this order.
    #Put the files it depends on before it. Throws if a name is missing or found more than once
    $functionName = 'Rename-MFFunction'
    $dependencies = & (Join-Path -Path $sourcePath -ChildPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFEditDistance.ps1'
        'Confirm-MFApprovedVerb.ps1'
        'Get-MFFileDefinition.ps1'
        'Get-MFFolderItems.ps1'
        'Get-MFNameDefinition.ps1'
        'Test-MFBuiltInCommand.ps1'
        'Confirm-MFNameIsFree.ps1'
        'ConvertTo-MFPrefixedName.ps1'
        'Edit-MFFunctionName.ps1'
        'Find-MFTextReference.ps1'
        'Get-MFProjectRoot.ps1'
        'ConvertTo-MFSemver.ps1'
        'Get-MFGitVersionTag.ps1'
        'Get-MFReleasedFunctionName.ps1'
        'Get-MFRenamedFile.ps1'
        'Move-MFSourceFile.ps1'
        'Read-MFProjectConfig.ps1'
        'Read-MFTextFile.ps1'
        'Resolve-MFNameDefinition.ps1'
        'Set-MFFunctionAlias.ps1'
        'Update-MFRenameAlias.ps1'
        "$functionName.ps1"
    )
    $dependencies.ForEach{ . $_ }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function from its file, not from an installed module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Rename-MFFunction' {
    BeforeEach{
        $root = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mf-rename-$([guid]::NewGuid().Guid)"
        $null = New-Item -ItemType Directory -Path $root
        $config = @{ moduleName = 'TestModule' }
        $files = @{
            'source/functions/Get-Report.ps1'       = "function Get-Report`n{`n    [CmdletBinding()]`n    PARAM()`n    Get-Helper`n}`n"
            'source/functions/Get-Report.Tests.ps1' = "`$functionName = 'Get-Report'`nDescribe 'Get-Report' { }`n"
            'source/functions/Send-Mail.ps1'        = "function Send-Mail`n{`n    param()`n    Get-Report; Get-Reports; & `"Get-`$kind`"`n}`n"
            'source/functions/printTree.ps1'        = "function printTree { param() 1 }`n"
            'source/private/Get-Helper.ps1'         = "function Get-Helper { param() 1 }`n"
            'source/classes/Thing.ps1'              = "class Thing { }`n"
            'source/about/en-US/about_Test.help.txt' = "Run Get-Report`n"
            'tests/Send-Mail.Tests.ps1'             = "'Get-Report.ps1', 'Send-Mail.ps1'`n"
            'README.md'                             = "Run ``Get-Report`` first`n"
            'CHANGELOG.md'                          = "- Get-Report is new`n"
        }
        foreach($file in $files.Keys){ $null = New-Item -Path (Join-Path -Path $root -ChildPath $file) -Value $files[$file] -Force }
        $saveConfig = { [PSCustomObject]$config | Export-Clixml -Path (Join-Path -Path $root -ChildPath 'moduleForgeConfig.xml') }
        & $saveConfig
        $null = git -C $root init -q 2>&1
        git -C $root add . 2>$null
        git -C $root -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false commit -q -m 'feat: start'
        $read = { param([string]$File) [IO.File]::ReadAllText((Join-Path -Path $root -ChildPath $File)) }
        $common = @{ ModulePath = $root }
    }
    AfterEach{
        Remove-Item -LiteralPath $root -Recurse -Force
    }

    Context 'A function no release has had' {
        It 'Should rename it everywhere, with no alias' {
            $result = Rename-MFFunction -Name 'Get-Report' -NewName 'Get-Summary' @common
            & $read 'source/functions/Get-Summary.ps1' | Should -BeExactly "function Get-Summary`n{`n    [CmdletBinding()]`n    PARAM()`n    Get-Helper`n}`n"
            & $read 'source/functions/Get-Summary.Tests.ps1' | Should -BeExactly "`$functionName = 'Get-Summary'`nDescribe 'Get-Summary' { }`n"
            & $read 'source/functions/Send-Mail.ps1' | Should -BeLike '*Get-Summary; Get-Reports; & "Get-$kind"*'
            & $read 'tests/Send-Mail.Tests.ps1' | Should -BeLike "'Get-Summary.ps1'*"
            & $read 'README.md' | Should -BeLike '*Get-Summary*'
            & $read 'source/about/en-US/about_Test.help.txt' | Should -BeLike 'Run Get-Summary*'
            ($result | Where-Object Action -EQ 'Move').Detail | Sort-Object | Should -Be 'to source/functions/Get-Summary.ps1', 'to source/functions/Get-Summary.Tests.ps1'
        }

        It 'Should leave a changelog and a name built at runtime, and list both' {
            $checks = Rename-MFFunction -Name 'Get-Report' -NewName 'Get-Summary' @common | Where-Object Action -EQ 'Check'
            $checks.File | Sort-Object | Should -Be 'CHANGELOG.md', 'source/functions/Send-Mail.ps1'
            & $read 'CHANGELOG.md' | Should -BeExactly "- Get-Report is new`n"
        }

        It 'Should give the same list with -WhatIf, and change nothing' {
            $planned = Rename-MFFunction -Name 'Get-Report' -NewName 'Get-Summary' @common -WhatIf
            git -C $root status --porcelain | Should -BeNullOrEmpty
            $done = Rename-MFFunction -Name 'Get-Report' -NewName 'Get-Summary' @common
            ConvertTo-Json -InputObject $planned | Should -BeExactly (ConvertTo-Json -InputObject $done)
        }

        It 'Should give the lines as they are afterwards' {
            $changes = Rename-MFFunction -Name 'Get-Report' -NewName 'Get-Summary' @common | Where-Object Action -EQ 'Change'
            foreach($change in $changes){ ((& $read $change.File) -split "`n")[$change.Line - 1].Trim() | Should -BeExactly $change.Detail }
        }
    }

    Context 'A function a release has had' {
        BeforeEach{
            git -C $root tag v1.0.0
        }

        It 'Should keep the old name as an alias, and give its line' {
            $result = Rename-MFFunction -Name 'Get-Report' -NewName 'Get-Summary' @common
            & $read 'source/functions/Get-Summary.ps1' | Should -BeExactly "function Get-Summary`n{`n    [CmdletBinding()]`n    [Alias('Get-Report')]`n    PARAM()`n    Get-Helper`n}`n"
            ($result | Where-Object Detail -EQ "[Alias('Get-Report')]").Line | Should -Be 4
        }

        It 'Should not with -NoAlias, or for a private function' {
            $null = Rename-MFFunction -Name 'Get-Report' -NewName 'Get-Summary' -NoAlias @common
            $null = Rename-MFFunction -Name 'Get-Helper' -NewName 'Get-Detail' @common
            & $read 'source/functions/Get-Summary.ps1' | Should -Not -BeLike '*Alias*'
            & $read 'source/private/Get-Detail.ps1' | Should -Not -BeLike '*Alias*'
        }

        It 'Should put everything back when it is renamed back' {
            $null = Rename-MFFunction -Name 'Get-Report' -NewName 'Get-Summary' @common
            $null = Rename-MFFunction -Name 'Get-Summary' -NewName 'Get-Report' @common
            git -C $root add . 2>$null
            git -C $root status --porcelain | Should -BeNullOrEmpty
        }

        It 'Should give a name with no hyphen a Verb-Noun one' {
            $null = Rename-MFFunction -Name 'printTree' -NewName 'Show-Tree' @common
            & $read 'source/functions/Show-Tree.ps1' | Should -BeExactly "function Show-Tree { [Alias('printTree')]param() 1 }`n"
        }
    }

    Context 'Outside git' {
        It 'Should keep the alias, as nothing says whether it was released' {
            Remove-Item -LiteralPath (Join-Path -Path $root -ChildPath '.git') -Recurse -Force
            $null = Rename-MFFunction -Name 'Get-Report' -NewName 'Get-Summary' @common
            & $read 'source/functions/Get-Summary.ps1' | Should -BeLike "*Alias('Get-Report')*"
        }
    }

    Context 'With a prefix' {
        It 'Should write the function prefix into the new name' {
            $config.functionPrefix = 'ABC'
            & $saveConfig
            $null = Rename-MFFunction -Name 'Get-Report' -NewName 'Get-Summary' @common
            & $read 'source/functions/Get-ABCSummary.ps1' | Should -BeLike 'function Get-ABCSummary*'
        }

        It 'Should leave the README to check when the manifest adds a prefix at import' {
            $config.DefaultCommandPrefix = 'XY'
            & $saveConfig
            Set-Content -Path (Join-Path -Path $root -ChildPath 'README.md') -Value 'Run Get-XYReport'
            (Rename-MFFunction -Name 'Get-Report' -NewName 'Get-Summary' @common | Where-Object { $_.Action -eq 'Check' -and $_.File -eq 'README.md' }).Detail | Should -BeLike '*Get-XYReport'
        }
    }

    Context 'What it refuses' {
        It 'Should stop, and change nothing, when <Case>' -ForEach @(
            @{ Case = 'the new name is taken'; Name = 'Get-Report'; NewName = 'Get-Helper'; Why = '*already defined*' }
            @{ Case = 'the new name is not Verb-Noun'; Name = 'Get-Report'; NewName = 'Summary'; Why = '*Verb-Noun*' }
            @{ Case = 'the verb is not approved'; Name = 'Get-Report'; NewName = 'Fetch-Report'; Why = '*approved*' }
            @{ Case = 'it is a class'; Name = 'Thing'; NewName = 'Get-Thing'; Why = '*only renames functions' }
            @{ Case = 'there is no such function'; Name = 'Get-Nothing'; NewName = 'Get-Thing'; Why = '*Nothing under source*' }
        ){
            { Rename-MFFunction -Name $Name -NewName $NewName @common } | Should -Throw $Why
            git -C $root status --porcelain | Should -BeNullOrEmpty
        }

        It 'Should change only the case of a name, with no alias' {
            git -C $root tag v1.0.0
            $null = Rename-MFFunction -Name 'get-report' -NewName 'Get-REPORT' @common
            (Get-ChildItem -Path (Join-Path -Path $root -ChildPath 'source/functions')).Name -like 'Get-Report.ps1' | Should -BeExactly 'Get-REPORT.ps1'
            & $read 'source/functions/Get-REPORT.ps1' | Should -Not -BeLike '*Alias*'
        }
    }
}
