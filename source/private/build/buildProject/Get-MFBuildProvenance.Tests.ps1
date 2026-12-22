[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFBuildProvenance'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls, which the tests mock
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Get-MFCIProvenance.ps1'
        'ConvertTo-MFCommentText.ps1'
    )
    $dependencies.ForEach{ . $_ }
    #Outside CI, as a local build is, so the tests don't depend on where they run
    Mock Get-MFCIProvenance { }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFBuildProvenance' {
    Context 'ModuleForge is not loaded as a module' {
        BeforeAll{
            Mock Get-Module { } -ParameterFilter { $Name -eq 'ModuleForge' }
            $result = Get-MFBuildProvenance -Config ([PSCustomObject]@{ moduleName = 'MyModule' })
        }

        It 'Records the version and hashes as unknown' {
            $result.Version | Should -Be 'unknown'
            $result.Psd1SHA256 | Should -Be 'unknown'
            $result.Psm1SHA256 | Should -Be 'unknown'
        }

        It 'Dates the build with its UTC offset' {
            $result.BuildDate | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}[+-]\d{2}:\d{2}$'
        }

        It 'Writes the psm1 header, with the space before ModuleForge Version that older readers expect' {
            $result.Header | Should -BeLike "<#`nModule built with ModuleForge`n`t ModuleForge Version: unknown`n*"
            $result.Header | Should -BeLike "*BuildDate: $($result.BuildDate)`n#>"
        }

        It 'Records no source outside CI' {
            $result.Source | Should -BeNullOrEmpty
            $result.Header | Should -Not -BeLike '*Source *'
        }
    }

    Context 'ModuleForge is loaded' {
        BeforeAll{
            $base = Join-Path $TestDrive 'ModuleForge'
            $null = New-Item -ItemType Directory -Path $base
            Set-Content -LiteralPath (Join-Path $base 'ModuleForge.psd1') -Value '@{}' -NoNewline
            $psd1Hash = (Get-FileHash -LiteralPath (Join-Path $base 'ModuleForge.psd1') -Algorithm SHA256).Hash.ToLower()
            Mock Get-Module {
                [PSCustomObject]@{ Version = [version]'1.6.0'; ModuleBase = $base; PrivateData = @{ PSData = @{ Prerelease = 'prev013' } } }
            } -ParameterFilter { $Name -eq 'ModuleForge' }
            $result = Get-MFBuildProvenance -Config ([PSCustomObject]@{ moduleName = 'MyModule' })
        }

        It 'Records its version with the prerelease label' {
            $result.Version | Should -Be '1.6.0-prev013'
            $result.Header | Should -BeLike "*`t ModuleForge Version: 1.6.0-prev013`n*"
        }

        It 'Records the hash of each file, or unknown for one that is missing' {
            $result.Psd1SHA256 | Should -Be $psd1Hash
            $result.Psm1SHA256 | Should -Be 'unknown'
        }
    }

    Context 'The CI source' {
        It 'Adds the CI source to the result and the header, at the detail the project asks for' {
            Mock Get-MFCIProvenance { [ordered]@{ Commit = 'abc123'; RunId = '42' } } -ParameterFilter { $Detail -eq 'Minimal' }
            $result = Get-MFBuildProvenance -Config ([PSCustomObject]@{ sourceProvenance = 'Minimal' })
            $result.Source.Commit | Should -Be 'abc123'
            $result.Header | Should -BeLike "*`n`tSource Commit: abc123`n`tSource RunId: 42`n#>"
            Should -Invoke Get-MFCIProvenance -Times 1 -Exactly -ParameterFilter { $Detail -eq 'Minimal' }
        }

        It 'Keeps a branch name that ends a comment inside the header, and unchanged in the source' {
            #Git allows this name. Built from pieces, so this file never holds the comment's closing mark outside a string
            $close = '#' + '>'
            $branch = "a$close;Write-Output(1);<" + '#'
            Mock Get-MFCIProvenance { [ordered]@{ Commit = 'abc123'; Branch = $branch } } -ParameterFilter { $Detail -eq 'Full' }
            $result = Get-MFBuildProvenance -Config ([PSCustomObject]@{ sourceProvenance = 'Full' })

            #The manifest gets the name as it is, where it's written as an escaped string
            $result.Source.Branch | Should -BeExactly $branch

            #The header is still one comment: it parses, and holds no statement to run on import
            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseInput($result.Header, [ref]$null, [ref]$errors)
            @($errors).Count | Should -Be 0
            @($ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.StatementAst] }, $true)).Count | Should -Be 0
            $result.Header | Should -BeLike "*`n`tSource Branch: a# >;Write-Output(1);*"
            $result.Header.Substring(0, $result.Header.Length - 2).Contains($close) | Should -BeFalse
        }

        It 'Uses Auto when the config has no sourceProvenance' {
            $null = Get-MFBuildProvenance -Config ([PSCustomObject]@{ moduleName = 'MyModule' })
            Should -Invoke Get-MFCIProvenance -Times 1 -Exactly -ParameterFilter { $Detail -eq 'Auto' }
        }

        It 'Asks for no CI source when sourceProvenance is None' {
            $result = Get-MFBuildProvenance -Config ([PSCustomObject]@{ sourceProvenance = 'None' })
            $result.Source | Should -BeNullOrEmpty
            Should -Invoke Get-MFCIProvenance -Times 0 -Exactly
        }

        It 'Stops on a sourceProvenance it does not know, naming the config file' {
            { Get-MFBuildProvenance -Config ([PSCustomObject]@{ sourceProvenance = 'Everything' }) -ConfigFile 'custom.xml' } |
                Should -Throw "sourceProvenance in custom.xml is 'Everything'*"
        }
    }
}
