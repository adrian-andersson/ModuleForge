# NOTE: This lives in the dedicated /tests folder as the script under test is a resource template,
# and neither source/resource nor its tests are discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    $templates = @(
        @{ Name = 'GitHub'; Path = 'source/resource/github/workflows/projectRules.yml.example' }
        @{ Name = 'Azure DevOps'; Path = 'source/resource/azureDevOps/pipelines/projectRules.yml.example' }
    )
}

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scriptPath = join-path -path $projectRoot -childPath 'source/resource/scripts/Invoke-MFProjectRules.ps1'

    #Need to ensure PSScriptAnalyzer is available
    if(!(get-module 'PSScriptAnalyzer' -ListAvailable))
    {
        install-module -Repository 'PSGallery' -Name PSScriptAnalyzer -Force -SkipPublisherCheck
    }

    #A rule that flags any call to Get-Foo, once per call
    $customRule = @'
function Measure-NoFoo {
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][System.Management.Automation.Language.ScriptBlockAst]$ScriptBlockAst)
    process {
        if($null -eq $ScriptBlockAst.Parent){
            foreach($hit in $ScriptBlockAst.FindAll({ param($ast) $ast -is [System.Management.Automation.Language.CommandAst] -and $ast.GetCommandName() -eq 'Get-Foo' }, $true)){
                [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{ Message = 'Get-Foo is banned'; Extent = $hit.Extent; RuleName = 'Measure-NoFoo'; Severity = 'Warning' }
            }
        }
    }
}
Export-ModuleMember -Function Measure-*
'@

    $throwingRule = @'
function Measure-Throws {
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][System.Management.Automation.Language.ScriptBlockAst]$ScriptBlockAst)
    process { throw 'rule blew up' }
}
Export-ModuleMember -Function Measure-*
'@

    $clmSettings = "@{ IncludeRules = @('PSUseConstrainedLanguageMode'); Rules = @{ PSUseConstrainedLanguageMode = @{ Enable = `$true; IgnoreSignatures = `$true } } }"

    #A project where every source file has a default rule hit (the gci alias), so a leak of the default rules shows
    function New-TestProject
    {
        PARAM([hashtable]$Files = @{})
        $root = join-path -path $TestDrive -childPath ([guid]::NewGuid().Guid)
        $source = @{
            'moduleForgeConfig.xml' = ''
            'source/functions/Get-Thing.ps1' = 'function Get-Thing { gci; Get-Foo; [PSCustomObject]@{a=1} }'
            'source/functions/Get-Thing.Tests.ps1' = 'gci; Get-Foo'
        }
        #The given files replace the defaults, such as a moduleForgeConfig.xml with settings
        foreach($key in $Files.Keys){ $source[$key] = $Files[$key] }
        foreach($item in $source.GetEnumerator())
        {
            $path = join-path -path $root -childPath $item.Key
            $null = new-item -Path $path -ItemType File -Force
            set-content -LiteralPath $path -Value $item.Value
        }
        $root
    }

    function Invoke-TestProject
    {
        PARAM([string]$Path,[hashtable]$Splat = @{})
        & $scriptPath -ProjectPath $Path -InformationAction SilentlyContinue @Splat
    }
}

Describe 'Invoke-MFProjectRules with nothing to run' {
    It 'Should do nothing with no PSScriptAnalyzer folder' {
        (Invoke-TestProject (New-TestProject)).HasRuleSets | Should -BeFalse
    }
    It 'Should do nothing if the only file in the folder is disabled' {
        $project = New-TestProject @{ 'PSScriptAnalyzer/clm.psd1.example' = $clmSettings }
        (Invoke-TestProject $project).HasRuleSets | Should -BeFalse
    }
    It 'Should do nothing with an empty rule folder' {
        $project = New-TestProject @{ 'PSScriptAnalyzer/rules/Empty/readme.txt' = 'nothing here' }
        (Invoke-TestProject $project).HasRuleSets | Should -BeFalse
    }
    It 'Should not write a report' {
        $reportPath = join-path $TestDrive 'nothingToRun.md'
        $null = Invoke-TestProject (New-TestProject) @{ ReportPath = $reportPath }
        $reportPath | Should -Not -Exist
    }
}

Describe 'Invoke-MFProjectRules settings files' {
    It 'Should run the named rule and nothing else' {
        $result = Invoke-TestProject (New-TestProject @{ 'PSScriptAnalyzer/clm.psd1' = $clmSettings })
        $result.RuleSets.Status | Should -Be 'Findings'
        $result.RuleSets.Findings.RuleName | Should -Be 'PSUseConstrainedLanguageMode'
    }
    It 'Should keep default rules out when the file has no IncludeRules' {
        $project = New-TestProject @{ 'PSScriptAnalyzer/clm.psd1' = '@{ Rules = @{ PSUseConstrainedLanguageMode = @{ Enable = $true } } }' }
        (Invoke-TestProject $project).RuleSets.Findings.RuleName | Should -Be 'PSUseConstrainedLanguageMode'
    }
    It 'Should keep default rules out when the file asks for them' {
        $settings = "@{ IncludeDefaultRules = `$true; IncludeRules = @('PSUseConstrainedLanguageMode'); Rules = @{ PSUseConstrainedLanguageMode = @{ Enable = `$true } } }"
        $project = New-TestProject @{ 'PSScriptAnalyzer/clm.psd1' = $settings }
        (Invoke-TestProject $project).RuleSets.Findings.RuleName | Should -Be 'PSUseConstrainedLanguageMode'
    }
    It 'Should ignore a CustomRulePath in a settings file, so it never loads rule code from outside the rules folder' {
        #A module that leaves a marker file when it's imported, which PSScriptAnalyzer does to load custom rules
        $marker = join-path $TestDrive "$([guid]::NewGuid().Guid).loaded"
        $outsideRule = "New-Item -Path '$marker' -ItemType File -Force | Out-Null`n$customRule"
        $settings = "@{ IncludeRules = @('PSAvoidUsingCmdletAliases'); CustomRulePath = @('elsewhere/rules'); RecurseCustomRulePath = `$true }"
        $project = New-TestProject @{ 'PSScriptAnalyzer/alias.psd1' = $settings; 'elsewhere/rules/Outside/Outside.psm1' = $outsideRule }
        $result = Invoke-TestProject $project
        $result.RuleSets.Findings.RuleName | Should -Be 'PSAvoidUsingCmdletAliases'
        $marker | Should -Not -Exist
    }
    It 'Should return only its result' {
        $output = @(Invoke-TestProject (New-TestProject @{ 'PSScriptAnalyzer/clm.psd1' = $clmSettings }))
        $output | Should -HaveCount 1
        $output[0].HasRuleSets | Should -BeTrue
    }
    It 'Should run a default rule the file deliberately names' {
        $project = New-TestProject @{ 'PSScriptAnalyzer/alias.psd1' = "@{ IncludeRules = @('PSAvoidUsingCmdletAliases') }" }
        (Invoke-TestProject $project).RuleSets.Findings.RuleName | Should -Be 'PSAvoidUsingCmdletAliases'
    }
    It 'Should report a misspelled rule as not run' {
        $project = New-TestProject @{ 'PSScriptAnalyzer/typo.psd1' = "@{ IncludeRules = @('PSUseConstrainedLanguageMod') }" }
        $result = (Invoke-TestProject $project).RuleSets
        $result.Status | Should -Be 'NotRun'
        $result.Detail | Should -Match 'PSUseConstrainedLanguageMod not found'
    }
    It 'Should report a wildcard as not run' {
        $project = New-TestProject @{ 'PSScriptAnalyzer/all.psd1' = "@{ IncludeRules = @('PS*') }" }
        (Invoke-TestProject $project).RuleSets.Status | Should -Be 'NotRun'
    }
    It 'Should report a file naming no rules as not run' {
        $project = New-TestProject @{ 'PSScriptAnalyzer/none.psd1' = "@{ ExcludeRules = @('PSAvoidUsingCmdletAliases') }" }
        (Invoke-TestProject $project).RuleSets.Status | Should -Be 'NotRun'
    }
    It 'Should report an unreadable file as not run' {
        $project = New-TestProject @{ 'PSScriptAnalyzer/bad.psd1' = '@{ not valid' }
        (Invoke-TestProject $project).RuleSets.Status | Should -Be 'NotRun'
    }
    It 'Should not call a default-off rule with no Enable clean' {
        $project = New-TestProject @{ 'PSScriptAnalyzer/clm.psd1' = "@{ IncludeRules = @('PSUseConstrainedLanguageMode') }" }
        $result = (Invoke-TestProject $project).RuleSets
        $result.Status | Should -Be 'Unconfirmed'
        $result.Detail | Should -Match 'PSUseConstrainedLanguageMode'
    }
}

Describe 'Invoke-MFProjectRules custom rules' {
    It 'Should run a rule folder without the default rules' {
        $result = (Invoke-TestProject (New-TestProject @{ 'PSScriptAnalyzer/rules/MyRules/MyRules.psm1' = $customRule })).RuleSets
        $result.Type | Should -Be 'Custom rules'
        $result.Findings.RuleName | Should -Be 'Measure-NoFoo'
    }
    It 'Should run a rule module placed directly in the rules folder' {
        $result = (Invoke-TestProject (New-TestProject @{ 'PSScriptAnalyzer/rules/MyRules.psm1' = $customRule })).RuleSets
        $result.Findings.RuleName | Should -Be 'Measure-NoFoo'
    }
    It 'Should keep default rules out with a settings file beside the source file' {
        $project = New-TestProject @{
            'PSScriptAnalyzer/rules/MyRules/MyRules.psm1' = $customRule
            'source/functions/PSScriptAnalyzerSettings.psd1' = '@{ IncludeDefaultRules = $true }'
        }
        (Invoke-TestProject $project).RuleSets.Findings.RuleName | Should -Be 'Measure-NoFoo'
    }
    It 'Should report a rule that throws as failed, not clean' {
        $result = (Invoke-TestProject (New-TestProject @{ 'PSScriptAnalyzer/rules/Throws/Throws.psm1' = $throwingRule })).RuleSets
        $result.Status | Should -Be 'Failed'
        $result.Detail | Should -Match 'rule blew up'
    }
    It 'Should report a module with a syntax error as failed' {
        $project = New-TestProject @{ 'PSScriptAnalyzer/rules/Broken/Broken.psm1' = 'function Measure-Bad { this is { broken' }
        (Invoke-TestProject $project).RuleSets.Status | Should -Be 'Failed'
    }
}

Describe 'Invoke-MFProjectRules scanning' {
    It 'Should scan classes as well as functions' {
        $project = New-TestProject @{
            'PSScriptAnalyzer/clm.psd1' = $clmSettings
            'source/classes/MyClass.ps1' = 'class MyClass { [string]$Name }'
        }
        (Invoke-TestProject $project).RuleSets.Findings.ScriptName | Should -Contain 'MyClass.ps1'
    }
    It 'Should scan exported functions in source/public' {
        $project = New-TestProject @{
            'PSScriptAnalyzer/clm.psd1' = $clmSettings
            'source/public/Get-Thing.ps1' = 'function Get-Thing { [PSCustomObject]@{ Name = 1 } }'
        }
        (Invoke-TestProject $project).RuleSets.Findings.ScriptName | Should -Contain 'Get-Thing.ps1'
    }
    It 'Should not count parser notes about classes in other files as findings' {
        #Each file is analysed alone, so a class from another file is reported as TypeNotFound by PSScriptAnalyzer
        $project = New-TestProject @{
            'PSScriptAnalyzer/rules/MyRules/MyRules.psm1' = $customRule
            'source/classes/BaseThing.ps1' = 'class BaseThing { [string]$Name }'
            'source/classes/ChildThing.ps1' = 'class ChildThing : BaseThing { [int]$Size }'
        }
        $result = Invoke-TestProject $project
        $result.RuleSets.Findings.RuleName | Should -Not -Contain 'TypeNotFound'
        $result.RuleSets.Findings.RuleName | Should -Contain 'Measure-NoFoo'
    }
    It 'Should not scan test files' {
        $project = New-TestProject @{ 'PSScriptAnalyzer/rules/MyRules/MyRules.psm1' = $customRule }
        (Invoke-TestProject $project).RuleSets.Findings.ScriptName | Should -Not -Contain 'Get-Thing.Tests.ps1'
    }
    It 'Should not scan outside the source folders' {
        $project = New-TestProject @{
            'PSScriptAnalyzer/rules/MyRules/MyRules.psm1' = $customRule
            'source/resource/template.ps1' = 'Get-Foo'
        }
        (Invoke-TestProject $project).RuleSets.Findings.ScriptName | Should -Not -Contain 'template.ps1'
    }
    It 'Should list findings in line order within a file' {
        $settings = "@{ IncludeRules = @('PSAvoidUsingCmdletAliases','PSUseConstrainedLanguageMode'); Rules = @{ PSUseConstrainedLanguageMode = @{ Enable = `$true } } }"
        $project = New-TestProject @{
            'PSScriptAnalyzer/mixed.psd1' = $settings
            'source/functions/Get-Other.ps1' = "[PSCustomObject]@{a=1}`ngci`n[PSCustomObject]@{a=2}"
        }
        ((Invoke-TestProject $project).RuleSets.Findings | Where-Object { $_.ScriptName -eq 'Get-Other.ps1' }).Line | Should -Be @(1,2,3)
    }
    It 'Should list findings on one line in column order, the same every run' {
        #PSScriptAnalyzer runs its rules at once, so without a column these two come back in either order
        $settings = "@{ IncludeRules = @('PSAvoidUsingCmdletAliases','PSUseConstrainedLanguageMode'); Rules = @{ PSUseConstrainedLanguageMode = @{ Enable = `$true } } }"
        $project = New-TestProject @{
            'PSScriptAnalyzer/mixed.psd1' = $settings
            'source/functions/Get-Other.ps1' = 'gci; [PSCustomObject]@{a=1}; gci; [PSCustomObject]@{a=2}; gci'
        }
        foreach($attempt in 1..3)
        {
            ((Invoke-TestProject $project).RuleSets.Findings | Where-Object { $_.ScriptName -eq 'Get-Other.ps1' }).Column | Should -Be @(1,6,30,35,59)
        }
    }
    It 'Should say how many files it checked' {
        $project = New-TestProject @{
            'PSScriptAnalyzer/rules/MyRules/MyRules.psm1' = $customRule
            'source/private/Get-Other.ps1' = 'Get-Foo'
        }
        (Invoke-TestProject $project).Files | Should -Be 2
    }
    It 'Should check only the files -Path names, from the project root or in full' {
        $project = New-TestProject @{
            'PSScriptAnalyzer/rules/MyRules/MyRules.psm1' = $customRule
            'source/private/Get-Other.ps1' = 'Get-Foo'
            'source/private/Get-Third.ps1' = 'Get-Foo'
        }
        $full = Join-Path -Path $project -ChildPath 'source/private/Get-Third.ps1'
        $result = Invoke-TestProject $project @{ Path = @('source/private/Get-Other.ps1', $full) }
        $result.Files | Should -Be 2
        @($result.RuleSets.Findings.ScriptName | Sort-Object) | Should -Be @('Get-Other.ps1', 'Get-Third.ps1')
    }
    It 'Should leave out the files -Path names that it wouldn''t scan, or that are gone' {
        $project = New-TestProject @{
            'PSScriptAnalyzer/rules/MyRules/MyRules.psm1' = $customRule
            'source/resource/template.ps1' = 'Get-Foo'
        }
        $result = Invoke-TestProject $project @{ Path = @('README.md', 'source/resource/template.ps1', 'source/functions/Get-Thing.Tests.ps1', 'source/functions/Gone.ps1') }
        $result.Files | Should -Be 0
        $result.RuleSets.Findings | Should -BeNullOrEmpty
    }
    It 'Should check nothing when -Path is empty' {
        $project = New-TestProject @{ 'PSScriptAnalyzer/rules/MyRules/MyRules.psm1' = $customRule }
        $result = Invoke-TestProject $project @{ Path = @() }
        $result.Files | Should -Be 0
        $result.RuleSets.Findings | Should -BeNullOrEmpty
    }
    It 'Should cope with a source folder holding no scripts, as scaffolded projects have' {
        $project = New-TestProject @{
            'PSScriptAnalyzer/clm.psd1' = $clmSettings
            'source/classes/.gitignore' = ''
        }
        (Invoke-TestProject $project).RuleSets.Status | Should -Be 'Findings'
    }
}

Describe 'Invoke-MFProjectRules several rule sets at once' {
    BeforeAll{
        $realStartJob = Get-Command -Name 'Microsoft.PowerShell.Core\Start-Job'
        #Every kind of rule set, over findings that share a line, a finding that spans lines, and a class another file defines
        $atOnceProject = New-TestProject @{
            'PSScriptAnalyzer/clm.psd1' = $clmSettings
            'PSScriptAnalyzer/mixed.psd1' = "@{ IncludeRules = @('PSAvoidUsingCmdletAliases','PSUseConstrainedLanguageMode'); Rules = @{ PSUseConstrainedLanguageMode = @{ Enable = `$true } } }"
            'PSScriptAnalyzer/typo.psd1' = "@{ IncludeRules = @('PSNotARule') }"
            'PSScriptAnalyzer/rules/MyRules/MyRules.psm1' = $customRule
            'PSScriptAnalyzer/rules/Throws/Throws.psm1' = $throwingRule
            'PSScriptAnalyzer/rules/Broken/Broken.psm1' = 'function Measure-Bad { this is { broken'
            'source/functions/Get-Other.ps1' = "[PSCustomObject]@{a=1}; gci; Get-Foo`ngci`nGet-Foo -Name 1`n[PSCustomObject]@{`n    a = 2`n}"
            'source/classes/BaseThing.ps1' = 'class BaseThing { [string]$Name }'
            'source/classes/ChildThing.ps1' = 'class ChildThing : BaseThing { [int]$Size }'
        }
        function Invoke-AtOnce
        {
            #The result, and the lines it printed, in the order it printed them
            PARAM([int]$Limit)
            $output = & $scriptPath -ProjectPath $atOnceProject -ThrottleLimit $Limit 6>&1
            @{
                Result = $output | Where-Object { $_ -isnot [System.Management.Automation.InformationRecord] }
                Printed = @($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] } | ForEach-Object { "$_" })
            }
        }
        #Everything a caller can read from a finding, as text
        function Get-FindingText
        {
            PARAM([object]$Result)
            foreach($ruleSet in $Result.RuleSets)
            {
                foreach($finding in $ruleSet.Findings)
                {
                    @(
                        $ruleSet.Name, $finding.GetType().FullName, $finding.RuleName, $finding.Severity, $finding.ScriptPath, $finding.ScriptName
                        $finding.Line, $finding.Column, $finding.Message, $finding.Extent.Text
                        $finding.Extent.StartLineNumber, $finding.Extent.StartColumnNumber, $finding.Extent.EndLineNumber, $finding.Extent.EndColumnNumber
                        @($finding.SuggestedCorrections | ForEach-Object { "$($_.StartLineNumber):$($_.StartColumnNumber)-$($_.EndLineNumber):$($_.EndColumnNumber) $($_.Text) $($_.Description)" }) -join ';'
                    ) -join '|'
                }
            }
        }
        $oneByOne = Invoke-AtOnce -Limit 1
        $together = Invoke-AtOnce -Limit 3
    }
    It 'Should give each rule set the same status and detail as one after another' {
        $together.Result.RuleSets.Name | Should -Be $oneByOne.Result.RuleSets.Name
        $together.Result.RuleSets.Status | Should -Be $oneByOne.Result.RuleSets.Status
        $together.Result.RuleSets.Detail | Should -Be $oneByOne.Result.RuleSets.Detail
        #Not all Clean, which two empty runs would also be
        $together.Result.RuleSets.Status | Sort-Object -Unique | Should -Be @('Failed','Findings','NotRun')
    }
    It 'Should give the same findings, in the same order, with the same text and position' {
        $expected = @(Get-FindingText $oneByOne.Result)
        $expected.Count | Should -BeGreaterThan 6
        @(Get-FindingText $together.Result) | Should -Be $expected
    }
    It 'Should keep the whole text of a finding that spans lines' {
        $spanning = $together.Result.RuleSets.Where{ $_.Name -eq 'clm' }.Findings | Where-Object { $_.Extent.EndLineNumber -gt $_.Extent.StartLineNumber }
        $spanning.Extent.Text | Should -Match '^\[PSCustomObject\]@\{\r?\n\s+a = 2\r?\n\}$'
    }
    It 'Should keep a finding''s suggested correction' {
        $alias = $together.Result.RuleSets.Where{ $_.Name -eq 'mixed' }.Findings | Where-Object { $_.RuleName -eq 'PSAvoidUsingCmdletAliases' } | Select-Object -First 1
        $alias.SuggestedCorrections.Text | Should -Be 'Get-ChildItem'
    }
    It 'Should still leave out parser notes about classes in other files' {
        $together.Result.RuleSets.Findings.RuleName | Should -Not -Contain 'TypeNotFound'
    }
    It 'Should write the same report and print the same lines in the same order' {
        $together.Result.Report | Should -Be $oneByOne.Result.Report
        $together.Printed | Should -Be $oneByOne.Printed
        $together.Printed.Count | Should -BeGreaterThan 6
    }
    It 'Should start a process for each share of the files, and each rule set it can''t call, and none with -ThrottleLimit 1' {
        Mock Start-Job { & $realStartJob @PesterBoundParameters }
        $null = & $scriptPath -ProjectPath $atOnceProject -ThrottleLimit 2 -InformationAction SilentlyContinue
        #Two shares, the two settings files, and the module that doesn't load
        Should -Invoke Start-Job -Times 5 -Exactly
        $null = & $scriptPath -ProjectPath $atOnceProject -ThrottleLimit 1 -InformationAction SilentlyContinue
        Should -Invoke Start-Job -Times 5 -Exactly
    }
    It 'Should run them one after another without being asked, in a project this small' {
        Mock Start-Job { & $realStartJob @PesterBoundParameters }
        $result = & $scriptPath -ProjectPath $atOnceProject -InformationAction SilentlyContinue
        Should -Invoke Start-Job -Times 0 -Exactly
        @(Get-FindingText $result) | Should -Be @(Get-FindingText $oneByOne.Result)
    }
    It 'Should run a rule set here when a process for it can''t start' {
        Mock Start-Job { throw 'no more processes' }
        $result = & $scriptPath -ProjectPath $atOnceProject -ThrottleLimit 2 -InformationAction SilentlyContinue
        $result.RuleSets.Status | Should -Be $oneByOne.Result.RuleSets.Status
        @(Get-FindingText $result) | Should -Be @(Get-FindingText $oneByOne.Result)
    }
    It 'Should run a rule set here when its process gives no result' {
        Mock Start-Job { & $realStartJob -ScriptBlock { 'not a result' } }
        $result = & $scriptPath -ProjectPath $atOnceProject -ThrottleLimit 2 -InformationAction SilentlyContinue
        @(Get-FindingText $result) | Should -Be @(Get-FindingText $oneByOne.Result)
    }
}

Describe 'Invoke-MFProjectRules calling rules directly, with -ThrottleLimit <Limit>' -ForEach @( @{ Limit = 1 }, @{ Limit = 2 } ) {
    BeforeAll{
        #The same rule name as $customRule, finding something else
        $sameName = $customRule.Replace("'Get-Foo'", "'gci'").Replace('Get-Foo is banned', 'gci is banned')
        $tokenRule = @'
function Measure-NoFooToken {
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][System.Management.Automation.Language.Token[]]$TestToken)
    process {
        foreach($token in $TestToken){
            if($token.Text -eq 'Get-Foo'){
                [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{ Message = 'Get-Foo token'; Extent = $token.Extent; RuleName = 'Measure-NoFooToken'; Severity = 'Warning' }
            }
        }
    }
}
Export-ModuleMember -Function Measure-*
'@
        $everyBlock = @'
function Measure-EveryBlock {
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][System.Management.Automation.Language.ScriptBlockAst]$ScriptBlockAst)
    process { [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{ Message = 'A script block'; Extent = $ScriptBlockAst.Extent; RuleName = 'Measure-EveryBlock'; Severity = 'Information' } }
}
Export-ModuleMember -Function Measure-*
'@
        $writesError = $customRule.Replace('process {', "process { Write-Error 'rule wrote an error'")
        $directProject = New-TestProject @{
            'PSScriptAnalyzer/rules/Direct/Direct.psm1' = $customRule
            'PSScriptAnalyzer/rules/EveryBlock/EveryBlock.psm1' = $everyBlock
            'PSScriptAnalyzer/rules/SameName/SameName.psm1' = $sameName
            'PSScriptAnalyzer/rules/Tokens/Tokens.psm1' = $tokenRule
            'PSScriptAnalyzer/rules/Two/One/One.psm1' = $customRule
            'PSScriptAnalyzer/rules/Two/Other/Other.psm1' = $everyBlock
            'PSScriptAnalyzer/rules/Misnamed/Other.psm1' = $customRule
            'PSScriptAnalyzer/rules/WritesError/WritesError.psm1' = $writesError
            'source/functions/Get-Allowed.ps1' = "function Get-Allowed { [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-NoFoo', '', Justification = 'Allowed here')] param() Get-Foo; & { 1 } }"
        }
        #A temp folder of its own, so another run at the same time can't leave anything in it. TMP on Windows, TMPDIR elsewhere
        $ownTemp = Join-Path $TestDrive "temp$Limit"
        $null = New-Item -ItemType Directory -Path $ownTemp
        $savedTemp = @{ TMP = $env:TMP; TMPDIR = $env:TMPDIR }
        try
        {
            $env:TMP = $ownTemp
            $env:TMPDIR = $ownTemp
            $output = & $scriptPath -ProjectPath $directProject -ThrottleLimit $Limit -InformationAction SilentlyContinue -Verbose 4>&1
        }
        finally
        {
            $env:TMP = $savedTemp.TMP
            $env:TMPDIR = $savedTemp.TMPDIR
        }
        $directSets = @{}
        ($output | Where-Object { $_ -isnot [System.Management.Automation.VerboseRecord] }).RuleSets | ForEach-Object { $directSets[$_.Name] = $_ }
        #The script's own lines, not PSScriptAnalyzer's as it loads
        $said = @($output | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] -and "$_" -match 'rule sets to run|: runs through' } | ForEach-Object { "$_" })
    }
    It 'Should call the rules of every rule set it can, as falling back to PSScriptAnalyzer is right but slow' {
        $said -join "`n" | Should -Match '7 rule sets to run, 4 of them called directly'
        $said.Where{ $_ -like '*gave an error' } | Should -Be 'WritesError: runs through PSScriptAnalyzer, as calling its rules directly gave an error'
    }
    It 'Should still leave out a finding the code suppresses' {
        $directSets.Direct.Findings.ScriptName | Should -Be 'Get-Thing.ps1'
    }
    It 'Should keep the findings of rule sets that share a rule name apart' {
        $directSets.Direct.Findings.Message | Should -Be 'Get-Foo is banned'
        $directSets.SameName.Findings.Message | Should -Be 'gci is banned'
    }
    It 'Should give a rule every script block in a file, as PSScriptAnalyzer does' {
        $files = Get-ChildItem -LiteralPath (Join-Path $directProject 'source/functions') -File | Where-Object Name -notlike '*.Tests.ps1'
        $rule = Join-Path $directProject 'PSScriptAnalyzer/rules/EveryBlock/EveryBlock.psm1'
        $expected = @($files | ForEach-Object { Invoke-ScriptAnalyzer -Path $_.FullName -CustomRulePath $rule -Settings @{} } | ForEach-Object { "$($_.ScriptName):$($_.Line):$($_.Column)" })
        #Two files, a function in each, and a script block inside one
        $expected.Count | Should -Be 5
        @($directSets.EveryBlock.Findings | ForEach-Object { "$($_.ScriptName):$($_.Line):$($_.Column)" } | Sort-Object) | Should -Be @($expected | Sort-Object)
    }
    It 'Should run a rule that takes tokens through PSScriptAnalyzer' {
        $said | Should -Contain 'Tokens: runs through PSScriptAnalyzer, as a rule takes something other than a ScriptBlockAst'
        @($directSets.Tokens.Findings.ScriptName | Sort-Object) | Should -Be @('Get-Allowed.ps1', 'Get-Thing.ps1')
    }
    It 'Should run a folder with more than one module through PSScriptAnalyzer' {
        $said | Should -Contain 'Two: runs through PSScriptAnalyzer, as it isn''t one module named for its folder'
        @($directSets.Two.Findings.RuleName | Sort-Object -Unique) | Should -Be @('Measure-EveryBlock', 'Measure-NoFoo')
    }
    It 'Should report a module not named for its folder as failed, as PSScriptAnalyzer finds no rules in it' {
        $directSets.Misnamed.Status | Should -Be 'Failed'
        $directSets.Misnamed.Detail | Should -Match 'Cannot find ScriptAnalyzer rules'
    }
    It 'Should report a rule that writes an error as failed, with the error, and still run the rest' {
        $directSets.WritesError.Status | Should -Be 'Failed'
        $directSets.WritesError.Detail | Should -Match 'rule wrote an error'
        $directSets.Direct.Status | Should -Be 'Findings'
    }
    It 'Should leave no rule module in the session, and no file of its own behind' {
        Get-Module -Name 'Direct', 'EveryBlock', 'SameName', 'MFReplay*' | Should -BeNullOrEmpty
        Get-ChildItem -LiteralPath $ownTemp -Filter 'MFReplay-*' | Should -BeNullOrEmpty
    }
}

Describe 'Invoke-MFProjectRules test rules' {
    BeforeAll{
        $aliasSettings = "@{ IncludeRules = @('PSAvoidUsingCmdletAliases') }"
        $testProject = New-TestProject @{
            'PSScriptAnalyzer/rules/SourceRules/SourceRules.psm1' = $customRule
            'PSScriptAnalyzer/testRules/TestRules/TestRules.psm1' = $customRule
            'PSScriptAnalyzer/testRules/aliases.psd1' = $aliasSettings
            'source/classes/MyClass.Tests.ps1' = 'Get-Foo'
            'tests/Other.Tests.ps1' = 'Get-Foo'
            'tests/fixtures/Helper.ps1' = 'Get-Foo; gci'
        }
        $testRun = Invoke-TestProject $testProject
        $byName = @{}
        $testRun.RuleSets | ForEach-Object { $byName[$_.Name] = $_ }
    }
    It 'Should name a rule set in testRules as checking tests' {
        $byName.TestRules.Type | Should -Be 'Test rules'
        $byName.TestRules.Target | Should -Be 'Tests'
        $byName.aliases.Type | Should -Be 'Test settings'
        $byName.SourceRules.Target | Should -Be 'Source'
    }
    It 'Should check the tests beside the source, in the types'' folders and in the tests folder' {
        @($byName.TestRules.Findings.ScriptName | Sort-Object) | Should -Be @('Get-Thing.Tests.ps1', 'MyClass.Tests.ps1', 'Other.Tests.ps1')
    }
    It 'Should check only test files with test rules, and leave other scripts in the tests folder alone' {
        $byName.TestRules.Findings.ScriptName | Should -Not -Contain 'Get-Thing.ps1'
        $byName.TestRules.Findings.ScriptName | Should -Not -Contain 'Helper.ps1'
        $byName.aliases.Findings.ScriptName | Should -Be 'Get-Thing.Tests.ps1'
    }
    It 'Should still keep test files out of the rule sets for source' {
        $byName.SourceRules.Findings.ScriptName | Should -Be 'Get-Thing.ps1'
    }
    It 'Should count the test files it checked' {
        $testRun.Files | Should -Be 4
    }
    It 'Should run test rules alone, checking only test files' {
        $result = Invoke-TestProject (New-TestProject @{ 'PSScriptAnalyzer/testRules/TestRules.psm1' = $customRule })
        $result.Files | Should -Be 1
        $result.RuleSets.Findings.ScriptName | Should -Be 'Get-Thing.Tests.ps1'
    }
    It 'Should check only the test files -Path names' {
        $result = Invoke-TestProject $testProject @{ Path = @('tests/Other.Tests.ps1') }
        $result.Files | Should -Be 1
        (@($result.RuleSets).Where{ $_.Name -eq 'TestRules' }).Findings.ScriptName | Should -Be 'Other.Tests.ps1'
        (@($result.RuleSets).Where{ $_.Name -eq 'SourceRules' }).Findings | Should -BeNullOrEmpty
    }
    It 'Should show test rule sets in the report by type' {
        $testRun.Report | Should -Match '\|TestRules\|Test rules\|⚠️ Findings\|3\|'
        $testRun.Report | Should -Match '\|aliases\|Test settings\|⚠️ Findings\|1\|'
    }
    It 'Should do nothing with an empty testRules folder' {
        $project = New-TestProject @{ 'PSScriptAnalyzer/testRules/readme.txt' = 'nothing here' }
        (Invoke-TestProject $project).HasRuleSets | Should -BeFalse
    }
}

Describe 'Invoke-MFProjectRules compatibility' {
    BeforeAll{
        #The settings file Add-MFProjectRules ships, so the test checks what projects get
        $compatibility = Get-Content -Raw -Path (join-path -path $projectRoot -childPath 'source/resource/projectRules/compatibility.psd1')
        $config = { param([string]$Minimum) [System.Management.Automation.PSSerializer]::Serialize(@{ MinimumPsVersion = $Minimum }) }
        #A ternary operator from 7.0, -AdditionalChildPath and [semver] from 6.0, and Get-WmiObject, which 7.0 doesn't have
        $newer = 'function Get-New { $a = $true ? 1 : 2; Join-Path -Path a -ChildPath b -AdditionalChildPath c; [semver]"1.0.0"; Get-WmiObject -Class Win32_BIOS }'
        $compatibleFor = {
            param([string]$Minimum, [string]$Settings = $compatibility)
            $files = @{ 'PSScriptAnalyzer/compatibility.psd1' = $Settings; 'source/functions/Get-New.ps1' = $newer }
            if($Minimum){ $files['moduleForgeConfig.xml'] = & $config $Minimum }
            Invoke-TestProject (New-TestProject $files)
        }
    }
    It 'Should check syntax, commands and types against a MinimumPsVersion of 5.1' {
        $set = (& $compatibleFor '5.1').RuleSets
        $set.Status | Should -Be 'Findings'
        @($set.Findings.RuleName | Sort-Object -Unique) | Should -Be @('PSUseCompatibleCommands', 'PSUseCompatibleSyntax', 'PSUseCompatibleTypes')
        $set.Findings.Message | Where-Object { $_ -like '*ternary*' } | Should -Not -BeNullOrEmpty
    }
    It 'Should check commands against the 7.0 profile, with no syntax to check, for a MinimumPsVersion of 7.0' {
        $set = (& $compatibleFor '7.0').RuleSets
        @($set.Findings.RuleName | Sort-Object -Unique) | Should -Be @('PSUseCompatibleCommands')
        $set.Findings.Message | Should -Match 'Get-WmiObject'
    }
    It 'Should say there is nothing to check for a MinimumPsVersion after 7.0, rather than report it as checked' {
        $result = & $compatibleFor '7.6'
        $result.RuleSets.Status | Should -Be 'Clean'
        $result.RuleSets.Detail | Should -Match 'nothing to check, as MinimumPsVersion is 7\.6'
        $result.Report | Should -Match '_compatibility: nothing to check'
    }
    It 'Should show the reason in the table when other rule sets have findings' {
        $files = @{ 'PSScriptAnalyzer/compatibility.psd1' = $compatibility; 'PSScriptAnalyzer/rules/NoFoo.psm1' = $customRule; 'moduleForgeConfig.xml' = (& $config '7.6') }
        (Invoke-TestProject (New-TestProject $files)).Report | Should -Match '\|compatibility\|Settings\|✅ Clean: nothing to check'
    }
    It 'Should keep the targets a settings file gives' {
        $own = "@{ IncludeRules = @('PSUseCompatibleSyntax'); Rules = @{ PSUseCompatibleSyntax = @{ Enable = `$true; TargetVersions = @('5.1') } } }"
        $set = (& $compatibleFor '7.6' $own).RuleSets
        $set.Status | Should -Be 'Findings'
        $set.Findings.RuleName | Sort-Object -Unique | Should -Be 'PSUseCompatibleSyntax'
    }
    It 'Should not run without a MinimumPsVersion to check against' {
        $set = (& $compatibleFor '').RuleSets
        $set.Status | Should -Be 'NotRun'
        $set.Detail | Should -Be 'no MinimumPsVersion in moduleForgeConfig.xml to check against'
    }
}

Describe 'Invoke-MFProjectRules installing PSScriptAnalyzer' {
    BeforeAll{
        $installedVersion = (Get-Module -ListAvailable PSScriptAnalyzer | Sort-Object -Property Version -Descending | Select-Object -First 1).Version
        #Pinned to the version on this machine, so the exact import that follows the mocked install works
        $installProject = New-TestProject @{
            'PSScriptAnalyzer/clm.psd1' = $clmSettings
            'BuildDependencies.psd1' = "@{ 'PSScriptAnalyzer' = @{ version = '[$installedVersion, ]'; repository = 'PSGallery' } }"
        }
    }
    BeforeEach{
        #Never install anything for real
        Mock Install-PSResource {}
        Mock Install-Module {}
        Mock Find-Module { [PSCustomObject]@{ Version = '999.0.0' } }
        Mock Get-InstalledPSResource { [PSCustomObject]@{ Name = 'PSScriptAnalyzer'; Version = $installedVersion; Prerelease = $null } }
        #This machine's own list, which another test may be changing at the time
        Mock Get-PSResourceRepository { [PSCustomObject]@{ Name = 'PSGallery'; Uri = [uri]'https://www.powershellgallery.com/api/v2' } }
    }
    It 'Should install through the shared installer, at the pinned version' {
        $result = Invoke-TestProject $installProject @{ InstallPSScriptAnalyzer = $true }
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter { $RequiredResource -and $RequiredResource.ContainsKey('PSScriptAnalyzer') }
        Should -Invoke Install-Module -Times 0 -Exactly
        $result.Report | Should -Match "\*\*PSScriptAnalyzer:\*\* $([regex]::Escape("$installedVersion")) · pinned \[$([regex]::Escape("$installedVersion")), \] in BuildDependencies\.psd1"
    }
    It 'Should fall back to the latest from PSGallery when the shared installer is not beside it' {
        $alone = Join-Path $TestDrive 'aloneScript'
        $null = New-Item -ItemType Directory -Path $alone -Force
        Copy-Item -Path $scriptPath -Destination $alone
        $result = & (Join-Path $alone 'Invoke-MFProjectRules.ps1') -ProjectPath $installProject -InstallPSScriptAnalyzer -InformationAction SilentlyContinue
        Should -Invoke Install-Module -Times 1 -Exactly
        Should -Invoke Install-PSResource -Times 0 -Exactly
        $result.Report | Should -Match '\*\*PSScriptAnalyzer:\*\* .* · latest from PSGallery'
    }
    It 'Should say it used what was already installed when not asked to install' {
        (Invoke-TestProject $installProject).Report | Should -Match '\*\*PSScriptAnalyzer:\*\* .* · already installed'
        Should -Invoke Install-PSResource -Times 0 -Exactly
    }
    It 'Should not install anything with nothing to run' {
        $null = Invoke-TestProject (New-TestProject) @{ InstallPSScriptAnalyzer = $true }
        Should -Invoke Install-PSResource -Times 0 -Exactly
        Should -Invoke Install-Module -Times 0 -Exactly
    }
}

Describe 'Invoke-MFProjectRules report' {
    BeforeAll{
        $mixedProject = New-TestProject @{
            'PSScriptAnalyzer/zeta.psd1' = $clmSettings
            'PSScriptAnalyzer/typo.psd1' = "@{ IncludeRules = @('PSNotARule') }"
            'PSScriptAnalyzer/rules/Throws/Throws.psm1' = $throwingRule
        }
        $mixedReportPath = join-path $TestDrive 'mixed.md'
        $mixed = Invoke-TestProject $mixedProject @{ ReportPath = $mixedReportPath }

        $cleanProject = New-TestProject @{ 'PSScriptAnalyzer/clean.psd1' = "@{ IncludeRules = @('PSUseDeclaredVarsMoreThanAssignments'); Rules = @{ PSUseDeclaredVarsMoreThanAssignments = @{ Enable = `$true } } }" }
        $clean = Invoke-TestProject $cleanProject
    }
    It 'Should sort rule sets by name' {
        $mixed.RuleSets.Name | Should -Be @('Throws','typo','zeta')
    }
    It 'Should open with the marker the Azure DevOps comment job looks for' {
        ($mixed.Report -split "`n")[0] | Should -Be '<!-- moduleforge:project-rules -->'
        ($clean.Report -split "`n")[0] | Should -Be '<!-- moduleforge:project-rules -->'
    }
    It 'Should show each rule set with its status' {
        $mixed.Report | Should -Match '\|Throws\|Custom rules\|❌ Failed: .*\|-\|'
        $mixed.Report | Should -Match '\|typo\|Settings\|❌ Not run: PSNotARule not found\|-\|'
        $mixed.Report | Should -Match '\|zeta\|Settings\|⚠️ Findings\|1\|'
    }
    It 'Should only show detail for rule sets with findings' {
        $mixed.Report | Should -Match '#### zeta'
        $mixed.Report | Should -Not -Match '#### typo'
        $mixed.Report | Should -Not -Match '#### Throws'
    }
    It 'Should show what a single rule found, not its name again' {
        $mixed.Report | Should -Match '\|Finding\|Occurrence\|'
        $mixed.Report | Should -Match 'PSCustomObject.*\|1\|'
        $mixed.Report | Should -Not -Match '\|PSUseConstrainedLanguageMode\|1\|'
    }
    It 'Should show rule names when a rule set has several rules' {
        $settings = "@{ IncludeRules = @('PSAvoidUsingCmdletAliases','PSUseConstrainedLanguageMode'); Rules = @{ PSUseConstrainedLanguageMode = @{ Enable = `$true } } }"
        $report = (Invoke-TestProject (New-TestProject @{ 'PSScriptAnalyzer/mixed.psd1' = $settings })).Report
        $report | Should -Match '\|Rule\|Occurrence\|'
        $report | Should -Match '\|PSAvoidUsingCmdletAliases\|1\|'
        $report | Should -Not -Match '\|Finding\|Occurrence\|'
    }
    It 'Should end with the same Runtime Info as the Pester and PSScriptAnalyzer comments, collapsed' {
        foreach($report in $mixed.Report,$clean.Report)
        {
            $report.Contains("<details><summary>ℹ️ Runtime info</summary>`n`n") | Should -BeTrue
            $report | Should -Match '\*\*OS:\*\* [^\n]*\n\n</details>'
            $report | Should -Match '\*\*PSScriptAnalyzer:\*\* \d+\.\d+\.\d+'
            $report | Should -Match '\*\*PSVersion:\*\* \d+\.\d+'
            $report | Should -Match '\*\*OS:\*\* '
            $report | Should -Match '_This comment was generated automatically by the CI pipeline\._'
        }
    }
    It 'Should save the report when asked' {
        (Get-Content $mixedReportPath -Raw).Trim() | Should -Be $mixed.Report.Trim()
    }
    It 'Should cap tables at the Top value' {
        $files = @{ 'PSScriptAnalyzer/rules/MyRules/MyRules.psm1' = $customRule }
        1..3 | ForEach-Object { $files["source/functions/File$_.ps1"] = 'Get-Foo' }
        $report = (Invoke-TestProject (New-TestProject $files) @{ Top = 2 }).Report
        (($report -split "`n") -match '\.ps1\|').Count | Should -Be 2
    }
    It 'Should keep a pipe in a message from breaking the table' {
        $settings = "@{ IncludeRules = @('PSNot|ARule') }"
        (Invoke-TestProject (New-TestProject @{ 'PSScriptAnalyzer/pipe.psd1' = $settings })).Report | Should -Match 'PSNot\\\|ARule'
    }
    It 'Should shrink to one line when everything is clean' {
        $clean.RuleSets.Status | Should -Be 'Clean'
        $clean.Report | Should -Match '✅ All rule sets clean: `clean`'
        $clean.Report | Should -Not -Match 'Rule set\|Type'
    }
    It 'Should leave the thread active with findings, and closed when clean' {
        $mixed.ThreadStatus | Should -Be 'active'
        $clean.ThreadStatus | Should -Be 'closed'
    }
    It 'Should call findings advisory when -MustPass names none of the sets' {
        $mixed.Report.Contains("_Your project's own standards. Advisory only._") | Should -BeTrue
        $mixed.RuleSets.MustPass | Should -Not -Contain $true
    }
    It 'Should name the sets -MustPass names, matched without regard to case, and mark them' {
        $named = Invoke-TestProject $mixedProject @{ MustPass = @('ZETA', 'NotASet') }
        $named.Report.Contains("_Your project's own standards. Findings in ``zeta`` fail the check, as projectRulesMustPass names them. The rest are advisory._") | Should -BeTrue
        ($named.RuleSets | Where-Object MustPass).Name | Should -Be 'zeta'
    }
    It 'Should say what SecretsScan covers whenever it ran, <Name>' -ForEach @(
        #Stand-ins for the rule set, by its name: one with nothing to find, and one with a finding
        @{ Name = 'clean'; Status = 'Clean'; Settings = "@{ IncludeRules = @('PSUseDeclaredVarsMoreThanAssignments'); Rules = @{ PSUseDeclaredVarsMoreThanAssignments = @{ Enable = `$true } } }" }
        @{ Name = 'with findings'; Status = 'Findings'; Settings = $null }
    ) {
        $text = if($Settings){ $Settings }else{ $clmSettings }
        $ran = Invoke-TestProject (New-TestProject @{ 'PSScriptAnalyzer/SecretsScan.psd1' = $text })
        $ran.RuleSets.Status | Should -Be $Status
        $line = "_⚠️ Warning: SecretsScan only covers the module's PowerShell code. Use a second secret scanner for the whole repository._"
        $ran.Report.Contains("`n$line`n`n<details>") | Should -BeTrue
    }
    It 'Should lead with possible secrets, and say whether they fail the check' {
        $project = New-TestProject @{ 'PSScriptAnalyzer/SecretsScan.psd1' = $clmSettings }
        $advisory = Invoke-TestProject $project
        $count = @($advisory.RuleSets.Findings).Count
        $lead = "### 🧭 Project Rules`n`n⚠️ **SecretsScan found $count possible secret$(if($count -ne 1){ 's' }) in the code.**"
        $advisory.Report.Contains("$lead The check still passes. To have them fail it, run ``Update-MFProject -ProjectRulesMustPass SecretsScan``.") | Should -BeTrue
        (Invoke-TestProject $project @{ MustPass = @('SecretsScan') }).Report.Contains("$lead They fail the check.") | Should -BeTrue
    }
    It 'Should not mention SecretsScan when the project doesn''t have it' {
        $mixed.Report.Contains('SecretsScan') | Should -BeFalse
        $clean.Report.Contains('SecretsScan') | Should -BeFalse
    }
}

Describe 'Project Rules template for <Name>' -ForEach $templates {
    BeforeAll{
        $content = Get-Content -LiteralPath (join-path $projectRoot $Path) -Raw
    }
    It 'Should call the script, with -MustPass only when that copy of it has it' {
        $content | Should -Match 'Invoke-MFProjectRules\.ps1 @rules'
        $content | Should -Match 'InstallPSScriptAnalyzer = \$true'
        $content | Should -Match "Parameters\.ContainsKey\('MustPass'\)\)\{ \`$rules\.MustPass = "
    }
    It 'Should include a working CLM example' {
        $content | Should -Match 'PSUseConstrainedLanguageMode'
        $content | Should -Match 'Enable = \$true'
    }
}
