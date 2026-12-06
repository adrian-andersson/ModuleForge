[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'

    #The helpers it reads tags with, by filename anywhere under source/
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ConvertTo-MFSemver.ps1'
        'Get-MFGitVersionTag.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

}

Describe 'Get-MFGitLatestVersion' {
    BeforeAll{
        #https://pester.dev/docs/usage/mocking/
        #Mocking a command line is apparently not so straight forwards.
        #If I make a function though and alias git to it, then it should in theory serve the correct purpose
        #Not a true MOCK, but good enough
        #Need a way to handle potentially multiple param arguments, out of order, in different formats, this is my approach
        function invoke-GitCommand{
            [CmdletBinding()]
            PARAM(
                [Parameter(Position = 0)]
                [Alias("p0")]
                [string]$Param0,
                [Parameter(Position = 1)]
                [Alias("p1")]
                [string]$Param1,
                [Parameter(Position = 2)]
                [Alias("p2")]
                [string]$Param2,
                [Parameter(Position = 3)]
                [Alias("p3")]
                [string]$Param3,
                [Parameter(Position = 4)]
                [Alias("p4")]
                [string]$Param4,
                [Parameter(Position = 5)]
                [Alias("p5")]
                [string]$Param5,
                [Parameter(Position = 6)]
                [Alias("p6")]
                [string]$Param6
            )

            begin{
                $commandLine = "$Param0 $Param1 $Param2 $Param3 $Param4 $Param5 $Param6"
                $commandLine = $commandLine.trim()
                $tags = @(
                    'v1.0.1-prev001'
                    'v1.0.1-prev002'
                    'v1.0.1-prev003'
                    'v1.0.1-prev004'
                    'v1.0.1-prev005'
                    'v1.1.0-prev001'
                )
            }
            
            process{
                #Write-Verbose "Command provided: $commandLine"
                switch -Wildcard ($commandLine) {
                    '--version' { return 'git version 2.30.0.mock' }
                    'tag *' {$global:LASTEXITCODE = 0 ;return $tags } #Need to make sure we are setting the exitcode to 0 for this, else the get-mfGitlatestVersion may trap incorrectly
                    default { throw "Unexpected git command: $commandLine" }
                }
            }
        }

        Set-Alias -name 'git' -Value invoke-GitCommand

        $latestVer = get-mfGitLatestVersion 
    }

    It 'should Mock Git Version Correctly' {
        $test = git --version
        $test | should -be 'git version 2.30.0.mock'
    }

    It 'Should have returned the correct version' {
        $latestVer.GetType().name |should -be 'SemanticVersion'
        $latestVer.ToString() |should -be '1.1.0-prev001'
        $latestVer.prereleaselabel |should -be 'prev001'
    }

    AfterAll{
        remove-alias git
    }
}

Describe 'Get-MFGitLatestVersion - Mixed semver and non-semver tags' {
    BeforeAll{
        function invoke-GitCommand{
            [CmdletBinding()]
            PARAM(
                [Parameter(Position = 0)][Alias("p0")][string]$Param0,
                [Parameter(Position = 1)][Alias("p1")][string]$Param1,
                [Parameter(Position = 2)][Alias("p2")][string]$Param2,
                [Parameter(Position = 3)][Alias("p3")][string]$Param3,
                [Parameter(Position = 4)][Alias("p4")][string]$Param4,
                [Parameter(Position = 5)][Alias("p5")][string]$Param5,
                [Parameter(Position = 6)][Alias("p6")][string]$Param6
            )
            begin{
                $commandLine = "$Param0 $Param1 $Param2 $Param3 $Param4 $Param5 $Param6".trim()
                $tags = @(
                    'latest'
                    'release-candidate'
                    'v1.1.0-prev004'
                    'not-a-version'
                    'v1.0.0'
                    'v1.1.0'
                    'something'
                    'v1.2.3'
                    #Near-versions, all newer if read leniently, that aren't semantic versions
                    'v9.0'
                    'v10'
                    'v8.0.0.0'
                    '07.0.0'
                    'V6.0.0'
                    'v5.0.0-01'
                )
            }
            process{
                switch -Wildcard ($commandLine) {
                    '--version' { return 'git version 2.30.0.mock' }
                    'tag *' {$global:LASTEXITCODE = 0; return $tags}
                    default { throw "Unexpected git command: $commandLine" }
                }
            }
        }

        Set-Alias -name 'git' -Value invoke-GitCommand

        $latestVer = Get-MFGitLatestVersion
    }

    It 'Should ignore non-semver tags, and near-versions such as v9.0 and v8.0.0.0, and return the highest valid version' {
        $latestVer.GetType().name | should -be 'SemanticVersion'
        $latestVer.ToString() | should -be '1.2.3'
        $latestVer.prereleaselabel | should -BeNullOrEmpty
    }

    AfterAll{
        remove-alias git
    }
}

Describe 'Get-MFGitLatestVersion - Only non-semver tags' {
    BeforeAll{
        function invoke-GitCommand{
            [CmdletBinding()]
            PARAM(
                [Parameter(Position = 0)][Alias("p0")][string]$Param0,
                [Parameter(Position = 1)][Alias("p1")][string]$Param1,
                [Parameter(Position = 2)][Alias("p2")][string]$Param2,
                [Parameter(Position = 3)][Alias("p3")][string]$Param3,
                [Parameter(Position = 4)][Alias("p4")][string]$Param4,
                [Parameter(Position = 5)][Alias("p5")][string]$Param5,
                [Parameter(Position = 6)][Alias("p6")][string]$Param6
            )
            begin{
                $commandLine = "$Param0 $Param1 $Param2 $Param3 $Param4 $Param5 $Param6".trim()
                $tags = @(
                    'latest'
                    'release-candidate'
                    'not-a-version'
                    'initial-commit'
                )
            }
            process{
                switch -Wildcard ($commandLine) {
                    '--version' { return 'git version 2.30.0.mock' }
                    'tag *' {$global:LASTEXITCODE = 0; return $tags}
                    default { throw "Unexpected git command: $commandLine" }
                }
            }
        }

        Set-Alias -name 'git' -Value invoke-GitCommand

        $latestVer = Get-MFGitLatestVersion
    }

    It 'Should fall back to 1.0.0 when no semver tags are present' {
        $latestVer.GetType().name | should -be 'SemanticVersion'
        $latestVer.ToString() | should -be '1.0.0'
        $latestVer.prereleaselabel | should -BeNullOrEmpty
    }

    AfterAll{
        remove-alias git
    }
}