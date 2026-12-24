[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    $mockPsScriptRoot = $sourcePath

    #Load This File
    $fileName = ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $functionName = 'Add-MFProjectRules'
    . $fileName
    #It calls Add-MFProjectScripts, and Add-MFProjectWorkflow to turn on the workflow, so load them and theirs
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Read-MFProjectConfig.ps1'
        'Save-MFProjectConfig.ps1'
        'Add-MFProjectScripts.ps1'
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateHash.ps1'
        'Get-MFTemplateStatus.ps1'
        'Get-MFTemplateUnreadSetting.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFProjectPlatform.ps1'
        'Get-MFIgnoredOutput.ps1'
        'Get-MFProjectTemplate.ps1'
        'Add-MFBuildDependency.ps1'
        'Add-MFProjectWorkflow.ps1'
        'Update-MFConventionsBlock.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
        'Get-MFMovedScript.ps1'
        'Get-MFOwnScript.ps1'
    )
    $dependencies.ForEach{ . $_ }

    #A project with only an empty config file, which is all these functions check for
    function New-TestProject
    {
        param([string]$Name,[string[]]$Folders)
        $path = Join-Path $TestDrive $Name
        $null = New-Item -ItemType Directory -Path $path
        $null = New-Item -ItemType File -Path (Join-Path $path 'moduleForgeConfig.xml')
        foreach($folder in $Folders){ $null = New-Item -ItemType Directory -Path (Join-Path $path $folder) -Force }
        $path
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the script directly, not from the module' {
        ($PSCommandPath -replace '\.tests\.ps1$','.ps1')|should -be $fileName
        (get-command $functionName).source |should -BeNullOrEmpty
    }
}

Describe 'Add-MFProjectRules rule sets' {
    It 'Should add every rule set but CLM by default' {
        $path = New-TestProject -Name 'both'
        Add-MFProjectRules -ModulePath $path
        Test-Path (Join-Path $path 'PSScriptAnalyzer/clm.psd1') | Should -Be $false
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/HelpExamples/HelpExamples.psm1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/ArrayAddition/ArrayAddition.psm1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/NestedFunctions/NestedFunctions.psm1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Suppressions/Suppressions.psm1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Placeholders/Placeholders.psm1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Pitfalls/Pitfalls.psm1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/ErrorHygiene/ErrorHygiene.psm1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Contract/Contract.psm1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/compatibility.psd1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Modernize/Modernize.psm1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/DynamicCode/DynamicCode.psm1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Complexity/Complexity.psm1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Verbosity/Verbosity.psm1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/testRules/PesterIntegrity/PesterIntegrity.psm1') | Should -Be $true
    }
    It 'Should add a NestedFunctions rule module that exports its rule' {
        $path = New-TestProject -Name 'nestedContent'
        Add-MFProjectRules -ModulePath $path -RuleSet NestedFunctions
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $path 'PSScriptAnalyzer/rules/NestedFunctions/NestedFunctions.psm1'), [ref]$null, [ref]$null)
        $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Should -Contain 'Measure-MFNestedFunction'
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/ArrayAddition') | Should -Be $false
    }
    It 'Should add an ArrayAddition rule module that exports its rule' {
        $path = New-TestProject -Name 'arrayContent'
        Add-MFProjectRules -ModulePath $path -RuleSet ArrayAddition
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $path 'PSScriptAnalyzer/rules/ArrayAddition/ArrayAddition.psm1'), [ref]$null, [ref]$null)
        $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Should -Contain 'Measure-MFArrayAddition'
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/HelpExamples') | Should -Be $false
    }
    It 'Should add only the rule set asked for' {
        $path = New-TestProject -Name 'clmOnly'
        Add-MFProjectRules -ModulePath $path -RuleSet CLM
        Test-Path (Join-Path $path 'PSScriptAnalyzer/clm.psd1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules') | Should -Be $false
    }
    It 'Should add a CLM settings file PSScriptAnalyzer can read' {
        $path = New-TestProject -Name 'clmContent'
        Add-MFProjectRules -ModulePath $path -RuleSet CLM
        (Import-PowerShellDataFile (Join-Path $path 'PSScriptAnalyzer/clm.psd1')).IncludeRules | Should -Contain 'PSUseConstrainedLanguageMode'
    }
    It 'Should add a HelpExamples rule module that exports its rule' {
        $path = New-TestProject -Name 'helpContent'
        Add-MFProjectRules -ModulePath $path -RuleSet HelpExamples
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $path 'PSScriptAnalyzer/rules/HelpExamples/HelpExamples.psm1'), [ref]$null, [ref]$null)
        $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Should -Contain 'Measure-MFHelpExample'
    }
    It 'Should keep an existing rule file without -Force' {
        $path = New-TestProject -Name 'keep' -Folders 'PSScriptAnalyzer'
        'custom' | Set-Content (Join-Path $path 'PSScriptAnalyzer/clm.psd1')
        Add-MFProjectRules -ModulePath $path -RuleSet CLM
        Get-Content (Join-Path $path 'PSScriptAnalyzer/clm.psd1') | Should -Be 'custom'
    }
    It 'Should replace an existing rule file with -Force' {
        $path = New-TestProject -Name 'force' -Folders 'PSScriptAnalyzer'
        'custom' | Set-Content (Join-Path $path 'PSScriptAnalyzer/clm.psd1')
        Add-MFProjectRules -ModulePath $path -RuleSet CLM -Force
        Get-Content (Join-Path $path 'PSScriptAnalyzer/clm.psd1') -Raw | Should -Match 'PSUseConstrainedLanguageMode'
    }
    It 'Should name each set it added, with no -RuleSet, when the project already had rule sets' {
        $path = New-TestProject -Name 'cameBack'
        Add-MFProjectRules -ModulePath $path -WarningAction SilentlyContinue
        Remove-Item -LiteralPath (Join-Path $path 'PSScriptAnalyzer/compatibility.psd1'), (Join-Path $path 'PSScriptAnalyzer/rules/Verbosity') -Recurse
        Add-MFProjectRules -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        @($warned).Where({ "$_" -like 'Added the rule sets*' }) | Should -Be "Added the rule sets this project didn't have: Compatibility, Verbosity. If it had removed one on purpose, Remove-MFProjectRules -RuleSet takes it out again, and keeps it out"
    }
    It 'Should leave out a set the project''s settings record as removed, naming it, and add it when it''s named' {
        $path = New-TestProject -Name 'recorded'
        [PSCustomObject]@{ moduleName = 'Recorded'; removedProjectRules = [string[]]@('Verbosity') } | Export-Clixml -Path (Join-Path $path 'moduleForgeConfig.xml')
        Add-MFProjectRules -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        @($warned).Where({ "$_" -like 'Left out*' }) | Should -Be 'Left out Verbosity, as Remove-MFProjectRules took it out of this project. Add-MFProjectRules -RuleSet Verbosity adds it back'
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Verbosity') | Should -Be $false
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Complexity/Complexity.psm1') | Should -Be $true

        Add-MFProjectRules -ModulePath $path -RuleSet Verbosity
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/Verbosity/Verbosity.psm1') | Should -Be $true
        $config = Import-Clixml (Join-Path $path 'moduleForgeConfig.xml')
        $config.removedProjectRules | Should -BeNullOrEmpty
        $config.moduleName | Should -Be 'Recorded'
    }
    It 'Should not say CLM was left out when it''s recorded as removed, as it''s only added by name' {
        $path = New-TestProject -Name 'recordedClm'
        [PSCustomObject]@{ moduleName = 'Recorded'; removedProjectRules = [string[]]@('CLM') } | Export-Clixml -Path (Join-Path $path 'moduleForgeConfig.xml')
        Add-MFProjectRules -ModulePath $path -WarningVariable warned -WarningAction SilentlyContinue
        @($warned).Where({ "$_" -like 'Left out*' }) | Should -BeNullOrEmpty
        Test-Path (Join-Path $path 'PSScriptAnalyzer/clm.psd1') | Should -Be $false
    }
    It 'Should not name the sets it added to a project that had none, or that -RuleSet asked for' {
        $path = New-TestProject -Name 'firstSets'
        Add-MFProjectRules -ModulePath $path -WarningVariable first -WarningAction SilentlyContinue
        Add-MFProjectRules -ModulePath $path -RuleSet CLM -Force -WarningVariable asked -WarningAction SilentlyContinue
        @(@($first) + @($asked)).Where({ "$_" -like 'Added the rule sets*' }) | Should -BeNullOrEmpty
    }
    It 'Should have SecretsScan findings fail the check in a new project nobody has chosen for: <Name>' -ForEach @(
        @{ Name = 'New'; Config = @{ projectRulesMustPass = $null }; Splat = @{}; Expected = 'SecretsScan' }
        @{ Name = 'NewWithoutSecrets'; Config = @{ projectRulesMustPass = $null }; Splat = @{ RuleSet = 'Pitfalls' }; Expected = $null }
        @{ Name = 'ChoseNone'; Config = @{ projectRulesMustPass = [string[]]@() }; Splat = @{}; Expected = $null }
        @{ Name = 'BeforeTheSetting'; Config = @{}; Splat = @{}; Expected = $null }
    ) {
        $path = New-TestProject -Name "mustPass$Name"
        [PSCustomObject](@{ moduleName = 'MustPass' } + $Config) | Export-Clixml -Path (Join-Path $path 'moduleForgeConfig.xml')
        Add-MFProjectRules -ModulePath $path @Splat -WarningAction SilentlyContinue
        $saved = Import-Clixml (Join-Path $path 'moduleForgeConfig.xml')
        @($saved.projectRulesMustPass | Where-Object { $_ }) | Should -Be @($Expected | Where-Object { $_ })
        $saved.moduleName | Should -Be 'MustPass'
    }
    It 'Should not change what must pass in a project that already has rule sets' {
        $path = New-TestProject -Name 'mustPassLater'
        [PSCustomObject]@{ projectRulesMustPass = $null } | Export-Clixml -Path (Join-Path $path 'moduleForgeConfig.xml')
        Add-MFProjectRules -ModulePath $path -RuleSet Pitfalls -WarningAction SilentlyContinue
        Add-MFProjectRules -ModulePath $path -RuleSet SecretsScan -WarningAction SilentlyContinue
        (Import-Clixml (Join-Path $path 'moduleForgeConfig.xml')).projectRulesMustPass | Should -BeNullOrEmpty
    }
    It 'Should add the project scripts the workflow calls' {
        $path = New-TestProject -Name 'scripts'
        Add-MFProjectRules -ModulePath $path
        Test-Path (Join-Path $path 'scripts/Invoke-MFProjectRules.ps1') | Should -Be $true
    }
    It 'Should throw when there is no ModuleForge config' {
        $path = Join-Path $TestDrive 'noConfig'
        $null = New-Item -ItemType Directory -Path $path
        { Add-MFProjectRules -ModulePath $path } | Should -Throw '*No Moduleforge Config File found*'
    }
    It 'Should reject an unknown rule set' {
        $path = New-TestProject -Name 'unknown'
        { Add-MFProjectRules -ModulePath $path -RuleSet Bogus } | Should -Throw "*parameter 'RuleSet'*"
    }
}

Describe 'Add-MFProjectRules enables the workflow' {
    It 'Should rename the GitHub example workflow, keeping its content' {
        $path = New-TestProject -Name 'ghExample' -Folders '.github/workflows'
        'name: my edited example' | Set-Content (Join-Path $path '.github/workflows/projectRules.yml.example')
        Add-MFProjectRules -ModulePath $path
        Test-Path (Join-Path $path '.github/workflows/projectRules.yml.example') | Should -Be $false
        Get-Content (Join-Path $path '.github/workflows/projectRules.yml') | Should -Be 'name: my edited example'
    }
    It 'Should add the GitHub workflow when there is no example' {
        $path = New-TestProject -Name 'ghNoExample' -Folders '.github/workflows'
        Add-MFProjectRules -ModulePath $path
        Get-Content (Join-Path $path '.github/workflows/projectRules.yml') -Raw | Should -Match 'Invoke-MFProjectRules'
    }
    It 'Should enable the Azure DevOps pipeline too' {
        $path = New-TestProject -Name 'azd' -Folders '.azuredevops/pipelines'
        Add-MFProjectRules -ModulePath $path
        Test-Path (Join-Path $path '.azuredevops/pipelines/projectRules.yml') | Should -Be $true
    }
    It 'Should leave an enabled workflow alone without -Force' {
        $path = New-TestProject -Name 'ghEnabled' -Folders '.github/workflows'
        'name: mine' | Set-Content (Join-Path $path '.github/workflows/projectRules.yml')
        Add-MFProjectRules -ModulePath $path
        Get-Content (Join-Path $path '.github/workflows/projectRules.yml') | Should -Be 'name: mine'
    }
    It 'Should not take a .github folder with no workflows, such as one for scripts, as a GitHub project' {
        $path = New-TestProject -Name 'ghScriptsOnly' -Folders '.github/scripts','.azuredevops/pipelines'
        Add-MFProjectRules -ModulePath $path
        Test-Path (Join-Path $path '.github/workflows') | Should -Be $false
        Test-Path (Join-Path $path '.azuredevops/pipelines/projectRules.yml') | Should -Be $true
    }
    It 'Should not create a CI folder that is not there' {
        $path = New-TestProject -Name 'noCi'
        Add-MFProjectRules -ModulePath $path -WarningVariable warned
        Test-Path (Join-Path $path '.github') | Should -Be $false
        Test-Path (Join-Path $path '.azuredevops') | Should -Be $false
        "$warned" | Should -Match 'Invoke-MFProjectRules'
    }
}

Describe 'Add-MFProjectRules rules run with Project Rules' {
    It 'Should find a function with no help example' {
        $path = New-TestProject -Name 'endToEnd' -Folders 'source/functions'
        Add-MFProjectRules -ModulePath $path -RuleSet HelpExamples
        'function Get-NoExample { param() 1 }' | Set-Content (Join-Path $path 'source/functions/Get-NoExample.ps1')
        $findings = Invoke-ScriptAnalyzer -Path (Join-Path $path 'source') -Recurse -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/HelpExamples') -IncludeRule 'Measure-MFHelpExample'
        $findings.RuleName | Should -Contain 'Measure-MFHelpExample'
    }
    It 'Should check functions in source/public as well' {
        $path = New-TestProject -Name 'endToEndPublic' -Folders 'source/public'
        Add-MFProjectRules -ModulePath $path -RuleSet HelpExamples
        'function Get-NoExample { param() 1 }' | Set-Content (Join-Path $path 'source/public/Get-NoExample.ps1')
        $findings = Invoke-ScriptAnalyzer -Path (Join-Path $path 'source/public/Get-NoExample.ps1') -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/HelpExamples') -IncludeRule 'Measure-MFHelpExample'
        $findings.RuleName | Should -Contain 'Measure-MFHelpExample'
    }
    It 'Should not check private functions in a project stored under a folder named functions' {
        $path = New-TestProject -Name 'functions' -Folders 'source/private'
        Add-MFProjectRules -ModulePath $path -RuleSet HelpExamples
        'function Get-Helper { param() 1 }' | Set-Content (Join-Path $path 'source/private/Get-Helper.ps1')
        $findings = Invoke-ScriptAnalyzer -Path (Join-Path $path 'source/private/Get-Helper.ps1') -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/HelpExamples') -IncludeRule 'Measure-MFHelpExample'
        $findings | Should -BeNullOrEmpty
    }
}

Describe 'HelpExamples rule for the parameters an example uses' {
    BeforeAll {
        $path = New-TestProject -Name 'exampleParameters' -Folders 'source/private'
        Add-MFProjectRules -ModulePath $path -RuleSet HelpExamples
        $fixture = @'
function Get-Widget {
    <#
        .SYNOPSIS
            Gets a widget.
        .EXAMPLE
            Get-Widget -Name 'a' -Verbose
        .EXAMPLE
            PS C:\> Get-Widget -Nam 'a' -Id 2 -WhatIf
        .EXAMPLE
            Get-Widget -Colour 'red'
        .EXAMPLE
            'a' | Get-Widget -Size 3
    #>
    [CmdletBinding()]
    param(
        [Alias('Id')]
        [string]$Name,
        [string]$Color
    )
    $Name
}
function Get-Gadget {
    <#
        .SYNOPSIS
            Gets a gadget, with dynamic parameters this can't see.
        .EXAMPLE
            Get-Gadget -Anything
    #>
    [CmdletBinding()]
    param()
    dynamicparam { $null }
    end { 1 }
}
'@
        $fixture | Set-Content (Join-Path $path 'source/private/Get-Widget.ps1')
        $findings = @(Invoke-ScriptAnalyzer -Path (Join-Path $path 'source/private/Get-Widget.ps1') -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/HelpExamples') -IncludeRule 'Measure-MFHelpExampleParameter')
    }
    It 'Should report a parameter the function does not have, naming the example' {
        @($findings.Message | Where-Object { $_.Contains('Example 3') -and $_.Contains('-Colour') }).Count | Should -Be 1
        @($findings.Message | Where-Object { $_.Contains('Example 4') -and $_.Contains('-Size') }).Count | Should -Be 1
    }
    It 'Should accept parameters, aliases, shortened names and common parameters' {
        $findings.Message | Where-Object { $_.Contains('Example 1') -or $_.Contains('Example 2') } | Should -BeNullOrEmpty
    }
    It 'Should leave alone a function with dynamic parameters' {
        $findings.Message | Where-Object { $_.Contains('Get-Gadget') } | Should -BeNullOrEmpty
        $findings.Count | Should -Be 2
    }
    It 'Should be quiet when it is suppressed by name' {
        $suppressed = "[Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFHelpExampleParameter', '')]`nparam()`n" + $fixture
        $suppressed | Set-Content (Join-Path $path 'source/private/Get-Suppressed.ps1')
        Invoke-ScriptAnalyzer -Path (Join-Path $path 'source/private/Get-Suppressed.ps1') -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/HelpExamples') -IncludeRule 'Measure-MFHelpExampleParameter' | Should -BeNullOrEmpty
    }
}

Describe 'ArrayAddition rule' {
    BeforeAll {
        $path = New-TestProject -Name 'arrayAddition' -Folders 'source/functions'
        Add-MFProjectRules -ModulePath $path -RuleSet ArrayAddition
        $fixture = @'
function Get-LoopAdd {
    $results = @()
    foreach($item in 1..3){ $results += $item }
    $results
}
function Get-PipelineAdd {
    $piped = @()
    1..3 | ForEach-Object { $piped += $_ }
    $piped
}
function Get-TypedParamAdd {
    param([string[]]$Names)
    $Names += 'extra'
    $Names
}
function Get-TypedAdd {
    [array]$typed = Get-Item .
    while($false){ $typed += 1 }
}
function Get-NumberAdd {
    $count = 0
    foreach($item in 1..3){ $count += $item }
    $text = ''
    $text += 'a'
    $count
}
function Get-ListAdd {
    $list = [System.Collections.Generic.List[int]]::new()
    foreach($item in 1..3){ $list.Add($item) }
    $list
}
function Get-OtherScope {
    $elsewhere += 1
}
function Get-Collected {
    $elsewhere = @()
    $elsewhere = foreach($item in 1..3){ $item }
    $elsewhere
}
'@
        $fixturePath = Join-Path $path 'source/functions/Fixture.ps1'
        $fixture | Set-Content $fixturePath
        $findings = @(Invoke-ScriptAnalyzer -Path $fixturePath -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/ArrayAddition') -IncludeRule 'Measure-MFArrayAddition')
        $lines = ($fixture -split "`r?`n")
        $findingFor = { param($text) $findings | Where-Object { $lines[$_.Line - 1] -like "*$text*" } }
    }
    It 'Should warn about += on an array in a foreach loop' {
        $finding = & $findingFor '$results += $item'
        $finding | Should -HaveCount 1
        "$($finding.Severity)" | Should -Be 'Warning'
        $finding.Message | Should -Match 'Generic\.List'
    }
    It 'Should warn about += on an array in a ForEach-Object block' {
        "$((& $findingFor '$piped += $_').Severity)" | Should -Be 'Warning'
    }
    It 'Should report += on an array parameter outside a loop as Information' {
        "$((& $findingFor "`$Names += 'extra'").Severity)" | Should -Be 'Information'
    }
    It 'Should warn about += on an [array] typed variable in a while loop' {
        "$((& $findingFor '$typed += 1').Severity)" | Should -Be 'Warning'
    }
    It 'Should not report += on a number or a string' {
        & $findingFor '$count +=' | Should -BeNullOrEmpty
        & $findingFor '$text +=' | Should -BeNullOrEmpty
    }
    It 'Should not report a variable that only another function sets up as an array' {
        & $findingFor '$elsewhere += 1' | Should -BeNullOrEmpty
    }
    It 'Should report only the four array additions' {
        $findings | Should -HaveCount 4
    }
}

Describe 'CrossPlatform rule' {
    BeforeAll {
        $path = New-TestProject -Name 'crossPlatform' -Folders 'source/functions','source/resource'
        'data' | Set-Content (Join-Path $path 'source/resource/data.txt')
        Add-MFProjectRules -ModulePath $path -RuleSet CrossPlatform
        $fixture = @'
function Get-Paths {
    $a = "$root\source"
    $u = "$script:root\notes"
    $w = '/tmp/build'
    $y = '/api/v1/users'
    $b = '.\notes\file.txt'
    $c = 'C:\Temp\out.log'
    $d = Join-Path $root 'source\functions'
    $e = $full.Split('\')
    $f = $full.Replace('\','/')
    $g = $text -replace '\d+\.\d+', 'x'
    $h = $text -match '^\w+\\\w+$'
    $i = Join-Path $root 'source/functions'
    $j = Select-String -Path $root -Pattern 'a\b'
}
function Get-Environment {
    $k = $env:USERPROFILE
    $l = $env:TEMP
    $m = ${env:ProgramFiles(x86)}
    $n = $HOME
    $v = $env:USER
    $o = $env:PATH -split ';'
    $p = $env:PATH -split [IO.Path]::PathSeparator
    $x = $env:PATH -split ':'
    $env:PATH = "$tools;$env:PATH"
    $env:PSModulePath = "$extra;$env:PSModulePath"
}
function Get-Commands {
    Get-CimInstance Win32_OperatingSystem
    Get-Service -Name 'thing'
    Resolve-DnsName example.com
    ls
    Get-ChildItem
    Import-Module ActiveDirectory
    Get-ItemProperty 'HKLM:\SOFTWARE\Thing'
    git.exe status
    cmd /c dir
    git status
    grep 'launch' $root
}
function Get-Guarded {
    if($IsWindows){ $q = $env:APPDATA }
    if($IsLinux){ chmod +x $root }
}
function Get-EarlyGuard {
    if(!$IsWindows){ throw 'Windows only' }
    Get-Acl -Path $root
}
function Get-CarriesOn {
    if($IsWindows){ $z = 'windows' }
    $aa = $env:LOCALAPPDATA
}
function Get-Resource {
    $r = Get-Content (Join-Path $PSScriptRoot 'Resource' 'data.txt')
    $s = Get-Content (Join-Path $PSScriptRoot 'resource' 'data.txt')
    $webAddress = 'See https://example.com/Resource/data.txt for more'
}
function Get-Suppressed {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFCrossPlatformEnvironmentVariable', '', Justification = 'Windows only')]
    param()
    $t = $env:COMPUTERNAME
    Get-HotFix
}
$ab = $env:WINDIR
'@
        $fixturePath = Join-Path $path 'source/functions/Fixture.ps1'
        $fixture | Set-Content $fixturePath
        $findings = @(Invoke-ScriptAnalyzer -Path $fixturePath -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/CrossPlatform') -IncludeRule 'Measure-MFCrossPlatform*' -ErrorVariable analyzerErrors -ErrorAction SilentlyContinue)
        $lines = ($fixture -split "`r?`n")
        #Case-sensitive, so 'resource' and 'Resource' are different lines
        $findingFor = { param($text) $findings | Where-Object { $lines[$_.Line - 1] -clike "*$text*" } }
        #The check a line was reported for, from its rule name, and how severely, as 'Check:Severity'
        $reportFor = { param($text) (& $findingFor $text).ForEach{ "$($_.RuleName -replace '^Measure-MFCrossPlatform',''):$($_.Severity)" } }
    }
    It 'Should add a CrossPlatform rule module with a rule for each check' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $path 'PSScriptAnalyzer/rules/CrossPlatform/CrossPlatform.psm1'), [ref]$null, [ref]$null)
        $rules = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Where-Object { $_ -like 'Measure-*' }
        $rules | Should -Be @('Path','PathSeparator','EnvironmentVariable','Command','Registry','Exe','FileNameCase').ForEach{ "Measure-MFCrossPlatform$_" }
    }
    It 'Should run without errors, including the suppression' {
        $analyzerErrors | Should -BeNullOrEmpty
    }
    It 'Should warn about \ as a path separator, and Linux and macOS folders' {
        & $reportFor '$a = ' | Should -Be 'Path:Warning'
        & $reportFor '$u = ' | Should -Be 'Path:Warning'
        & $reportFor '$w = ' | Should -Be 'Path:Warning'
        (& $findingFor '$w = ').Message | Should -Match 'Windows doesn''t have it'
        & $reportFor '$b = ' | Should -Be 'Path:Warning'
        & $reportFor '$c = ' | Should -Be 'Path:Warning'
        & $reportFor '$d = ' | Should -Be 'Path:Warning'
        & $reportFor '$e = ' | Should -Be 'Path:Warning'
        (& $findingFor '$a = ').Message | Should -Match 'Join-Path'
    }
    It 'Should not report replacing \ with /, regular expressions, a -Pattern, or / in a path' {
        foreach($line in '$f = ','$g = ','$h = ','$i = ','$j = ','$y = ')
        {
            & $findingFor $line | Should -BeNullOrEmpty -Because $line
        }
    }
    It 'Should warn about environment variables only one platform sets, and suggest what to use' {
        & $reportFor '$k = ' | Should -Be 'EnvironmentVariable:Warning'
        (& $findingFor '$k = ').Message | Should -Match '\$HOME'
        (& $findingFor '$l = ').Message | Should -Match 'GetTempPath'
        (& $findingFor '$m = ').Message | Should -Match 'PROGRAMFILES\(X86\)'
        & $findingFor '$n = ' | Should -BeNullOrEmpty
        & $reportFor '$v = ' | Should -Be 'EnvironmentVariable:Warning'
        (& $findingFor '$v = ').Message | Should -Match 'only set on Linux and macOS.*UserName'
    }
    It 'Should warn about splitting or setting the PATH lists with ; or :' {
        & $reportFor '$o = ' | Should -Be 'PathSeparator:Warning'
        & $reportFor '$env:PSModulePath = ' | Should -Be 'PathSeparator:Warning'
        & $findingFor '$p = ' | Should -BeNullOrEmpty
        & $reportFor '$x = ' | Should -Be 'PathSeparator:Warning'
        (& $findingFor '$x = ').Message | Should -Match "Windows separates them with ';'"
        & $reportFor '$env:PATH = ' | Should -Be 'PathSeparator:Warning'
    }
    It 'Should warn about Windows-only commands, modules and aliases' {
        & $reportFor 'Get-CimInstance' | Should -Be 'Command:Warning'
        & $reportFor "Get-Service -Name 'thing'" | Should -Be 'Command:Warning'
        (& $findingFor 'Resolve-DnsName').Message | Should -Match 'GetHostAddresses'
        (& $findingFor '    ls').Message | Should -Match 'Get-ChildItem'
        & $reportFor 'Import-Module ActiveDirectory' | Should -Be 'Command:Warning'
        & $findingFor 'Get-ChildItem' | Where-Object { $lines[$_.Line - 1].Trim() -eq 'Get-ChildItem' } | Should -BeNullOrEmpty
    }
    It 'Should warn about registry paths, .exe, and tools only one platform has' {
        & $reportFor 'HKLM:' | Should -Be 'Registry:Warning'
        (& $findingFor 'HKLM:').Message | Should -Match 'Keep it inside an \$IsWindows check, or keep the setting in a file'
        & $reportFor 'git.exe status' | Should -Be 'Exe:Warning'
        & $reportFor 'cmd /c dir' | Should -Be 'Exe:Warning'
        & $reportFor "grep 'launch'" | Should -Be 'Exe:Warning'
        (& $findingFor "grep 'launch'").Message | Should -Match 'Select-String'
        & $findingFor 'git status' | Where-Object { $lines[$_.Line - 1].Trim() -eq 'git status' } | Should -BeNullOrEmpty
    }
    It 'Should report code that a platform check, such as $IsWindows or $IsLinux, might guard as Information' {
        & $reportFor '$q = ' | Should -Be 'EnvironmentVariable:Information'
        & $reportFor 'Get-Acl' | Should -Be 'Command:Information'
        & $reportFor 'chmod +x' | Should -Be 'Exe:Information'
    }
    It 'Should not treat an earlier platform check that carries on as guarding the code after it' {
        & $reportFor '$aa = ' | Should -Be 'EnvironmentVariable:Warning'
        & $reportFor '$ab = ' | Should -Be 'EnvironmentVariable:Warning' -Because 'a check that throws inside another function does not guard the file'
        (& $findingFor '$q = ').Message | Should -Match 'might only run on some platforms'
        (& $findingFor '$q = ').Message | Should -Match 'nothing needs changing: this is listed for review$'
    }
    It 'Should warn about a path whose case does not match the project' {
        & $reportFor "'Resource'" | Should -Be 'FileNameCase:Warning'
        (& $findingFor "'Resource'").Message | Should -Match "'Resource' is 'resource'"
        & $findingFor "'resource'" | Should -BeNullOrEmpty
    }
    It 'Should not take a web address for a path, though its folders look like the project''s' {
        & $findingFor '$webAddress = ' | Should -BeNullOrEmpty
    }
    It 'Should leave the folders the build reads code from out for the module''s code, and keep them for its tests' {
        #A project of its own, as each project's names are kept for a minute
        $areas = New-TestProject -Name 'crossPlatformAreas' -Folders 'source/functions/lists', 'source/resource/Templates'
        Add-MFProjectRules -ModulePath $areas -RuleSet CrossPlatform
        $code = Join-Path $areas 'source/functions/lists/Get-List.ps1'
        Set-Content -LiteralPath $code -Value "function Get-List { Join-Path `$HOME 'Lists'; Join-Path `$PSScriptRoot 'templates' }"
        $test = Join-Path $areas 'source/functions/lists/Get-List.Tests.ps1'
        Set-Content -LiteralPath $test -Value "Describe 'Get-List' { BeforeAll { . (Join-Path `$PSScriptRoot '../Lists/Get-List.ps1') } }"
        $rules = Join-Path $areas 'PSScriptAnalyzer/rules/CrossPlatform'
        $inCode = @(Invoke-ScriptAnalyzer -Path $code -CustomRulePath $rules -IncludeRule 'Measure-MFCrossPlatformFileNameCase')
        $inCode.Message | Should -Be "'templates' is 'Templates' in the project. File names are case-sensitive on Linux, so it won't be found there. Match the case"
        $inTest = @(Invoke-ScriptAnalyzer -Path $test -CustomRulePath $rules -IncludeRule 'Measure-MFCrossPlatformFileNameCase')
        $inTest.Message | Should -Be "'Lists' is 'lists' in the project. File names are case-sensitive on Linux, so it won't be found there. Match the case"
    }
    It 'Should not report a check the function suppresses, and still report the others' {
        & $findingFor '$t = ' | Should -BeNullOrEmpty
        & $reportFor 'Get-HotFix' | Should -Be 'Command:Warning'
    }
    It 'Should report only what the fixture expects' {
        $findings | Should -HaveCount 31
    }
}

Describe 'SecretsScan rule' {
    BeforeAll {
        $path = New-TestProject -Name 'secretsScan' -Folders 'source/functions'
        Add-MFProjectRules -ModulePath $path -RuleSet SecretsScan
        #Fake secrets, put together here so this public repository never holds one in the shape a secret scanner looks for
        $fake = @{
            GitHub   = 'gh' + 'p_' + ('Ab1' * 12)
            Aws      = 'AK' + 'IA' + 'Z7Q4X9W2V6T3R8P5'
            NuGet    = 'oy' + '2' + ('a1b2c3d4e5' * 5).Substring(0,43)
            Jwt      = 'ey' + 'JhbGciOiJIUzI1NiJ9' + '.ey' + 'JzdWIiOiIxMjM0NSJ9' + '.' + 'c2lnbmF0dXJlLXZhbHVl'
            PemStart = '-----BEGIN ' + 'RSA PRIVATE KEY-----'
            PemBody  = 'MIIEow' + ('IBAAKCAQEAvB3' * 5)
            Account  = 'AccountKey=' + ('Zm9vYmFy' * 11)
            Password = 'Pass' + 'word=' + 'Sup3rS' + 'ecret!'
            Web      = 'https' + '://svc-build:' + 'Sup3rS' + 'ecret9' + '@feed.contoso.com/nuget'
        }
        $fixture = @"
function Get-Secrets {
    `$a = '$($fake.GitHub)'
    # the deploy key is $($fake.Aws)
    `$b = "$($fake.PemStart)``n$($fake.PemBody)"
    Publish-PSResource -Path . -ApiKey $($fake.NuGet)
    `$c = 'DefaultEndpointsProtocol=https;AccountName=thing;$($fake.Account)'
    `$d = 'Server=db;User Id=sa;$($fake.Password)'
    `$e = '$($fake.Jwt)'
    `$password = 'Hunter2Hunter2'
    `$GitHubToken = '$($fake.GitHub)'
    `$settings = @{ ClientSecret = 'Zx9-q8Lm2' }
    `$secure = ConvertTo-SecureString -String 'Pl4inText!' -AsPlainText -Force
    `$tokenType = 'Bearer'
    `$f = 'your-password'
    `$apiKey = `$env:API_KEY
    `$pwd = 'C:\work'
    `$g = 'ghp_short'
    # a header on its own isn't a key: $($fake.PemStart)
    `$h = '$($fake.Web)'
    `$i = "https://build:`$(`$env:FEED_TOKEN)@feed.contoso.com/nuget"
    `$j = 'https://{0}:{1}@feed.contoso.com' -f 'build', `$env:FEED_TOKEN
    # such as https://user:password@feed.contoso.com, or https://feed.contoso.com:8080/a@b
    `$k = 'https://build:$($fake.GitHub)@github.com/contoso/thing'
}
function Connect-Thing {
    param([string]`$ApiKey = 'k3y-v4lue-123')
}
function Get-Suppressed {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFSecretsScanPassword', '', Justification = 'A test value')]
    param()
    `$password = 'Hunter3Hunter3'
}
"@
        $fixturePath = Join-Path $path 'source/functions/Fixture.ps1'
        $fixture | Set-Content $fixturePath
        $findings = @(Invoke-ScriptAnalyzer -Path $fixturePath -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/SecretsScan') -IncludeRule 'Measure-MFSecretsScan*' -ErrorVariable analyzerErrors -ErrorAction SilentlyContinue)
        $lines = ($fixture -split "`r?`n")
        #A literal, case-sensitive match, as fixture lines hold [ ] and other wildcard characters
        $findingFor = { param($text) $findings | Where-Object { $lines[$_.Line - 1].Contains($text) } }
        $reportFor = { param($text) (& $findingFor $text).ForEach{ "$($_.RuleName -replace '^Measure-MFSecretsScan',''):$($_.Severity)" } }
    }
    It 'Should add a SecretsScan rule module with a rule for each check' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $path 'PSScriptAnalyzer/rules/SecretsScan/SecretsScan.psm1'), [ref]$null, [ref]$null)
        $rules = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Where-Object { $_ -like 'Measure-*' }
        $rules | Should -Be @('Token','PrivateKey','ConnectionString','Password').ForEach{ "Measure-MFSecretsScan$_" }
    }
    It 'Should run without errors, including the suppression' {
        $analyzerErrors | Should -BeNullOrEmpty
    }
    It 'Should report tokens and API keys as Errors, in strings, comments and bare arguments' {
        & $reportFor '$a = ' | Should -Be 'Token:Error'
        & $reportFor 'the deploy key' | Should -Be 'Token:Error'
        & $reportFor 'Publish-PSResource' | Should -Be 'Token:Error'
        & $reportFor '$e = ' | Should -Be 'Token:Error'
        (& $findingFor '$a = ').Message | Should -Match 'GitHub token'
        (& $findingFor 'the deploy key').Message | Should -Match 'AWS access key'
        (& $findingFor 'Publish-PSResource').Message | Should -Match 'PowerShell Gallery API key'
    }
    It 'Should never show the secret in the message' {
        foreach($value in $fake.GitHub,$fake.Aws,$fake.NuGet,$fake.Jwt,'Hunter2Hunter2',($fake.Web -split '[:@]')[2])
        {
            $findings.Message -join "`n" | Should -Not -BeLike "*$value*"
        }
        #Not even how it starts, as that's part of a password too
        (& $findingFor '$a = ').Message | Should -BeLike 'GitHub token in the code (40 characters)*'
        (& $findingFor "`$password = 'Hunter2").Message | Should -BeLike '*(14 characters)*'
        $findings.Message -join "`n" | Should -Not -Match 'starting|Hunt|Zx9-'
    }
    It 'Should report a private key, but not a header on its own' {
        & $reportFor '$b = ' | Should -Be 'PrivateKey:Error'
        & $findingFor "isn't a key" | Should -BeNullOrEmpty
    }
    It 'Should report secrets in connection strings: keys as Errors, passwords as Warnings' {
        & $reportFor '$c = ' | Should -Be 'ConnectionString:Error'
        & $reportFor '$d = ' | Should -Be 'ConnectionString:Warning'
    }
    It 'Should warn about a password in a web address, but not one filled in at runtime, an example or a port' {
        & $reportFor '$h = ' | Should -Be 'ConnectionString:Warning'
        (& $findingFor '$h = ').Message | Should -BeLike '*password in a web address*'
        foreach($text in '$i = ','$j = ','such as https'){ & $findingFor $text | Should -BeNullOrEmpty }
        #A token there is reported once, as what it is
        & $reportFor '$k = ' | Should -Be 'Token:Error'
    }
    It 'Should warn about literal values given to something named like a secret' {
        & $reportFor "`$password = 'Hunter2" | Should -Be 'Password:Warning'
        & $reportFor 'ClientSecret' | Should -Be 'Password:Warning'
        & $reportFor 'ConvertTo-SecureString' | Should -Be 'Password:Warning'
        & $reportFor 'param([string]$ApiKey' | Should -Be 'Password:Warning'
    }
    It 'Should report a known token once, as what it is, not again as a password' {
        & $reportFor '$GitHubToken = ' | Should -Be 'Token:Error'
    }
    It 'Should not report <case>' -ForEach @(
        @{ case = 'a name that only starts like a secret'; text = '$tokenType = ' }
        @{ case = 'a placeholder'; text = '$f = ' }
        @{ case = 'a value read from the environment'; text = '$apiKey = ' }
        @{ case = '$pwd, the current folder'; text = '$pwd = ' }
        @{ case = 'something too short to be a token'; text = '$g = ' }
    ) {
        & $findingFor $text | Should -BeNullOrEmpty
    }
    It 'Should not report a check the function suppresses' {
        & $findingFor 'Hunter3' | Should -BeNullOrEmpty
    }
    It 'Should report only what the fixture expects' {
        $findings | Should -HaveCount 14
    }
}

Describe 'NestedFunctions rule' {
    BeforeAll {
        $path = New-TestProject -Name 'nestedFunctions' -Folders 'source/functions'
        Add-MFProjectRules -ModulePath $path -RuleSet NestedFunctions
        $fixture = @'
function Get-Outer {
    function innerHelper { 'inner' }
    if($true){
        function innerInIf { 'deeper' }
    }
    innerHelper
}
function Get-TwoLevels {
    function levelOne {
        function levelTwo { 2 }
        levelTwo
    }
    levelOne
}
function Get-JobHelper {
    Start-Job -ScriptBlock {
        function jobOnly { 'runs in the job' }
        jobOnly
    }
}
function Get-Suppressed {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFNestedFunction', '', Justification = 'Kept on purpose')]
    param()
    function keptOnPurpose { 'fine' }
    keptOnPurpose
}
function Get-Alone { 'no nesting' }
class Widget {
    [string] Describe() {
        function inMethod { 'in a method' }
        return (inMethod)
    }
}
'@
        $fixturePath = Join-Path $path 'source/functions/Fixture.ps1'
        $fixture | Set-Content $fixturePath
        $findings = @(Invoke-ScriptAnalyzer -Path $fixturePath -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/NestedFunctions') -IncludeRule 'Measure-MFNestedFunction')
        $findingFor = { param($name) $findings | Where-Object { $_.Message -match "^Function '$name' " } }
    }
    It 'Should warn about a function defined inside another' {
        $finding = & $findingFor 'innerHelper'
        $finding | Should -HaveCount 1
        "$($finding.Severity)" | Should -Be 'Warning'
        $finding.Message | Should -Match "inside 'Get-Outer'"
    }
    It 'Should warn about a function nested inside a statement in another function' {
        & $findingFor 'innerInIf' | Should -HaveCount 1
    }
    It 'Should name the closest function each nested function is inside' {
        (& $findingFor 'levelOne').Message | Should -Match "inside 'Get-TwoLevels'"
        (& $findingFor 'levelTwo').Message | Should -Match "inside 'levelOne'"
    }
    It 'Should warn about a function defined in a class method' {
        (& $findingFor 'inMethod').Message | Should -Match "inside 'Widget::Describe'"
    }
    It 'Should not report a function inside a script block' {
        & $findingFor 'jobOnly' | Should -BeNullOrEmpty
    }
    It 'Should not report a nested function the outer function suppresses' {
        & $findingFor 'keptOnPurpose' | Should -BeNullOrEmpty
    }
    It 'Should not report top-level functions' {
        $findings.Message | Should -Not -Match "'Get-(Outer|TwoLevels|JobHelper|Suppressed|Alone)' is defined inside"
    }
    It 'Should report only the five nested functions' {
        $findings | Should -HaveCount 5
    }
}

Describe 'HelpExamples rules for parameter help' {
    BeforeAll {
        $path = New-TestProject -Name 'parameterHelp' -Folders 'source/functions','source/private'
        Add-MFProjectRules -ModulePath $path -RuleSet HelpExamples
        $fixture = @'
function Get-Gizmo {
    <#
        .SYNOPSIS
            Gets a gizmo.
        .PARAMETER Name
            The gizmo's name.
        .PARAMETER Colour
            A parameter since renamed.
        .PARAMETER Id
            An entry by an alias.
        .EXAMPLE
            Get-Gizmo -Name 'a'
    #>
    [CmdletBinding()]
    param(
        [string]$Name,
        #Above it
        [string]$Above,
        [Parameter()]
        #Between its attributes
        [string]$Between,
        [string]$Undocumented, #After a comma, so the next parameter's
        [Alias('Id')]
        [string]$Key,
        [string]$Bare,
        [Parameter(DontShow)]
        [string]$Hidden,
        [string]$Last #After the last parameter
    )
    $Name
}
'@
        $publicPath = Join-Path $path 'source/functions/Get-Gizmo.ps1'
        $fixture | Set-Content $publicPath
        $privatePath = Join-Path $path 'source/private/Get-Gizmo.ps1'
        $fixture | Set-Content $privatePath
        $rulePath = Join-Path $path 'PSScriptAnalyzer/rules/HelpExamples'
        $public = @(Invoke-ScriptAnalyzer -Path $publicPath -CustomRulePath $rulePath -IncludeRule 'Measure-MFHelpParameter*')
        $private = @(Invoke-ScriptAnalyzer -Path $privatePath -CustomRulePath $rulePath -IncludeRule 'Measure-MFHelpParameter*')
    }
    It 'Should report a .PARAMETER entry for a parameter the function does not have, as the help writes it' {
        $unknown = @($public | Where-Object RuleName -eq 'Measure-MFHelpParameterUnknown')
        $unknown | Should -HaveCount 2
        @($unknown.Message | Where-Object { $_.Contains('entry for Colour,') -and $_.Contains('Rename it') }) | Should -HaveCount 1
    }
    It 'Should say when an entry uses an alias rather than the name' {
        @($public.Message | Where-Object { $_.Contains('-Id is an alias of -Key') }) | Should -HaveCount 1
    }
    It 'Should report a public parameter with no help' {
        $missing = @($public | Where-Object RuleName -eq 'Measure-MFHelpParameterMissing')
        $missing.Message | ForEach-Object { ($_ -split ' ')[1] } | Should -Be @('-Undocumented','-Bare')
    }
    It 'Should take a comment above a parameter, between its attributes, after a comma or after the last one as its help, as Get-Help does' {
        $public.Message | Where-Object { $_ -match '-(Above|Between|Key|Last) of' } | Should -BeNullOrEmpty
    }
    It 'Should leave alone a parameter marked DontShow' {
        $public.Message | Where-Object { $_.Contains('-Hidden') } | Should -BeNullOrEmpty
    }
    It 'Should check entries for parameters that are not there in private functions too, but not missing help' {
        @($private | Where-Object RuleName -eq 'Measure-MFHelpParameterUnknown') | Should -HaveCount 2
        @($private | Where-Object RuleName -eq 'Measure-MFHelpParameterMissing') | Should -HaveCount 0
    }
    It 'Should be quiet when each is suppressed by name' {
        $suppressed = "[Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFHelpParameterUnknown', '', Justification = 'Testing')]`n[Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFHelpParameterMissing', '', Justification = 'Testing')]`nparam()`n" + $fixture
        $suppressedPath = Join-Path $path 'source/functions/Get-Suppressed.ps1'
        $suppressed | Set-Content $suppressedPath
        Invoke-ScriptAnalyzer -Path $suppressedPath -CustomRulePath $rulePath -IncludeRule 'Measure-MFHelpParameter*' | Should -BeNullOrEmpty
    }
}

Describe 'Suppressions rule' {
    BeforeAll {
        $path = New-TestProject -Name 'suppressions' -Folders 'source/functions'
        Add-MFProjectRules -ModulePath $path -RuleSet Suppressions
        $fixture = @'
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
param()
function Get-NoReason {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '')]
    param()
}
function Get-Empty {
    [Diagnostics.CodeAnalysis.SuppressMessage('PSAvoidUsingWriteHost', '', Justification = '  ')]
    param()
}
function Get-Todo {
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'TODO')]
    param()
}
function Get-Reason {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Writes to the console for a person watching')]
    param()
}
function Get-Suppressed {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFSuppressionJustification', '', Justification = 'Kept to show it can be suppressed')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '')]
    param()
}
'@
        $fixturePath = Join-Path $path 'source/functions/Fixture.ps1'
        $fixture | Set-Content $fixturePath
        $findings = @(Invoke-ScriptAnalyzer -Path $fixturePath -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/Suppressions') -IncludeRule 'Measure-MFSuppressionJustification')
        $lines = ($fixture -split "`r?`n")
        $findingFor = { param($text) $findings | Where-Object { $lines[$_.Line - 1].Contains($text) } }
    }
    It 'Should add a Suppressions rule module that exports its rule' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $path 'PSScriptAnalyzer/rules/Suppressions/Suppressions.psm1'), [ref]$null, [ref]$null)
        $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Should -Be @('Measure-MFSuppressionJustification')
    }
    It 'Should warn about a suppression with no Justification, naming the rule and the function' {
        $finding = @($findings | Where-Object { $_.Message.Contains("in 'Get-NoReason'") })
        $finding | Should -HaveCount 1
        "$($finding.Severity)" | Should -Be 'Warning'
        $finding.Message | Should -Match "^The suppression of 'PSAvoidUsingWriteHost' in 'Get-NoReason' has no Justification\. First check whether the code can follow the rule instead"
    }
    It 'Should warn about one in the script itself, without naming a function' {
        (& $findingFor 'PSUseDeclaredVarsMoreThanAssignments').Message | Should -Match "^The suppression of 'PSUseDeclaredVarsMoreThanAssignments' has no Justification"
    }
    It 'Should warn about an empty Justification, and one that gives no reason' {
        (& $findingFor "Justification = '  '").Message | Should -Match 'has an empty Justification'
        (& $findingFor "Justification = 'TODO'").Message | Should -Match "gives no reason, 'TODO'"
        (& $findingFor "Justification = 'TODO'").Message | Should -Match 'take the suppression out\. If the exception is right, say why'
    }
    It 'Should accept a Justification that gives a reason' {
        & $findingFor 'for a person watching' | Should -BeNullOrEmpty
    }
    It 'Should not report a suppression the function suppresses this rule for' {
        $findings.Message | Where-Object { $_.Contains('Get-Suppressed') } | Should -BeNullOrEmpty
    }
    It 'Should report only what the fixture expects' {
        $findings | Should -HaveCount 4
    }
}

Describe 'Placeholders rules' {
    BeforeAll {
        $path = New-TestProject -Name 'placeholders' -Folders 'source/functions'
        Add-MFProjectRules -ModulePath $path -RuleSet Placeholders
        #Built from New-MFFunction's own template, so the test follows it if it changes
        $template = (Get-Content (Join-Path $sourcePath 'resource/newFunction/Function.ps1.txt') -Raw).Replace('{{Name}}', 'Get-Template').Replace('{{Author}}', 'Someone')
        $fixture = $template + @'

function Get-Stub {
    throw 'Not implemented yet'
}
function Get-NetStub {
    throw [System.NotImplementedException]::new()
}
function Get-RealError {
    param($Name)
    if(!$Name){ throw 'Name is required' }
    $Name
}
function Get-Empty {
    [CmdletBinding()]
    param()
}
function Get-Dots {
    ...
}
function Get-Marked {
    #TODO: handle more than one
    # FIXME(someone) the order is wrong
    $x = 1 # HACK: until the API is fixed
    #remove the TODO once it's done, which only mentions one
    # todo, in lower case
    $x
}
function Get-Done {
    <#
        .SYNOPSIS
            Gets a finished thing.
    #>
    param()
    Write-Verbose 'Getting it'
    'done'
}
function Get-Suppressed {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFPlaceholderNotImplemented', '', Justification = 'Kept to show it can be suppressed')]
    param()
    throw 'Not implemented'
}
'@
        $fixturePath = Join-Path $path 'source/functions/Fixture.ps1'
        $fixture | Set-Content $fixturePath
        $findings = @(Invoke-ScriptAnalyzer -Path $fixturePath -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/Placeholders') -IncludeRule 'Measure-MFPlaceholder*' -ErrorVariable analyzerErrors -ErrorAction SilentlyContinue)
        $lines = ($fixture -split "`r?`n")
        $reportFor = { param($text) ($findings | Where-Object { $lines[$_.Line - 1].Contains($text) }).ForEach{ "$($_.RuleName -replace '^Measure-MFPlaceholder',''):$($_.Severity)" } }
        $rule = { param($name) @($findings | Where-Object RuleName -eq "Measure-MFPlaceholder$name") }
    }
    It 'Should add a Placeholders rule module with a rule for each check' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $path 'PSScriptAnalyzer/rules/Placeholders/Placeholders.psm1'), [ref]$null, [ref]$null)
        $rules = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Where-Object { $_ -like 'Measure-*' }
        $rules | Should -Be @('NotImplemented','Comment','Body','Help').ForEach{ "Measure-MFPlaceholder$_" }
    }
    It 'Should run without errors' {
        $analyzerErrors | Should -BeNullOrEmpty
    }
    It 'Should warn about a throw saying it is not implemented, but not other throws' {
        & $reportFor "throw 'Not implemented yet'" | Should -Be 'NotImplemented:Warning'
        & $reportFor 'NotImplementedException' | Should -Be 'NotImplemented:Warning'
        & $reportFor 'Name is required' | Should -BeNullOrEmpty
        (& $rule 'NotImplemented')[0].Message | Should -Match "^'Get-Stub' throws that it isn't implemented"
        (& $rule 'NotImplemented')[0].Message | Should -Match 'find out rather than make it up'
    }
    It 'Should warn about functions that do nothing yet, including New-MFFunction''s starting body' {
        (& $rule 'Body').Message | ForEach-Object { ($_ -split "'")[1] } | Should -Be @('Get-Template','Get-Empty','Get-Dots')
        (& $rule 'Body')[0].Message | Should -Match 'find out rather than make it up'
    }
    It 'Should warn about New-MFFunction''s help text, and its parameter comment' {
        & $rule 'Help' | Should -HaveCount 2
        (& $rule 'Help')[0].Message | Should -Match "such as 'One line on what Get-Template does\.'"
    }
    It 'Should list TODO, FIXME and HACK comments as Information, but not a mention of one, or lower case' {
        & $reportFor '#TODO: handle' | Should -Be 'Comment:Information'
        & $reportFor 'FIXME(someone)' | Should -Be 'Comment:Information'
        & $reportFor 'HACK: until' | Should -Be 'Comment:Information'
        & $reportFor 'which only mentions one' | Should -BeNullOrEmpty
        & $reportFor 'in lower case' | Should -BeNullOrEmpty
    }
    It 'Should leave a finished function alone, and a check the function suppresses' {
        $findings.Message | Where-Object { $_ -match 'Get-(Done|RealError|Suppressed)' } | Should -BeNullOrEmpty
    }
    It 'Should report only what the fixture expects' {
        $findings | Should -HaveCount 10
    }
}

Describe 'Pitfalls rules' {
    BeforeAll {
        $path = New-TestProject -Name 'pitfalls' -Folders 'source/functions'
        Add-MFProjectRules -ModulePath $path -RuleSet Pitfalls
        $fixture = @'
function Get-Leaks {
    $list = [System.Collections.ArrayList]::new()
    $list.Add('leaks an index')
    $null = $list.Add('assigned to null')
    [void]$list.Add('cast to void')
    $set = New-Object System.Collections.Generic.HashSet[string]
    $set.Add('leaks a boolean')
    if($set.Add('used in an if')){ 'added' }
    $generic = [System.Collections.Generic.List[string]]::new()
    $generic.Add('returns nothing')
    $generic.Remove('leaks whether it removed')
    $builder = [System.Text.StringBuilder]::new()
    $builder.Append('chained').Append('leaks the builder')
    $builder.Append('piped') | Out-Null
    $table = @{}
    $table.Add('a hashtable', 1)
    $builder.ToString()
}
function Get-TypedParameter {
    param([System.Text.StringBuilder]$Builder)
    $Builder.AppendLine('leaks from a typed parameter')
}
class Collector {
    [void] Collect() {
        $local = [System.Collections.ArrayList]::new()
        $local.Add('in a class method')
    }
}
function Get-Breaks {
    1..3 | ForEach-Object { if($_ -eq 2){ continue }; $_ }
    1..3 | % { break }
    @(1,2).Where({ if($_){ break } })
    1..3 | ForEach-Object { foreach($i in 1..2){ if($i){ break } } }
    1..3 | ForEach-Object { switch($_){ 1 { continue } } }
    foreach($i in 1..3){ if($i -eq 2){ continue } }
    :outer foreach($i in 1..2){ 1..2 | ForEach-Object { break outer } }
    1..3 | ForEach-Object { if(!$_){ return }; $_ }
    1..3 | ForEach-Object { return $_ }
    1..3 | Where-Object { return $_ -gt 1 }
}
function Get-Brackets {
    'a[#12]b' -like '*[#12]*'
    'ERROR here' -like '*[ERROR]*'
    'x' -like '[abc'
    'log' -match '[skip ci]'
    'INFO' -notlike '*[WARNING]*'
    'a1' -like '*[0-9]*'
    'a' -like '[abc]'
    'a' -match '^[❓❔]$'
    'a' -match '[^"''\s]'
    'x[1]' -like '*`[1`]*'
}
function Get-Counts {
    $files = Get-ChildItem
    $files.Count
    (Get-ChildItem).Count
    @(Get-ChildItem).Count
    $wrapped = @(Get-ChildItem)
    $wrapped.Count
    $made = New-Object System.Collections.Generic.List[string]
    $made.Count
    $mixed = Get-ChildItem
    $mixed = @()
    $mixed.Count
    foreach($item in $files){ $item.Count }
}
function Get-Parameter {
    param($Things)
    $Things.Count
}
'@
        $fixturePath = Join-Path $path 'source/functions/Fixture.ps1'
        $fixture | Set-Content $fixturePath
        $findings = @(Invoke-ScriptAnalyzer -Path $fixturePath -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/Pitfalls') -IncludeRule 'Measure-MFPitfall*' -ErrorVariable analyzerErrors -ErrorAction SilentlyContinue)
        $lines = ($fixture -split "`r?`n")
        #A literal match, as fixture lines hold [ ] and other wildcard characters
        $reportFor = { param($text) ($findings | Where-Object { $lines[$_.Line - 1].Contains($text) }).ForEach{ "$($_.RuleName -replace '^Measure-MFPitfall',''):$($_.Severity)" } }
        $rule = { param($name) @($findings | Where-Object RuleName -eq "Measure-MFPitfall$name") }
    }
    It 'Should add a Pitfalls rule module with a rule for each check' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $path 'PSScriptAnalyzer/rules/Pitfalls/Pitfalls.psm1'), [ref]$null, [ref]$null)
        $rules = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Where-Object { $_ -like 'Measure-*' }
        $rules | Should -Be @('OutputLeak','PipelineBreak','PipelineReturn','WildcardBracket','CountOnOutput').ForEach{ "Measure-MFPitfall$_" }
    }
    It 'Should run without errors' {
        $analyzerErrors | Should -BeNullOrEmpty
    }
    It 'Should warn about a collection method whose value leaks into output' {
        foreach($text in 'leaks an index','leaks a boolean','leaks whether it removed','leaks the builder','leaks from a typed parameter')
        {
            & $reportFor $text | Should -Be 'OutputLeak:Warning' -Because $text
        }
        (& $rule 'OutputLeak' | Where-Object { $_.Message -match 'ArrayList\.Add' }).Message | Should -Match '\$null = before it'
    }
    It 'Should leave alone a value that is captured, used, or never returned' {
        foreach($text in 'assigned to null','cast to void','used in an if','returns nothing','piped','a hashtable','in a class method')
        {
            & $reportFor $text | Should -BeNullOrEmpty -Because $text
        }
        & $rule 'OutputLeak' | Should -HaveCount 5
    }
    It 'Should warn about break and continue in a ForEach-Object or .Where() script block' {
        & $reportFor '{ continue }; $_ }' | Should -Be 'PipelineBreak:Warning'
        & $reportFor '% { break }' | Should -Be 'PipelineBreak:Warning'
        & $reportFor '.Where({' | Should -Be 'PipelineBreak:Warning'
        (& $rule 'PipelineBreak')[0].Message | Should -Match 'use return'
    }
    It 'Should leave alone break and continue in a loop or switch, or with a label' {
        & $rule 'PipelineBreak' | Should -HaveCount 3
    }
    It 'Should note a return with a value in ForEach-Object, but not a bare return, or one in Where-Object' {
        & $reportFor '{ return $_ }' | Should -Be 'PipelineReturn:Information'
        & $rule 'PipelineReturn' | Should -HaveCount 1
        (& $rule 'PipelineReturn')[0].Message | Should -Match 'use a foreach loop\. To take only the first item, use Select-Object -First 1$'
    }
    It 'Should warn about brackets that look meant as text, and an unclosed one' {
        & $reportFor "'*[#12]*'" | Should -Be 'WildcardBracket:Warning'
        & $reportFor "'*[ERROR]*'" | Should -Be 'WildcardBracket:Warning'
        & $reportFor "'[skip ci]'" | Should -Be 'WildcardBracket:Warning'
        & $reportFor "'*[WARNING]*'" | Should -Be 'WildcardBracket:Warning'
        (& $rule 'WildcardBracket' | Where-Object { $_.Message.Contains("'[abc'") }).Message | Should -Match 'with no \]'
        (& $rule 'WildcardBracket' | Where-Object { $_.Message.Contains('[skip ci]') }).Message | Should -Match 'regex\]::Escape'
    }
    It 'Should leave alone sets of characters, escapes and escaped brackets' {
        & $rule 'WildcardBracket' | Should -HaveCount 5
    }
    It 'Should warn about .Count on command output not wrapped in @()' {
        & $reportFor '$files.Count' | Should -Be 'CountOnOutput:Warning'
        & $reportFor '(Get-ChildItem).Count' | Should -Be 'CountOnOutput:Warning'
        & $rule 'CountOnOutput' | Should -HaveCount 2
    }
    It 'Should report only what the fixture expects' {
        $findings | Should -HaveCount 16
    }
}

Describe 'ErrorHygiene rules' {
    BeforeAll {
        $path = New-TestProject -Name 'errorHygiene' -Folders 'source/functions'
        Add-MFProjectRules -ModulePath $path -RuleSet ErrorHygiene
        $fixture = @'
function Get-Catches {
    [CmdletBinding()]
    param()
    try{ Get-Item -Path 'nowhere' -ErrorAction Stop }catch{ Write-Verbose 'quiet: no error in it' }
    foreach($i in 1..2){ try{ Get-Item -Path $i -ErrorAction Stop }catch{ continue } }
    try{ Get-Item -Path 'nowhere' -ErrorAction Stop }catch{ Write-Verbose "fallback: $($_.Exception.Message)" }
    try{ Get-Item -Path 'nowhere' -ErrorAction Stop }catch{ Write-Warning 'warned: not there' }
    try{ Get-Item -Path 'nowhere' -ErrorAction Stop }catch{ return $false }
    try{ Get-Item -Path 'nowhere' -ErrorAction Stop }catch{ }
}
function Copy-Things {
    [CmdletBinding()]
    param()
    try{
        Copy-Item -Path 'a' -Destination 'b'
        Remove-Item -Path 'a'
        Write-Verbose 'Copied'
    }catch{ throw "Copy failed: $_" }
    try{ Copy-Item -Path 'stopped' -Destination 'b' -ErrorAction Stop }catch{ throw }
    try{ Copy-Item -Path 'stopped' -Destination 'b' -EA:Stop }catch{ throw }
    try{ Push-Location 'x'; [IO.File]::ReadAllText('y') }catch{ throw }finally{ Pop-Location }
    try{ Copy-Item -Path 'no catch' -Destination 'b' }finally{ }
}
function Copy-Preferred {
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    try{ Copy-Item -Path 'preference' -Destination 'b' }catch{ throw }
}
function Remove-Things {
    [CmdletBinding()]
    param()
    Remove-Item -Path 'unexplained' -ErrorAction SilentlyContinue
    Remove-Item -Path 'same line' -ErrorAction Ignore # it may already be gone
    #It may already be gone
    Remove-Item -Path 'line above' -ErrorAction Ignore
    $found = Get-Item -Path 'a check' -ErrorAction SilentlyContinue
    Stop-Process -Name 'numbered' -EA 0
    $ErrorActionPreference = 'SilentlyContinue'
}
'@
        $fixturePath = Join-Path $path 'source/functions/Fixture.ps1'
        $fixture | Set-Content $fixturePath
        $findings = @(Invoke-ScriptAnalyzer -Path $fixturePath -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/ErrorHygiene') -IncludeRule 'Measure-MFErrorHygiene*' -ErrorVariable analyzerErrors -ErrorAction SilentlyContinue)
        $lines = ($fixture -split "`r?`n")
        $reportFor = { param($text) ($findings | Where-Object { $lines[$_.Line - 1].Contains($text) }).ForEach{ "$($_.RuleName -replace '^Measure-MFErrorHygiene',''):$($_.Severity)" } }
        $rule = { param($name) @($findings | Where-Object RuleName -eq "Measure-MFErrorHygiene$name") }
    }
    It 'Should add an ErrorHygiene rule module with a rule for each check' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $path 'PSScriptAnalyzer/rules/ErrorHygiene/ErrorHygiene.psm1'), [ref]$null, [ref]$null)
        $rules = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Where-Object { $_ -like 'Measure-*' }
        $rules | Should -Be @('QuietCatch','TryWithoutStop','SilentNoReason').ForEach{ "Measure-MFErrorHygiene$_" }
    }
    It 'Should run without errors' {
        $analyzerErrors | Should -BeNullOrEmpty
    }
    It 'Should warn about a catch that drops the error' {
        & $reportFor 'quiet: no error in it' | Should -Be 'QuietCatch:Warning'
        & $reportFor 'catch{ continue }' | Should -Be 'QuietCatch:Warning'
    }
    It 'Should leave alone a catch that records, warns, returns a value, or is empty, which is lint''s' {
        foreach($text in 'fallback: ','warned: ','return $false','catch{ }'){ & $reportFor $text | Should -BeNullOrEmpty -Because $text }
        & $rule 'QuietCatch' | Should -HaveCount 2
    }
    It 'Should warn about a try whose commands have no -ErrorAction Stop, once, naming them' {
        $try = & $rule 'TryWithoutStop'
        $try | Should -HaveCount 1
        $lines[$try[0].Line - 1] | Should -Match "Copy-Item -Path 'a'"
        $try[0].Message | Should -Match 'on Copy-Item, Remove-Item, so'
        $try[0].Message | Should -Match 'check the catch does what''s meant'
    }
    It 'Should leave alone a try with Stop, with only Push-Location and .NET calls, with no catch, or where the function sets $ErrorActionPreference' {
        foreach($text in "'stopped'","Push-Location 'x'","'no catch'","'preference'"){ & $reportFor $text | Should -BeNullOrEmpty -Because $text }
    }
    It 'Should note errors dropped with no reason, but not with a comment, or on a check' {
        & $reportFor "'unexplained'" | Should -Be 'SilentNoReason:Information'
        & $reportFor "'numbered'" | Should -Be 'SilentNoReason:Information'
        & $reportFor "= 'SilentlyContinue'" | Should -Be 'SilentNoReason:Information'
        foreach($text in "'same line'","'line above'","'a check'"){ & $reportFor $text | Should -BeNullOrEmpty -Because $text }
        (& $rule 'SilentNoReason')[0].Message | Should -Match '^Remove-Item drops its errors with -ErrorAction SilentlyContinue'
    }
    It 'Should report only what the fixture expects' {
        $findings | Should -HaveCount 6
    }
}

Describe 'Contract rules' {
    BeforeAll {
        $path = New-TestProject -Name 'contract' -Folders 'source/functions'
        Add-MFProjectRules -ModulePath $path -RuleSet Contract
        $fixture = @'
function Get-Bound { [CmdletBinding()] param() 1 }
function Get-Unbound { param($Name) $Name }
function Get-Old($Name) { $Name }
function Get-Piped {
    [CmdletBinding()]
    param([Parameter(ValueFromPipeline)][string]$Name)
    $Name
}
function Get-ByName {
    [CmdletBinding()]
    param([Parameter(ValueFromPipelineByPropertyName = $true)][string]$Name)
    end { $Name }
}
function Get-Processed {
    [CmdletBinding()]
    param([Parameter(ValueFromPipeline)][string]$Name)
    process { $Name }
}
function Get-NotPiped {
    [CmdletBinding()]
    param([Parameter(ValueFromPipeline = $false)][string]$Name)
    $Name
}
filter Get-Filtered { $_ }
'@
        $fixturePath = Join-Path $path 'source/functions/Fixture.ps1'
        $fixture | Set-Content $fixturePath
        $findings = @(Invoke-ScriptAnalyzer -Path $fixturePath -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/Contract') -IncludeRule 'Measure-MFContract*' -ErrorVariable analyzerErrors -ErrorAction SilentlyContinue)
        $named = { param($rule) @($findings | Where-Object RuleName -eq "Measure-MFContract$rule").Message | ForEach-Object { ($_ -split "'")[1] } }
    }
    It 'Should add a Contract rule module with a rule for each check' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $path 'PSScriptAnalyzer/rules/Contract/Contract.psm1'), [ref]$null, [ref]$null)
        $rules = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Where-Object { $_ -like 'Measure-*' }
        $rules | Should -Be @('CmdletBinding','PipelineProcess').ForEach{ "Measure-MFContract$_" }
    }
    It 'Should run without errors' {
        $analyzerErrors | Should -BeNullOrEmpty
    }
    It 'Should warn about functions without [CmdletBinding()], but not a filter' {
        & $named 'CmdletBinding' | Should -Be @('Get-Unbound','Get-Old')
        ($findings | Where-Object { $_.Message.StartsWith("'Get-Old'") }).Message | Should -Match 'Move its parameters into a param\(\) block'
    }
    It 'Should warn about pipeline input with no process block, naming the parameters' {
        & $named 'PipelineProcess' | Should -Be @('Get-Piped','Get-ByName')
        ($findings | Where-Object { $_.Message.StartsWith("'Get-Piped'") }).Message | Should -Match 'takes -Name from the pipeline'
    }
    It 'Should report only what the fixture expects' {
        $findings | Should -HaveCount 4
    }
}

Describe 'PesterIntegrity rules' {
    BeforeAll {
        $path = New-TestProject -Name 'pesterIntegrity' -Folders 'tests'
        Add-MFProjectRules -ModulePath $path -RuleSet PesterIntegrity
        $fixture = @'
BeforeAll {
    function Assert-Thing { param($x) $x | Should -Be 1 }
    $cmd = Get-Command Get-Thing
}
Describe 'reported' {
    BeforeAll { Mock Get-Remote { 'fake' } }
    It 'no assertion' { Get-Thing }
    It 'empty' { }
    It 'tautology' { $true | Should -BeTrue }
    It 'throw any' { { Get-Thing -Bad } | Should -Throw }
    It 'mocked subject' { Get-Remote | Should -Be 'fake' }
    It 'skipped' -Skip { Get-Thing | Should -Be 1 }
    It 'set result' { Set-ItResult -Skipped }
    It 'invoke no count' { Get-Thing; Should -Invoke Get-Remote }
    It 'sleeps' { Start-Sleep -Seconds 1; Get-Thing | Should -Be 1 }
    It 'declaration' { $cmd.Parameters['Name'].Attributes.Mandatory | Should -BeTrue }
    It 'have parameter' { Get-Command Get-Thing | Should -HaveParameter Name -Mandatory }
    It 'exists' { Get-Command Get-Thing | Should -Not -BeNullOrEmpty }
    It 'not throw only' { { Get-Thing } | Should -Not -Throw }
    It 'dup a' { Get-Thing | Should -Be 2 }
    It 'dup b' { Get-Thing | Should -Be 2 }
    It 'dup a' { Get-Thing | Should -Be 3 }
    It 'invoke query' { Get-Thing; Should -Invoke Get-Remote -Times 1 -Exactly }
}
Describe 'left alone' {
    It 'helper asserts' { Assert-Thing (Get-Thing) }
    It 'variable block' { & $check }
    It 'throw with message' { { Get-Thing -Bad } | Should -Throw '*bad*' }
    It 'throw with id' { { Get-Thing -Bad } | Should -Throw -ErrorId 'X' }
    It 'skip on condition' -Skip:(!$IsWindows) { Get-Thing | Should -Be 1 }
    #Waits for the API to ship
    It 'skip with comment' -Skip { Get-Thing | Should -Be 1 }
    It 'set result because' { Set-ItResult -Skipped -Because 'no network' }
    It 'invoke counted' { Get-Thing; Should -Invoke Set-Remote -Times 1 -Exactly }
    It 'invoke positional count' { Get-Thing; Should -Invoke Set-Remote 2 }
    It 'not invoke' { Should -Not -Invoke Get-Remote }
    It 'query with filter' { Get-Thing; Should -Invoke Get-Remote -Times 1 -Exactly -ParameterFilter { $Name -eq 'a' } }
    It 'query skipped' { Get-Thing; Should -Invoke Get-Remote -Times 0 -Exactly }
    It 'query skipped by position' { Get-Thing; Should -Invoke Get-Remote 0 -Exactly }
    It 'never prompts' { Get-Thing; Should -Invoke Read-Host -Times 0 -Exactly; Should -Invoke Read-Host -Times 1 -Exactly }
    It 'alias' { $cmd.Parameters['Name'].Aliases | Should -Contain 'N' }
    It 'not exported' { Get-Command Get-Private -ErrorAction Ignore | Should -BeNullOrEmpty }
    It 'exported by the package' { Get-Command Get-Thing -Module Built | Should -Not -BeNullOrEmpty }
    It 'not throw plus check' { { Get-Thing } | Should -Not -Throw; Get-Thing | Should -Be 1 }
    It 'calls code' { Get-Thing | Should -Be 'fake' }
    It 'constant through code' { 'name' | Get-Thing | Should -Be 'Name' }
    It 'file exists' { 'TestDrive:\out.txt' | Should -Exist }
    It 'slow mock' { Mock Get-Slow { Start-Sleep -Milliseconds 1; 1 }; Get-Thing | Should -Be 1 }
    It 'per item <x>' -ForEach @(@{x=1},@{x=2}) { Get-Thing | Should -Be 1 }
    It 'per item <x>' -ForEach @(@{x=3}) { Get-Thing | Should -Be 1 }
}
Describe 'other block' {
    It 'dup a' { Get-Thing | Should -Be 2 }
    It 'own mock' { Mock Get-Local { 1 }; Get-Thing | Should -Be 1 }
    It 'module mock' { Mock Get-Remote2 { 1 } -ModuleName X; Get-Remote2 | Should -Be 1 }
}
Describe 'sibling block' {
    It 'mock from another block' { Get-Local | Should -Be 1 }
}
'@
        $fixturePath = Join-Path $path 'tests/Fixture.Tests.ps1'
        $fixture | Set-Content $fixturePath
        $findings = @(Invoke-ScriptAnalyzer -Path $fixturePath -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/testRules/PesterIntegrity') -IncludeRule 'Measure-MFPester*' -ErrorVariable analyzerErrors -ErrorAction SilentlyContinue)
        $linesFor = { param($rule) @($findings | Where-Object RuleName -eq "Measure-MFPester$rule").Line }
    }
    It 'Should add a PesterIntegrity rule module to testRules, with a rule for each check' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $path 'PSScriptAnalyzer/testRules/PesterIntegrity/PesterIntegrity.psm1'), [ref]$null, [ref]$null)
        $rules = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Where-Object { $_ -like 'Measure-*' }
        $expected = 'NoAssertion','EmptyTest','Tautology','ThrowAnyError','MockedSubject','SkipNoReason','InvokeNoCount','InvokeQuery','Sleep','Declaration','ExistenceTest','NotThrowOnly','Duplicate'
        $rules | Should -Be $expected.ForEach{ "Measure-MFPester$_" }
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules') | Should -Be $false
    }
    It 'Should run without errors' {
        $analyzerErrors | Should -BeNullOrEmpty
    }
    It 'Should warn about tests that pass without checking anything' {
        & $linesFor 'NoAssertion' | Should -Be @(7)
        & $linesFor 'EmptyTest' | Should -Be @(8)
        & $linesFor 'Tautology' | Should -Be @(9)
        & $linesFor 'ThrowAnyError' | Should -Be @(10)
        & $linesFor 'MockedSubject' | Should -Be @(11)
        @($findings | Where-Object Line -le 11).Severity | Sort-Object -Unique | Should -Be 'Warning'
    }
    It 'Should note skips with no reason, an uncounted Should -Invoke and Start-Sleep' {
        & $linesFor 'SkipNoReason' | Should -Be @(12, 13)
        & $linesFor 'InvokeNoCount' | Should -Be @(14)
        & $linesFor 'Sleep' | Should -Be @(15)
    }
    It 'Should note Should -Invoke on a command that only reads, unless it filters, expects no calls or is Read-Host' {
        & $linesFor 'InvokeQuery' | Should -Be @(14, 23)
    }
    It 'Should note tests that check declarations, that a command exists, or only that nothing throws' {
        & $linesFor 'Declaration' | Should -Be @(16, 17)
        & $linesFor 'ExistenceTest' | Should -Be @(18)
        & $linesFor 'NotThrowOnly' | Should -Be @(19)
        @($findings | Where-Object Line -ge 12).Severity | Sort-Object -Unique | Should -Be 'Information'
    }
    It 'Should note a copied body or name only within one block' {
        & $linesFor 'Duplicate' | Should -Be @(21, 22)
        ($findings | Where-Object Line -eq 22).Message | Should -Match "same name as 'dup a' at line 20"
    }
    It 'Should report only what the fixture expects' {
        $findings | Should -HaveCount 17
    }
    It 'Should say when the project''s Project Rules script is too old to run it' {
        $old = New-TestProject -Name 'oldScript' -Folders 'scripts'
        Set-Content -Path (Join-Path $old 'scripts/Invoke-MFProjectRules.ps1') -Value '#From before rule sets for tests'
        $null = Add-MFProjectRules -ModulePath $old -RuleSet PesterIntegrity -WarningVariable oldWarnings
        ($oldWarnings -join "`n") | Should -Match 'too old to run'
        $null = Add-MFProjectRules -ModulePath $path -RuleSet PesterIntegrity -Force -WarningVariable currentWarnings
        ($currentWarnings -join "`n") | Should -Not -Match 'too old to run'
    }
}

Describe 'Modernize rules' {
    BeforeAll {
        $fixture = @'
function Get-Fixture
{
    [CmdletBinding()]
    param($a)
    if($PSVersionTable.PSVersion.Major -lt 7){ 'old' }
    if($PSEdition -eq 'Desktop'){ 'desktop' }
    if(6 -le $PSVersionTable.PSVersion.Major){ 'new' }
    if($PSVersionTable.PSVersion -lt [version]'7.2'){ 'old' }
    $b = New-Object PSObject -Property @{ Name = 1 }
    $c = New-Object System.Collections.ArrayList
    $d = [System.Collections.ArrayList]::new()
    $e = New-Object System.Collections.Generic.List[string]
    $f = Join-Path (Join-Path $a 'b') 'c'
    $g = Join-Path -Path (Join-Path (Join-Path $a 'b') 'c') -ChildPath 'd'
    $h = Invoke-WebRequest -Uri 'https://example.com' -UseBasicParsing
    $i = [Environment]::OSVersion.Platform
    #Left alone
    if($PSVersionTable.PSVersion.Major -ge 8){ 'future' }
    if($PSVersionTable.PSVersion -ge [version]'7.8'){ 'later' }
    $j = New-Object -ComObject Shell.Application
    $k = New-Object System.Net.WebClient -Property @{ BaseAddress = 'x' }
    $l = Join-Path $a 'b' 'c'
    $m = Join-Path (Join-Path $a 'b' -Resolve) 'c'
    $n = [System.Collections.Generic.List[string]]::new()
    $o = $PSVersionTable.PSVersion.Major
}
'@
        #The fixture in a project with the rules, the given MinimumPsVersion and, with -Clm, the CLM rule set
        $findingsFor = {
            param([string]$Name, [string]$Minimum, [switch]$Clm)
            $project = New-TestProject -Name $Name -Folders 'source/private'
            @{ MinimumPsVersion = $Minimum } | Export-Clixml -Path (Join-Path $project 'moduleForgeConfig.xml')
            $sets = @('Modernize') + @(if($Clm){ 'CLM' })
            Add-MFProjectRules -ModulePath $project -RuleSet $sets
            $file = Join-Path $project 'source/private/Get-Fixture.ps1'
            $fixture | Set-Content -Path $file
            @(Invoke-ScriptAnalyzer -Path $file -CustomRulePath (Join-Path $project 'PSScriptAnalyzer/rules/Modernize') -IncludeRule 'Measure-MFModernize*' -ErrorAction Stop)
        }
        $linesFor = { param($findings, $rule) @(@($findings | Where-Object RuleName -eq "Measure-MFModernize$rule").Line | Sort-Object) }
        $modern = & $findingsFor -Name 'modern' -Minimum '7.6'
    }
    It 'Should add a Modernize rule module, with a rule for each check' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $TestDrive 'modern/PSScriptAnalyzer/rules/Modernize/Modernize.psm1'), [ref]$null, [ref]$null)
        $rules = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Where-Object { $_ -like 'Measure-*' }
        $expected = 'VersionCheck','PSCustomObject','ArrayList','NewObject','JoinPath','UseBasicParsing','PlatformCheck'
        $rules | Should -Be $expected.ForEach{ "Measure-MFModernize$_" }
    }
    It 'Should warn about a version or edition check that MinimumPsVersion decides' {
        & $linesFor $modern 'VersionCheck' | Should -Be @(5, 6, 7, 8)
        @($modern | Where-Object RuleName -eq 'Measure-MFModernizeVersionCheck').Severity | Sort-Object -Unique | Should -Be 'Warning'
        ($modern | Where-Object Line -eq 5).Message | Should -Match 'is always false, as MinimumPsVersion is 7\.6'
        ($modern | Where-Object Line -eq 7).Message | Should -Match 'is always true'
    }
    It 'Should note the older ways a project on 7.6 has a better way for' {
        & $linesFor $modern 'PSCustomObject' | Should -Be @(9)
        & $linesFor $modern 'ArrayList' | Should -Be @(10, 11)
        & $linesFor $modern 'NewObject' | Should -Be @(12)
        ($modern | Where-Object Line -eq 12).Message | Should -Match ([regex]::Escape('[System.Collections.Generic.List[string]]::new()'))
        & $linesFor $modern 'JoinPath' | Should -Be @(13, 14)
        & $linesFor $modern 'UseBasicParsing' | Should -Be @(15)
        & $linesFor $modern 'PlatformCheck' | Should -Be @(16)
    }
    It 'Should report only what the fixture expects' {
        $modern | Should -HaveCount 12
    }
    It 'Should leave out what Constrained Language Mode forbids when the project has the CLM rule set' {
        $clm = & $findingsFor -Name 'withClm' -Minimum '7.6' -Clm
        @($clm.RuleName | Sort-Object -Unique) | Should -Be @('Measure-MFModernizeJoinPath', 'Measure-MFModernizePlatformCheck', 'Measure-MFModernizeUseBasicParsing', 'Measure-MFModernizeVersionCheck')
        $clm | Should -HaveCount 8
    }
    It 'Should suggest only what a project on 5.1 has' {
        $old = & $findingsFor -Name 'old' -Minimum '5.1'
        @($old.Line | Sort-Object) | Should -Be @(9, 10, 11, 12)
    }
    It 'Should check nothing, without failing, when it can''t read the project''s moduleForgeConfig.xml' {
        $unread = New-TestProject -Name 'unread' -Folders 'source/private'
        $file = Join-Path $unread 'source/private/Get-Fixture.ps1'
        $fixture | Set-Content -Path $file
        $found = @(Invoke-ScriptAnalyzer -Path $file -CustomRulePath (Join-Path $TestDrive 'modern/PSScriptAnalyzer/rules/Modernize') -IncludeRule 'Measure-MFModernize*' -ErrorVariable unreadErrors -ErrorAction SilentlyContinue -WarningAction SilentlyContinue)
        $found | Should -HaveCount 0
        $unreadErrors | Should -BeNullOrEmpty
    }
    It 'Should stay quiet for a file outside a project' {
        $outside = Join-Path $TestDrive 'Outside.ps1'
        $fixture | Set-Content -Path $outside
        @(Invoke-ScriptAnalyzer -Path $outside -CustomRulePath (Join-Path $TestDrive 'modern/PSScriptAnalyzer/rules/Modernize') -IncludeRule 'Measure-MFModernize*') | Should -HaveCount 0
    }
}

Describe 'DynamicCode rules' {
    BeforeAll {
        $path = New-TestProject -Name 'dynamicCode' -Folders 'source/private'
        Add-MFProjectRules -ModulePath $path -RuleSet DynamicCode
        $fixture = @'
function Get-Fixture
{
    [CmdletBinding()]
    param([string]$Text, [string]$Root)
    $a = [scriptblock]::Create($Text)
    $b = $ExecutionContext.InvokeCommand.NewScriptBlock("Write-Output $Text")
    & (Join-Path $Root 'Setup.ps1')
    $plugin = Join-Path $Root 'plugin.ps1'
    . $plugin
    Add-Type -TypeDefinition $Text
    $c = Import-Clixml -Path $Root
    $d = [System.Management.Automation.PSSerializer]::Deserialize($Text)
    $e = [System.Runtime.Serialization.Formatters.Binary.BinaryFormatter]::new()
    $f = New-Object System.Runtime.Serialization.Formatters.Binary.BinaryFormatter
    #Left alone
    $g = [scriptblock]::Create('Get-Date')
    $block = { 'x' }
    & $block
    & $Text
    Add-Type -TypeDefinition 'public class X {}'
    Add-Type -Path (Join-Path $Root 'bin/x.dll')
    . { 'inline' }
    & 'Get-Date'
}
'@
        $fixturePath = Join-Path $path 'source/private/Get-Fixture.ps1'
        $fixture | Set-Content $fixturePath
        $findings = @(Invoke-ScriptAnalyzer -Path $fixturePath -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/DynamicCode') -IncludeRule 'Measure-MFDynamicCode*' -ErrorVariable analyzerErrors -ErrorAction SilentlyContinue)
        $linesFor = { param($rule) @(@($findings | Where-Object RuleName -eq "Measure-MFDynamicCode$rule").Line | Sort-Object) }
    }
    It 'Should add a DynamicCode rule module, with a rule for each check' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $path 'PSScriptAnalyzer/rules/DynamicCode/DynamicCode.psm1'), [ref]$null, [ref]$null)
        $rules = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Where-Object { $_ -like 'Measure-*' }
        $rules | Should -Be ('ScriptBlock','Path','AddType','Clixml','BinaryFormatter').ForEach{ "Measure-MFDynamicCode$_" }
    }
    It 'Should run without errors' {
        $analyzerErrors | Should -BeNullOrEmpty
    }
    It 'Should warn about a script block made from text that isn''t literal' {
        & $linesFor 'ScriptBlock' | Should -Be @(5, 6)
        ($findings | Where-Object Line -eq 5).Message | Should -Match 'taking a \[scriptblock\] parameter in place of text is usually all it takes'
    }
    It 'Should warn about & or . on a path built at runtime, and not on a script block' {
        & $linesFor 'Path' | Should -Be @(7, 9)
        ($findings | Where-Object Line -eq 9).Message | Should -Match '^Dot-sources'
        ($findings | Where-Object Line -eq 9).Message | Should -Match 'suppress Measure-MFDynamicCodePath with a Justification saying so and who controls the folder$'
    }
    It 'Should warn about Add-Type compiling code that isn''t literal' {
        & $linesFor 'AddType' | Should -Be @(10)
    }
    It 'Should warn about CLIXML and BinaryFormatter' {
        & $linesFor 'Clixml' | Should -Be @(11, 12)
        & $linesFor 'BinaryFormatter' | Should -Be @(13, 14)
    }
    It 'Should report only what the fixture expects, all as Warnings' {
        $findings | Should -HaveCount 9
        @($findings.Severity | Sort-Object -Unique) | Should -Be 'Warning'
    }
}

Describe 'Complexity rules' {
    BeforeAll {
        $path = New-TestProject -Name 'complexity' -Folders 'source/private'
        Add-MFProjectRules -ModulePath $path -RuleSet Complexity
        #Built line by line, so the long functions needn't be written out, and each expected line is recorded
        $lines = [System.Collections.Generic.List[string]]::new()
        $mark = @{}
        $addLines = { param([string[]]$text) foreach($t in $text){ $lines.Add($t) } }
        $at = { param($name) $mark[$name] = $lines.Count + 1 }

        #151 lines of logic: CmdletBinding, then 150 statements. Help, comments, param, blanks and braces don't count
        & $at 'Long'
        & $addLines 'function Get-Long','{','    <#','        .SYNOPSIS','            Long','    #>','    [CmdletBinding()]','    param(','        [string]$Name','    )'
        & $addLines (1..150 | ForEach-Object { '    $x = {0}' -f $_ })
        & $addLines '}'
        #150 lines of logic exactly, with what doesn't count around it: a here-string's lines, comments, blank lines and braces
        & $addLines 'function Get-JustUnder','{','    [CmdletBinding()]','    param()','    #A comment','','    $text = @"'
        & $addLines (1..60 | ForEach-Object { "    line $_" })
        & $addLines '"@','    if($text)','    {'
        & $addLines (1..147 | ForEach-Object { '        $x = {0}' -f $_ })
        & $addLines '    }','}'

        #5 deep: if, foreach, while, switch, try. The elseif doesn't add a level
        & $addLines 'function Get-Deep','{','    [CmdletBinding()]','    param($Items)','    if($Items){','        foreach($i in $Items){','            while($i){','                switch($i){','                    default {'
        & $at 'Deep'
        & $addLines '                        try { $i-- } catch { break }','                    }','                }','            }','        }','    }elseif($null){ }','}'
        #4 deep, with an elseif, an else, a catch and a ForEach-Object script block, none of which add a level
        & $addLines 'function Get-Four','{','    [CmdletBinding()]','    param($Items)','    if($Items){','        foreach($i in $Items){','            $i | ForEach-Object {','                if($_){','                    try { $_ } catch { $null }','                }elseif($i){ } else { }','            }','        }','    }','}'
        #A class method is measured too, named by its class
        & $addLines 'class Box','{','    [void] Run([int]$n)','    {','        if($n){ foreach($i in 1..$n){ while($i){ if($i -gt 1){'
        & $at 'Method'
        & $addLines '            foreach($j in 1..$i){ $j }','        } $i-- } } }','    }','}'
        #A nested function's depth and lines count toward the function it sits in, reported once, by the outer name
        & $addLines 'function Get-Outer','{','    [CmdletBinding()]','    param()','    function Get-Inner {','        if(1){ if(2){ if(3){ if(4){'
        & $at 'Nested'
        & $addLines '            if(5){ 5 }','        } } } }','    }','}'

        $fixturePath = Join-Path $path 'source/private/Get-Fixture.ps1'
        $lines | Set-Content $fixturePath
        $findings = @(Invoke-ScriptAnalyzer -Path $fixturePath -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/Complexity') -IncludeRule 'Measure-MFComplexity*' -ErrorVariable analyzerErrors -ErrorAction SilentlyContinue)
        $forRule = { param($rule) @($findings | Where-Object RuleName -eq "Measure-MFComplexity$rule" | Sort-Object Line) }
    }
    It 'Should add a Complexity rule module, with a rule for each check' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $path 'PSScriptAnalyzer/rules/Complexity/Complexity.psm1'), [ref]$null, [ref]$null)
        $rules = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Where-Object { $_ -like 'Measure-*' }
        $rules | Should -Be ('Length','Nesting').ForEach{ "Measure-MFComplexity$_" }
    }
    It 'Should run without errors' {
        $analyzerErrors | Should -BeNullOrEmpty
    }
    It 'Should note a function over 150 lines of logic, counting only lines that hold code' {
        $long = & $forRule 'Length'
        $long.Line | Should -Be @($mark['Long'])
        $long[0].Message | Should -Match "^'Get-Long' has 151 lines of logic"
    }
    It 'Should note nesting deeper than 4 at its deepest statement, in functions and class methods' {
        $deep = & $forRule 'Nesting'
        $deep.Line | Should -Be @($mark['Deep'], $mark['Method'], $mark['Nested'])
        $deep[0].Message | Should -Match "^'Get-Deep' nests 5 deep here"
        $deep[1].Message | Should -Match "^'Box::Run' nests 5 deep here"
        $deep[2].Message | Should -Match "^'Get-Outer' nests 5 deep here"
    }
    It 'Should report only what the fixture expects, all as Information' {
        $findings | Should -HaveCount 4
        @($findings.Severity | Sort-Object -Unique) | Should -Be 'Information'
    }
}
Describe 'Verbosity rules' {
    BeforeAll {
        $path = New-TestProject -Name 'verbosity' -Folders 'source/private'
        Add-MFProjectRules -ModulePath $path -RuleSet Verbosity
        #Built line by line, so each expected line is recorded
        $lines = [System.Collections.Generic.List[string]]::new()
        $mark = @{}
        $addLines = { param([string[]]$text) foreach($t in $text){ $lines.Add($t) } }
        $at = { param($name) $mark[$name] = $lines.Count + 1 }
        $statements = { param([int]$count, [string]$indent = '    ') 1..$count | ForEach-Object { '{0}$x = {1}' -f $indent, $_ } }

        #11 statements and no message
        & $at 'Silent'
        & $addLines 'function Get-Silent','{','    [CmdletBinding()]','    param([string]$Name)'
        & $addLines (& $statements 11)
        & $addLines '}'
        #10 statements is short enough to leave alone
        & $addLines 'function Get-Ten','{','    [CmdletBinding()]','    param()'
        & $addLines (& $statements 10)
        & $addLines '}'
        #Write-Debug and Write-Host don't show with -Verbose as a message would
        & $at 'Debug'
        & $addLines 'function Get-DebugOnly','{','    [CmdletBinding()]','    param()','    Write-Debug ''Starting''','    Write-Host ''Starting'''
        & $addLines (& $statements 10)
        & $addLines '}'
        #Write-Progress counts
        & $addLines 'function Get-Progress','{','    [CmdletBinding()]','    param()','    Write-Progress -Activity ''Working'''
        & $addLines (& $statements 11)
        & $addLines '}'
        #A silent function's big loop is the function's finding, not the loop's
        & $at 'SilentWithLoop'
        & $addLines 'function Get-SilentLoop','{','    [CmdletBinding()]','    param($Items)','    foreach($i in $Items){'
        & $addLines (& $statements 16 '        ')
        & $addLines '    }','}'
        #In a function that writes: an outer silent loop of 16 is reported, not the silent loop inside it,
        #nor a loop that writes, nor one of 15
        & $addLines 'function Get-Loops','{','    [CmdletBinding()]','    param($Items)','    Write-Verbose ''Starting'''
        & $at 'Loop'
        & $addLines '    foreach($i in $Items){','        foreach($j in $i){'
        & $addLines (& $statements 16 '            ')
        & $addLines '        }','    }','    foreach($i in $Items){','        Write-Verbose "Item $i"'
        & $addLines (& $statements 16 '        ')
        & $addLines '    }','    while($Items){'
        & $addLines (& $statements 14 '        ')
        & $addLines '        $Items = $null','    }','}'
        #A class method is measured too, named by its class
        & $addLines 'class Box','{','    [int] Run()','    {'
        & $at 'Method'
        & $addLines (& $statements 11 '        ')
        & $addLines '        return 1','    }','}'

        $fixturePath = Join-Path $path 'source/private/Get-Fixture.ps1'
        $lines | Set-Content $fixturePath
        $findings = @(Invoke-ScriptAnalyzer -Path $fixturePath -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/Verbosity') -IncludeRule 'Measure-MFVerbosity*' -ErrorVariable analyzerErrors -ErrorAction SilentlyContinue)
        $forRule = { param($rule) @($findings | Where-Object RuleName -eq "Measure-MFVerbosity$rule" | Sort-Object Line) }
    }
    It 'Should add a Verbosity rule module, with a rule for each check' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $path 'PSScriptAnalyzer/rules/Verbosity/Verbosity.psm1'), [ref]$null, [ref]$null)
        $rules = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name | Where-Object { $_ -like 'Measure-*' }
        $rules | Should -Be ('Function','Loop').ForEach{ "Measure-MFVerbosity$_" }
    }
    It 'Should run without errors' {
        $analyzerErrors | Should -BeNullOrEmpty
    }
    It 'Should note a function or class method over 10 statements that writes no message, Write-Debug and Write-Host aside' {
        $silent = & $forRule 'Function'
        $silent.Line | Should -Be @($mark['Silent'], $mark['Debug'], $mark['SilentWithLoop'], ($mark['Method'] - 2))
        $silent[0].Message | Should -Match "^'Get-Silent' has 11 statements"
        $silent[3].Message | Should -Match "^'Box::Run' has 12 statements"
    }
    It 'Should note only the outermost silent loop over 15 statements, in a function that writes' {
        $loops = & $forRule 'Loop'
        $loops.Line | Should -Be @($mark['Loop'])
        $loops[0].Message | Should -Match "^A loop in 'Get-Loops' has 17 statements"
    }
    It 'Should report only what the fixture expects, all as Information' {
        $findings | Should -HaveCount 5
        @($findings.Severity | Sort-Object -Unique) | Should -Be 'Information'
    }
}