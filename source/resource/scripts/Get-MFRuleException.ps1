<#
    .SYNOPSIS
        Lists the exceptions a change makes to the project's checks, for a reviewer to look at first.

    .DESCRIPTION
        Compares the project as it stands, uncommitted work included, with where it left -Base, and lists each exception
        the change makes to the rules, as a decision to check rather than a fault:

          Suppression  a SuppressMessageAttribute that's new, or whose Justification changed, with its rule, where it
                       applies, and its Justification. Not the one New-MFFunction starts every test file with, for
                       PSUseDeclaredVarsMoreThanAssignments, as it comes with the file and nobody decided it
          Skip         a test newly skipped: -Skip on an It, Context or Describe, or Set-ItResult -Skipped, -Pending or
                       -Inconclusive, with its condition or reason. Also a test file removed while the file it tested is
                       still there
          Setting      a check loosened in moduleForgeConfig.xml: a coverage target lowered, a setting that makes a check
                       fail turned off, a rule set dropped from projectRulesMustPass, or a test runner dropped
          RuleSet      a Project Rules set removed or changed under PSScriptAnalyzer, as a change to a rule can change
                       what it finds
          Lint         a rule newly excluded, or a severity no longer checked, in the lint workflow
          Feed         a feed in BuildRepositories.psd1 newly given a token, or whose address changed, as that's where the
                       token is sent
          Template     one of ModuleForge's workflows, pipelines or scripts/ files changed or removed, with how many lines, as
                       they run the checks. Expected when Update-MFProjectTemplate updated them, which this can't tell from
                       an edit without ModuleForge. Invoke-MFPreFlight can, so it lists only the edits

        Suppressions and skips are read from each changed file's syntax, on both sides, so reformatting one isn't listed.
        One that was in a deleted file isn't listed either, wherever it is now, so moving files, committed or not, or
        under Invoke-MFPreFlight -Snapshot, which copies uncommitted work in as new files, lists nothing. Only files
        changed since -Base are read, so it's quick on a large project.

        Standalone, so CI can run it without installing ModuleForge. It keeps its own copy of the defaults
        Get-MFCheckSetting gives a setting the config hasn't got, and a test checks the two agree. Advisory only: it never
        throws for what it finds, only when git or the project can't be read.

    .EXAMPLE
        .\scripts\Get-MFRuleException.ps1 -Base origin/main

        Lists the exceptions this branch makes since it left main.

    .EXAMPLE
        (.\scripts\Get-MFRuleException.ps1 -Base origin/main).Report

        Shows the same markdown report CI adds to the Project Rules comment on a pull request.

    .OUTPUTS
        [PSCustomObject] - Base, the commit compared with, Exceptions, each with its Kind, Path, Line, Name and Detail, and
        Report (markdown)

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #What the change is compared with, such as origin/main, a commit or a tag. It's compared from where HEAD left it
    [Parameter(Mandatory)]
    [string]$Base,
    #Root path of the project. Walks up from this script's directory to moduleForgeConfig.xml by default
    [Parameter()]
    [string]$ProjectPath,
    #The name the report gives what it compares with, such as main when -Base is HEAD^1 on a pull request's merge commit.
    #-Base by default
    [Parameter()]
    [string]$BaseName,
    #Where to save the markdown report. Nothing is saved if this is omitted
    [Parameter()]
    [string]$ReportPath,
    #Most exceptions named in each table of the report
    [Parameter()]
    [ValidateRange(1,200)]
    [int]$Top = 50
)

if(!$ProjectPath)
{
    $ProjectPath = $PSScriptRoot
    while($ProjectPath -and !(Test-Path -LiteralPath (Join-Path -Path $ProjectPath -ChildPath 'moduleForgeConfig.xml')))
    {
        $ProjectPath = Split-Path -Path $ProjectPath -Parent
    }
    if(!$ProjectPath){ throw "Unable to find moduleForgeConfig.xml above $PSScriptRoot. Give the project with -ProjectPath" }
}
$ProjectPath = (Resolve-Path -LiteralPath $ProjectPath -ErrorAction Stop).ProviderPath
Write-Verbose "Project root: $ProjectPath"

#Get-MFCheckSetting's defaults, for a setting the config hasn't got. A test checks the two agree
$checkDefaults = [ordered]@{
    pesterCoverageRunner        = 'Linux'
    pesterAdditionalRunners     = @()
    pesterCoverageTestsMustPass = $true
    pesterAdditionalMustPass    = $true
    coverageTarget              = 75
    coverageMustPass            = $false
    fileCoverageTarget          = 75
    fileCoverageMustPass        = $false
    noFilesWithZeroCoverage     = $false
    lintMustPass                = $false
    projectRulesMustPass        = @()
}

#The files ModuleForge gives a project to run its checks and releases, so a change to one of the project's own workflows or
#scripts isn't listed. A test checks this against ModuleForge's templates
$workflowNames = 'buildandrelease', 'buildTest', 'docsUpdate', 'finaliseRelease', 'pesterTest', 'projectRules', 'psgalleryRelease', 'releaseHandover', 'releaseModule', 'scriptAnalyzerLintReport', 'simpleSigning'
$scriptNames = @(
    'Add-MFSigningTrust', 'Copy-MFPackageVersion', 'Get-MFAzureSigningRun', 'Get-MFBuildRepository', 'Get-MFCommitSummary', 'Get-MFDependencyRecord'
    'Get-MFReleaseIdentity', 'Get-MFRuleException', 'Get-MFSigningFile', 'Get-MFSigningRun', 'Get-MFTestDependency', 'Get-ReleaseHandoverDecision'
    'Install-MFBuildDependencies', 'Invoke-MFBuildTest', 'Invoke-MFModuleAudit', 'Invoke-MFPackageSigning', 'Invoke-MFPester', 'Invoke-MFProjectRules'
    'New-MFReleaseIdentity', 'New-MFReleaseSbom', 'Test-MFDependencyRecord', 'Test-MFPackageSignature', 'Test-MFReleaseIdentity', 'Test-MFSignedLanguageMode', 'Test-MFSigningSource'
)

#The Justification of the suppression New-MFFunction's test template starts a test file with. A test checks the two agree
$templateJustification = 'PSScriptAnalyzer cannot see Pester BeforeAll scoping'

$exceptions = [Collections.Generic.List[psobject]]::new()
$newException = {
    param([string]$Kind, [string]$Path, [int]$Line, [string]$Name, [string]$Detail)
    $exceptions.Add([PSCustomObject][ordered]@{ Kind = $Kind; Path = $Path; Line = $Line; Name = $Name; Detail = $Detail })
}

#Git writes UTF-8. Read it as UTF-8, so names and messages outside ASCII come through intact on every platform
$previousEncoding = [Console]::OutputEncoding
try
{
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    Push-Location -LiteralPath $ProjectPath
    $mergeBase = "$(git merge-base HEAD $Base 2>$null)".Trim()
    if(!$mergeBase)
    {
        throw "Couldn't find where this branch left $Base. Is it fetched, with the full history, such as fetch-depth: 0?"
    }
    Write-Verbose "Comparing with $mergeBase"

    #The files changed since the merge base, in the working tree, as paths from the project root. -z keeps any path intact
    $changed = [Collections.Generic.List[psobject]]::new()
    #Its notes on line endings go to stderr, and aren't wanted in a CI log
    $fields = @(((git diff --name-status -z -M --relative $mergeBase 2>$null) -join '') -split [char]0 | Where-Object { $_ -ne '' })
    if($LASTEXITCODE){ throw "git couldn't list the files changed since $Base" }
    for($i = 0; $i -lt $fields.Count; $i++)
    {
        $status = $fields[$i].Substring(0, 1)
        if($status -in 'R', 'C')
        {
            $changed.Add([PSCustomObject]@{ Status = $status; BasePath = $fields[$i + 1]; Path = $fields[$i + 2] })
            $i += 2
        }else{
            $path = $fields[$i + 1]
            $changed.Add([PSCustomObject]@{ Status = $status; BasePath = $(if($status -ne 'A'){ $path }); Path = $path })
            $i += 1
        }
    }
    foreach($path in @(git ls-files --others --exclude-standard 2>$null))
    {
        if($path){ $changed.Add([PSCustomObject]@{ Status = 'A'; BasePath = $null; Path = $path }) }
    }
    Write-Verbose "$($changed.Count) files changed"

    #A file's text at the merge base, or nothing when it wasn't there
    $baseText = {
        param([string]$Path)
        if(!$Path){ return $null }
        $lines = @(git show "${mergeBase}:./$Path" 2>$null)
        if($LASTEXITCODE -ne 0){ return $null }
        $lines -join "`n"
    }
    $headText = {
        param([string]$Path)
        $full = Join-Path -Path $ProjectPath -ChildPath $Path
        if(Test-Path -LiteralPath $full -PathType Leaf){ [IO.File]::ReadAllText($full) }
    }

    $parse = {
        param([string]$Text)
        if($null -eq $Text){ return $null }
        $tokens = $errors = $null
        [Management.Automation.Language.Parser]::ParseInput($Text, [ref]$tokens, [ref]$errors)
    }
    $stringValue = {
        param($Ast)
        if($Ast -is [Management.Automation.Language.StringConstantExpressionAst]){ $Ast.Value }
        elseif($Ast){ $Ast.Extent.Text }
    }

    #Suppressions: each SuppressMessageAttribute, with the function, method or script it applies to
    $suppressionsIn = {
        param($Ast)
        if(!$Ast){ return @() }
        foreach($attribute in $Ast.FindAll({ $args[0] -is [Management.Automation.Language.AttributeAst] }, $true))
        {
            if($attribute.TypeName.Name -notmatch '^(System\.)?(Diagnostics\.CodeAnalysis\.)?SuppressMessage(Attribute)?$'){ continue }
            $positional = @($attribute.PositionalArguments)
            $named = @{}
            foreach($argument in $attribute.NamedArguments){ $named[$argument.ArgumentName] = & $stringValue $argument.Argument }
            $owner = 'the whole file'
            $parent = $attribute.Parent
            while($parent)
            {
                if($parent -is [Management.Automation.Language.FunctionDefinitionAst]){ $owner = $parent.Name; break }
                if($parent -is [Management.Automation.Language.FunctionMemberAst]){ $owner = "$($parent.Parent.Name).$($parent.Name)"; break }
                if($parent -is [Management.Automation.Language.TypeDefinitionAst]){ $owner = $parent.Name; break }
                $parent = $parent.Parent
            }
            $rule = "$(if($positional.Count -ge 1){ & $stringValue $positional[0] })"
            $id = "$(if($positional.Count -ge 2){ & $stringValue $positional[1] })"
            [PSCustomObject]@{
                Key           = "$owner|$rule|$id|$($named['Scope'])|$($named['Target'])"
                Owner         = $owner
                Rule          = $rule
                Id            = $id
                Justification = "$($named['Justification'])"
                Line          = $attribute.Extent.StartLineNumber
            }
        }
    }

    #Skips: a block's name from its first string argument or -Name, and the names of the blocks around it
    $blockNames = 'Describe', 'Context', 'It'
    $blockName = {
        param([Management.Automation.Language.CommandAst]$Command)
        $elements = @($Command.CommandElements)
        for($i = 1; $i -lt $elements.Count; $i++)
        {
            $element = $elements[$i]
            if($element -is [Management.Automation.Language.CommandParameterAst])
            {
                if($element.ParameterName -eq 'Name' -and $i + 1 -lt $elements.Count){ return "$(& $stringValue $elements[$i + 1])" }
                if(!$element.Argument -and $element.ParameterName -notin 'Skip', 'Focus'){ $i++ }
                continue
            }
            if($element -is [Management.Automation.Language.StringConstantExpressionAst] -or $element -is [Management.Automation.Language.ExpandableStringExpressionAst]){ return "$(& $stringValue $element)" }
        }
        '(unnamed)'
    }
    $testPath = {
        param($Ast)
        $names = [Collections.Generic.List[string]]::new()
        $parent = $Ast
        while($parent)
        {
            if($parent -is [Management.Automation.Language.CommandAst] -and $parent.GetCommandName() -in $blockNames){ $names.Insert(0, (& $blockName $parent)) }
            $parent = $parent.Parent
        }
        $names -join ' > '
    }
    $skipsIn = {
        param($Ast)
        if(!$Ast){ return @() }
        foreach($command in $Ast.FindAll({ $args[0] -is [Management.Automation.Language.CommandAst] }, $true))
        {
            $commandName = $command.GetCommandName()
            if($commandName -in $blockNames)
            {
                $skip = @($command.CommandElements).Where({ $_ -is [Management.Automation.Language.CommandParameterAst] -and $_.ParameterName -eq 'Skip' }, 'First')[0]
                if(!$skip){ continue }
                #-Skip:$false runs it, so it isn't a skip
                if($skip.Argument -and $skip.Argument.Extent.Text -eq '$false'){ continue }
                $how = if($skip.Argument -and $skip.Argument.Extent.Text -ne '$true'){ "-Skip:$($skip.Argument.Extent.Text), so it's skipped when that's true" }else{ "$commandName -Skip" }
                [PSCustomObject]@{ Key = "$(& $testPath $command)|$how"; Name = (& $testPath $command); How = $how; Line = $command.Extent.StartLineNumber }
            }elseif($commandName -eq 'Set-ItResult'){
                $elements = @($command.CommandElements)
                $result = $elements.Where({ $_ -is [Management.Automation.Language.CommandParameterAst] -and $_.ParameterName -in 'Skipped', 'Pending', 'Inconclusive' }, 'First')[0]
                if(!$result){ continue }
                $because = $null
                for($i = 1; $i -lt $elements.Count - 1; $i++)
                {
                    if($elements[$i] -is [Management.Automation.Language.CommandParameterAst] -and $elements[$i].ParameterName -eq 'Because'){ $because = & $stringValue $elements[$i + 1] }
                }
                $how = "Set-ItResult -$($result.ParameterName)$(if($because){ ", because '$because'" }else{ ', with no -Because' })"
                [PSCustomObject]@{ Key = "$(& $testPath $command)|$how"; Name = (& $testPath $command); How = $how; Line = $command.Extent.StartLineNumber }
            }
        }
    }

    #What the deleted files held, so a suppression or skip that moved to another file isn't new. git sees a move only once
    #the new file is tracked, so one not yet committed, or under preflight's -Snapshot, which copies uncommitted work in
    #as new files, is a deleted file and a new one
    $movedSuppressions = [Collections.Generic.HashSet[string]]::new()
    $movedSkips = [Collections.Generic.HashSet[string]]::new()
    foreach($file in $changed.Where({ $_.Status -eq 'D' -and $_.BasePath -match '\.(ps1|psm1)$' }))
    {
        $deletedAst = & $parse (& $baseText $file.BasePath)
        foreach($suppression in @(& $suppressionsIn $deletedAst)){ $null = $movedSuppressions.Add("$($suppression.Key)|$($suppression.Justification)") }
        if($file.BasePath -match '\.Tests\.ps1$'){ foreach($skip in @(& $skipsIn $deletedAst)){ $null = $movedSkips.Add($skip.Key) } }
    }
    Write-Verbose "$($movedSuppressions.Count) suppressions and $($movedSkips.Count) skips in deleted files"

    foreach($file in $changed.Where({ $_.Status -ne 'D' -and $_.Path -match '\.(ps1|psm1)$' }))
    {
        $headAst = & $parse (& $headText $file.Path)
        $baseAst = & $parse (& $baseText $file.BasePath)

        $before = @{}
        foreach($suppression in @(& $suppressionsIn $baseAst)){ $before[$suppression.Key] = $suppression }
        foreach($suppression in @(& $suppressionsIn $headAst))
        {
            $was = $before[$suppression.Key]
            if($was -and $was.Justification -eq $suppression.Justification){ continue }
            #The line New-MFFunction's test template starts every test file with, word for word, on the whole file. It comes
            #with the file, so listing it for each new test hides the suppressions someone decided. Reworded, or in any
            #other file, it's listed
            if($file.Path -match '\.Tests\.ps1$' -and $suppression.Key -eq 'the whole file|PSUseDeclaredVarsMoreThanAssignments|||' -and $suppression.Justification -eq $templateJustification){ continue }
            if(!$was -and $movedSuppressions.Contains("$($suppression.Key)|$($suppression.Justification)")){ continue }
            $detail = if($was){ "Justification changed from '$($was.Justification)' to '$($suppression.Justification)'" }
                elseif($suppression.Justification){ "Justification: $($suppression.Justification)" }
                else{ 'No Justification' }
            $what = "$($suppression.Rule)$(if($suppression.Id){ " ($($suppression.Id))" }) in $($suppression.Owner)"
            & $newException 'Suppression' $file.Path $suppression.Line $what $detail
        }

        if($file.Path -notmatch '\.Tests\.ps1$'){ continue }
        $skippedBefore = [Collections.Generic.HashSet[string]]::new([string[]]@(@(& $skipsIn $baseAst) | ForEach-Object { $_.Key }))
        foreach($skip in @(& $skipsIn $headAst))
        {
            if($skippedBefore.Contains($skip.Key) -or $movedSkips.Contains($skip.Key)){ continue }
            & $newException 'Skip' $file.Path $skip.Line $skip.Name $skip.How
        }
    }

    #A test file removed while the file it tests is still there, as its tests no longer run
    $sourceFiles = @(Get-ChildItem -LiteralPath (Join-Path -Path $ProjectPath -ChildPath 'source') -Recurse -File -Filter '*.ps1' -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '*.Tests.ps1' })
    foreach($file in $changed.Where({ $_.Status -eq 'D' -and $_.Path -match '\.Tests\.ps1$' }))
    {
        $tested = [IO.Path]::GetFileName($file.Path) -ireplace '\.Tests\.ps1$', '.ps1'
        #A test that moved, such as into tests/, is still there under its own name
        if($changed.Where({ $_.Status -ne 'D' -and [IO.Path]::GetFileName($_.Path) -eq [IO.Path]::GetFileName($file.Path) })){ continue }
        $still = $sourceFiles.Where({ $_.Name -eq $tested }, 'First')[0]
        if(!$still){ continue }
        $count = @(@(& $parse (& $baseText $file.BasePath)).ForEach({ $_.FindAll({ $args[0] -is [Management.Automation.Language.CommandAst] -and $args[0].GetCommandName() -eq 'It' }, $true) })).Count
        $relativeSource = [IO.Path]::GetRelativePath($ProjectPath, $still.FullName).Replace('\', '/')
        & $newException 'Skip' $file.Path 0 '(the whole file)' "Removed, with $(if($count -eq 1){ '1 test' }else{ "$count tests" }), while $relativeSource, which it tested, is still there"
    }

    #Settings: the checks moduleForgeConfig.xml makes fail, on each side, with Get-MFCheckSetting's defaults filled in
    $configName = 'moduleForgeConfig.xml'
    $readSettings = {
        param([string]$Text)
        if(!$Text){ return $null }
        $temporary = [IO.Path]::GetTempFileName()
        try{
            [IO.File]::WriteAllText($temporary, $Text)
            $config = Import-Clixml -LiteralPath $temporary -ErrorAction Stop
        }catch{
            Write-Warning "Couldn't read a $configName to compare its settings: $($_.Exception.Message)"
            return $null
        }finally{
            Remove-Item -LiteralPath $temporary -ErrorAction SilentlyContinue
        }
        $names = if($config -is [Collections.IDictionary]){ @($config.Keys) }else{ @($config.PSObject.Properties.Name) }
        $settings = @{}
        foreach($name in $checkDefaults.Keys)
        {
            $settings[$name] = if($names -contains $name -and $null -ne $config.$name){ $config.$name }else{ $checkDefaults[$name] }
        }
        $settings
    }
    if($changed.Where({ $_.Path -eq $configName -and $_.Status -ne 'A' }))
    {
        $was = & $readSettings (& $baseText $configName)
        $now = & $readSettings (& $headText $configName)
        if($was -and $now)
        {
            foreach($name in 'coverageTarget', 'fileCoverageTarget')
            {
                if([int]$now[$name] -lt [int]$was[$name]){ & $newException 'Setting' $configName 0 $name "Lowered from $($was[$name])% to $($now[$name])%" }
            }
            foreach($name in 'pesterCoverageTestsMustPass', 'pesterAdditionalMustPass', 'coverageMustPass', 'fileCoverageMustPass', 'noFilesWithZeroCoverage', 'lintMustPass')
            {
                if([bool]$was[$name] -and ![bool]$now[$name]){ & $newException 'Setting' $configName 0 $name 'Turned off, so the check no longer fails for it' }
            }
            $dropped = @(@($was.projectRulesMustPass) | Where-Object { "$_" -and "$_" -notin @($now.projectRulesMustPass) })
            if($dropped){ & $newException 'Setting' $configName 0 'projectRulesMustPass' "No longer names $($dropped -join ', '), so their findings no longer fail the check" }
            if("$($was.pesterCoverageRunner)" -ne 'None' -and "$($now.pesterCoverageRunner)" -eq 'None'){ & $newException 'Setting' $configName 0 'pesterCoverageRunner' "Changed from $($was.pesterCoverageRunner) to None, so coverage isn't measured" }
            $runners = @(@($was.pesterAdditionalRunners) | Where-Object { "$_" -and "$_" -notin @($now.pesterAdditionalRunners) })
            if($runners){ & $newException 'Setting' $configName 0 'pesterAdditionalRunners' "No longer runs the tests on $($runners -join ', ')" }
        }
    }

    #Rule sets: a settings file at PSScriptAnalyzer's root, or a folder under rules or testRules, removed or changed
    $ruleSetOf = {
        param([string]$Path)
        if($Path -match '^PSScriptAnalyzer/(?<name>[^/]+)\.psd1$'){ return $Matches.name }
        if($Path -match '^PSScriptAnalyzer/(?<kind>rules|testRules)/(?<name>[^/]+)/'){ return "$($Matches.name)$(if($Matches.kind -eq 'testRules'){ ' (test rules)' })" }
    }
    $ruleSets = [ordered]@{}
    foreach($file in $changed)
    {
        foreach($path in @($file.BasePath, $file.Path) | Select-Object -Unique)
        {
            $name = & $ruleSetOf $path
            if($name -and !$ruleSets.Contains($name)){ $ruleSets[$name] = $path }
        }
    }
    foreach($name in $ruleSets.Keys)
    {
        $path = $ruleSets[$name]
        $folder = if($path -match '^(PSScriptAnalyzer/(rules|testRules)/[^/]+)/'){ $Matches[1] }
        $stillThere = if($folder){ Test-Path -LiteralPath (Join-Path -Path $ProjectPath -ChildPath $folder) }else{ Test-Path -LiteralPath (Join-Path -Path $ProjectPath -ChildPath $path) }
        $wasThere = if($folder){ [bool]"$(git ls-tree -d --name-only $mergeBase -- $folder 2>$null)" }else{ $null -ne (& $baseText $path) }
        if($wasThere -and !$stillThere){ & $newException 'RuleSet' $(if($folder){ $folder }else{ $path }) 0 $name 'Removed, so its findings are no longer reported' }
        elseif($wasThere){ & $newException 'RuleSet' $(if($folder){ $folder }else{ $path }) 0 $name 'Changed, which can change what it finds' }
    }

    #Lint: the rules the lint workflow excludes, and the severities it checks, on each side
    $lintSettings = {
        param([string]$Text)
        if(!$Text){ return $null }
        $lines = $Text -split '\r?\n'
        #A list written as $name = @( ... ), on one line or across several up to a line starting with ). Comments are
        #left out, so a quoted word or a bracket in one isn't read as part of the list
        $read = {
            param([string]$Name)
            $start = -1
            for($i = 0; $i -lt $lines.Count; $i++){ if($lines[$i] -match "^\s*\`$$Name\s*=\s*@\("){ $start = $i; break } }
            if($start -lt 0){ return @() }
            $items = [Collections.Generic.List[string]]::new()
            for($i = $start; $i -lt $lines.Count; $i++)
            {
                $code = $lines[$i] -replace "^((?:[^'#]|'[^']*')*)#.*$", '$1'
                if($i -eq $start){ $code = $code.Substring($code.IndexOf('@(') + 2) }
                $end = $i -gt $start -and $code.TrimStart().StartsWith(')')
                foreach($match in [regex]::Matches($code, "'(?<item>[^']+)'")){ $items.Add($match.Groups['item'].Value) }
                if($end -or ($i -eq $start -and $code.Contains(')'))){ break }
            }
            $items.ToArray()
        }
        @{ Exclude = @(& $read 'excludeRules'); Severity = @(& $read 'severity') }
    }
    foreach($lintPath in '.github/workflows/scriptAnalyzerLintReport.yml', '.azuredevops/pipelines/scriptAnalyzerLintReport.yml')
    {
        if(!$changed.Where({ $_.Path -eq $lintPath -and $_.Status -notin 'A', 'D' })){ continue }
        $was = & $lintSettings (& $baseText $lintPath)
        $now = & $lintSettings (& $headText $lintPath)
        if(!$was -or !$now){ continue }
        foreach($rule in $now.Exclude.Where({ $_ -notin $was.Exclude })){ & $newException 'Lint' $lintPath 0 $rule 'Newly excluded, so lint no longer reports it' }
        foreach($severity in $was.Severity.Where({ $_ -notin $now.Severity })){ & $newException 'Lint' $lintPath 0 $severity 'No longer checked, so lint no longer reports findings at this severity' }
    }

    #Feeds: where each token is sent. The address is in the repository and the token isn't, so a change to one sends the
    #same token somewhere else. Read as data, so nothing in the file runs
    $feedPath = 'BuildRepositories.psd1'
    $tokenFeeds = {
        param([string]$Text)
        $ast = & $parse $Text
        $table = if($ast){ $ast.Find({ $args[0] -is [Management.Automation.Language.HashtableAst] }, $false) }
        #A file that isn't plain data stops every install, which names it, so it has no feeds here
        $data = if($table){ try{ $table.SafeGetValue() }catch{ Write-Verbose "Couldn't read a $($feedPath): $($_.Exception.Message)" } }
        foreach($feed in @($data.Feeds | Where-Object { $_ -is [Collections.IDictionary] -and $_.Token }))
        {
            [PSCustomObject]@{ Name = "$($feed.Name)"; Token = "$($feed.Token)"; Uri = "$($feed.Uri)".TrimEnd('/') }
        }
    }
    if($changed.Where({ $_.Path -eq $feedPath -and $_.Status -ne 'D' }))
    {
        $was = @(& $tokenFeeds (& $baseText $feedPath))
        foreach($feed in @(& $tokenFeeds (& $headText $feedPath)))
        {
            if($was.Where({ $_.Token -eq $feed.Token -and $_.Uri -eq $feed.Uri })){ continue }
            #A value that isn't one of the five names may be a real token, and this goes in a comment
            $secret = if($feed.Token -match '^MF_FEED_TOKEN_[1-5]$'){ $feed.Token.ToUpperInvariant() }else{ 'a token that isn''t one of the five names' }
            $before = $was.Where({ $_.Name -eq $feed.Name -and $_.Token -eq $feed.Token }, 'First')[0]
            & $newException 'Feed' $feedPath 0 $feed.Name "Sends $secret to $($feed.Uri)$(if($before){ ", where it was sent to $($before.Uri)" })"
        }
    }

    #Templates: ModuleForge's own workflows and scripts, changed or removed. One added is a new check, not a looser one, and
    #one that only moved, as an update moves scripts into subfolders, is still there under its own name
    $isTemplate = {
        param([string]$Path)
        $name = [IO.Path]::GetFileNameWithoutExtension($Path)
        ($Path -match '^(\.github/workflows|\.azuredevops/pipelines)/[^/]+\.yml$' -and $name -in $workflowNames) -or ($Path -match '^scripts/.+\.ps1$' -and $name -in $scriptNames)
    }
    foreach($file in $changed.Where({ $_.Status -ne 'A' -and (& $isTemplate $_.BasePath) }))
    {
        $name = [IO.Path]::GetFileName($file.BasePath)
        if($file.Status -eq 'D')
        {
            if(!$changed.Where({ $_.Status -ne 'D' -and [IO.Path]::GetFileName($_.Path) -eq $name })){ & $newException 'Template' $file.Path 0 $name 'Removed' }
            continue
        }
        $counts = "$(git diff --numstat -M $mergeBase -- $file.BasePath $file.Path 2>$null | Select-Object -First 1)" -split '\s+'
        $lines = if($counts[0] -match '^\d+$' -and $counts[1] -match '^\d+$'){ ", $($counts[0]) line$(if($counts[0] -ne '1'){ 's' }) added and $($counts[1]) removed" }
        if($lines -and $counts[0] -eq '0' -and $counts[1] -eq '0'){ continue }
        & $newException 'Template' $file.Path 0 $name "Changed$lines"
    }
}
finally
{
    Pop-Location
    [Console]::OutputEncoding = $previousEncoding
}

#Text from the change was written in the pull request, so it can't add HTML, break a table or mention anyone
$escape = {
    param([string]$Text)
    $Text -replace '<','&lt;' -replace '>','&gt;' -replace '@',"@$([char]0x200B)" -replace '\\','\\' -replace '\|','\|' -replace '`',"'" -replace '\r?\n',' '
}
$plural = { param([int]$Count, [string]$One, [string]$Many) if($Count -eq 1){ "1 $One" }else{ "$Count $Many" } }
$where = { param($Exception) "$(& $escape $Exception.Path)$(if($Exception.Line){ ":$($Exception.Line)" })" }

$report = [Collections.Generic.List[string]]::new()
$report.Add('### 🔎 Exceptions to the checks')
$report.Add('')
$baseLabel = & $escape $(if($BaseName){ $BaseName }else{ $Base })
if(!$exceptions.Count)
{
    $report.Add("✅ **None**: no new suppressions, skipped tests or loosened checks since this left ``$baseLabel``.")
}else{
    $counts = @(
        $suppressions = @($exceptions.Where({ $_.Kind -eq 'Suppression' })).Count
        $skips = @($exceptions.Where({ $_.Kind -eq 'Skip' })).Count
        $loosened = @($exceptions.Where({ $_.Kind -in 'Setting', 'RuleSet', 'Lint' })).Count
        $feeds = @($exceptions.Where({ $_.Kind -eq 'Feed' })).Count
        $templates = @($exceptions.Where({ $_.Kind -eq 'Template' })).Count
        if($suppressions){ & $plural $suppressions 'suppression' 'suppressions' }
        if($skips){ & $plural $skips 'skipped test' 'skipped tests' }
        if($loosened){ & $plural $loosened 'check loosened or changed' 'checks loosened or changed' }
        if($feeds){ & $plural $feeds 'feed given a token or a new address' 'feeds given a token or a new address' }
        if($templates){ & $plural $templates 'ModuleForge workflow or script changed' 'ModuleForge workflows or scripts changed' }
    ) -join ', '
    $report.Add("🔎 **$counts** since this left ``$baseLabel``. Each is a decision to check, not a fault: that it has a reason, and the reason holds.")
    $tables = @(
        @{ Kinds = @('Suppression'); Title = 'Suppressions'; Header = '| Where | Rule, and what it applies to | Reason |' }
        @{ Kinds = @('Skip'); Title = 'Skipped tests'; Header = '| Where | Test | How |' }
        @{ Kinds = @('Setting', 'RuleSet', 'Lint'); Title = 'Checks loosened or changed'; Header = '| Where | What | Change |' }
        @{ Kinds = @('Feed'); Title = 'Where feed tokens are sent'; Note = 'Check each address is one that should have that token.'; Header = '| Where | Feed | Change |' }
        @{ Kinds = @('Template'); Title = 'ModuleForge''s workflows and scripts'; Note = 'Expected when `Update-MFProjectTemplate` updated them. Otherwise read each one, as they run the checks and the release.'; Header = '| Where | File | Change |' }
    )
    foreach($table in $tables)
    {
        $rows = @($exceptions.Where({ $_.Kind -in $table.Kinds }))
        if(!$rows){ continue }
        $report.Add('')
        $report.Add("#### $($table.Title)")
        $report.Add('')
        if($table.Note){ $report.Add($table.Note); $report.Add('') }
        $report.Add($table.Header)
        $report.Add('|-|-|-|')
        $rows | Select-Object -First $Top | ForEach-Object { $report.Add("| $(& $where $_) | $(& $escape $_.Name) | $(& $escape $_.Detail) |") }
        if($rows.Count -gt $Top){ $report.Add(''); $report.Add("_And $($rows.Count - $Top) more._") }
    }
}
$report.Add('')
$report.Add('_Advisory only. A suppression or skip with a reason is a decision, and this list makes it easy to review._')
$reportText = ($report -join "`n") + "`n"

if($ReportPath)
{
    $reportText | Out-File -FilePath $ReportPath -Encoding utf8
}

[PSCustomObject][ordered]@{
    Base       = $mergeBase
    Exceptions = $exceptions.ToArray()
    Report     = $reportText
}
