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
        'Add-MFProjectScripts.ps1'
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateHash.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFProjectPlatform.ps1'
        'Get-MFProjectTemplate.ps1'
        'Add-MFBuildDependency.ps1'
        'Add-MFProjectWorkflow.ps1'
        'Update-MFConventionsBlock.ps1'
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
    It 'Should add every rule set by default' {
        $path = New-TestProject -Name 'both'
        Add-MFProjectRules -ModulePath $path
        Test-Path (Join-Path $path 'PSScriptAnalyzer/clm.psd1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/HelpExamples/HelpExamples.psm1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/ArrayAddition/ArrayAddition.psm1') | Should -Be $true
        Test-Path (Join-Path $path 'PSScriptAnalyzer/rules/NestedFunctions/NestedFunctions.psm1') | Should -Be $true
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
    It 'Should add the project scripts the workflow calls' {
        $path = New-TestProject -Name 'scripts'
        Add-MFProjectRules -ModulePath $path
        Test-Path (Join-Path $path 'scripts/Invoke-MFProjectRules.ps1') | Should -Be $true
    }
    It 'Should throw when there is no ModuleForge config' {
        $path = Join-Path $TestDrive 'noConfig'
        $null = New-Item -ItemType Directory -Path $path
        { Add-MFProjectRules -ModulePath $path } | Should -Throw
    }
    It 'Should reject an unknown rule set' {
        $path = New-TestProject -Name 'unknown'
        { Add-MFProjectRules -ModulePath $path -RuleSet Bogus } | Should -Throw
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
    It 'Should find a function with no help example' -Skip:(!(Get-Module -ListAvailable PSScriptAnalyzer)) {
        $path = New-TestProject -Name 'endToEnd' -Folders 'source/functions'
        Add-MFProjectRules -ModulePath $path -RuleSet HelpExamples
        'function Get-NoExample { param() 1 }' | Set-Content (Join-Path $path 'source/functions/Get-NoExample.ps1')
        $findings = Invoke-ScriptAnalyzer -Path (Join-Path $path 'source') -Recurse -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/HelpExamples') -IncludeRule 'Measure-MFHelpExample'
        $findings.RuleName | Should -Contain 'Measure-MFHelpExample'
    }
    It 'Should check functions in source/public as well' -Skip:(!(Get-Module -ListAvailable PSScriptAnalyzer)) {
        $path = New-TestProject -Name 'endToEndPublic' -Folders 'source/public'
        Add-MFProjectRules -ModulePath $path -RuleSet HelpExamples
        'function Get-NoExample { param() 1 }' | Set-Content (Join-Path $path 'source/public/Get-NoExample.ps1')
        $findings = Invoke-ScriptAnalyzer -Path (Join-Path $path 'source/public/Get-NoExample.ps1') -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/HelpExamples') -IncludeRule 'Measure-MFHelpExample'
        $findings.RuleName | Should -Contain 'Measure-MFHelpExample'
    }
    It 'Should not check private functions in a project stored under a folder named functions' -Skip:(!(Get-Module -ListAvailable PSScriptAnalyzer)) {
        $path = New-TestProject -Name 'functions' -Folders 'source/private'
        Add-MFProjectRules -ModulePath $path -RuleSet HelpExamples
        'function Get-Helper { param() 1 }' | Set-Content (Join-Path $path 'source/private/Get-Helper.ps1')
        $findings = Invoke-ScriptAnalyzer -Path (Join-Path $path 'source/private/Get-Helper.ps1') -CustomRulePath (Join-Path $path 'PSScriptAnalyzer/rules/HelpExamples') -IncludeRule 'Measure-MFHelpExample'
        $findings | Should -BeNullOrEmpty
    }
}

Describe 'HelpExamples rule for the parameters an example uses' -Skip:(!(Get-Module -ListAvailable PSScriptAnalyzer)) {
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

Describe 'ArrayAddition rule' -Skip:(!(Get-Module -ListAvailable PSScriptAnalyzer)) {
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

Describe 'CrossPlatform rule' -Skip:(!(Get-Module -ListAvailable PSScriptAnalyzer)) {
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
    }
    It 'Should warn about a path whose case does not match the project' {
        & $reportFor "'Resource'" | Should -Be 'FileNameCase:Warning'
        (& $findingFor "'Resource'").Message | Should -Match "'Resource' is 'resource'"
        & $findingFor "'resource'" | Should -BeNullOrEmpty
    }
    It 'Should not take a web address for a path, though its folders look like the project''s' {
        & $findingFor '$webAddress = ' | Should -BeNullOrEmpty
    }
    It 'Should not report a check the function suppresses, and still report the others' {
        & $findingFor '$t = ' | Should -BeNullOrEmpty
        & $reportFor 'Get-HotFix' | Should -Be 'Command:Warning'
    }
    It 'Should report only what the fixture expects' {
        $findings | Should -HaveCount 31
    }
}

Describe 'SecretsScan rule' -Skip:(!(Get-Module -ListAvailable PSScriptAnalyzer)) {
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
        foreach($value in $fake.GitHub,$fake.Aws,$fake.NuGet,$fake.Jwt,'Hunter2Hunter2')
        {
            $findings.Message -join "`n" | Should -Not -BeLike "*$value*"
        }
        (& $findingFor '$a = ').Message | Should -Match 'starting ghp_, 40 characters'
    }
    It 'Should report a private key, but not a header on its own' {
        & $reportFor '$b = ' | Should -Be 'PrivateKey:Error'
        & $findingFor "isn't a key" | Should -BeNullOrEmpty
    }
    It 'Should report secrets in connection strings: keys as Errors, passwords as Warnings' {
        & $reportFor '$c = ' | Should -Be 'ConnectionString:Error'
        & $reportFor '$d = ' | Should -Be 'ConnectionString:Warning'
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
        $findings | Should -HaveCount 12
    }
}

Describe 'NestedFunctions rule' -Skip:(!(Get-Module -ListAvailable PSScriptAnalyzer)) {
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
