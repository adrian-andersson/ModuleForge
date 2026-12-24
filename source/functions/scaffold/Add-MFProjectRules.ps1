function Add-MFProjectRules
{

    <#
        .SYNOPSIS
            Adds example Project Rules to a ModuleForge project, and enables the Project Rules workflow or pipeline.

        .DESCRIPTION
            Project Rules run a project's own PSScriptAnalyzer rules, from a PSScriptAnalyzer folder in the project root,
            as a pass with its own pull request comment. Findings are advisory, but in the sets Update-MFProject
            -ProjectRulesMustPass names, such as SecretsScan, which fail the check. This copies ready-made rule sets
            into that folder:

              - CLM             PSScriptAnalyzer settings that check for Constrained Language Mode compatibility,
                                with the PSUseConstrainedLanguageMode rule. Needs PSScriptAnalyzer 1.25.0 or newer.
                                Only added when -RuleSet names it, as it's for a module that has to run in
                                Constrained Language Mode
              - HelpExamples    Custom rules that warn when a public function has no .EXAMPLE in its help, as the
                                docs are generated from it, when an example uses a parameter its function
                                doesn't have, when a .PARAMETER entry names a parameter the function doesn't have,
                                and when a public function's parameter has no help
              - ArrayAddition   A custom rule that flags += on an array, which copies the whole array each time,
                                and recommends a generic list instead. A Warning in a loop, Information elsewhere
              - NestedFunctions A custom rule that warns when a function is defined inside another function,
                                as it can't be tested or reused. Functions in a script block, such as for a job,
                                are left alone
              - CrossPlatform   Custom rules that flag code that only works on some platforms: \ path separators,
                                Windows-only environment variables, commands, modules, registry paths and names ending
                                in .exe, Linux and macOS folders, environment variables and tools, and paths whose case
                                doesn't match the project's files. One rule per check, so each can be suppressed.
                                Information where a check such as $IsWindows might guard it, a Warning otherwise
              - SecretsScan     Custom rules that flag secrets in the code: tokens and API keys, such as GitHub, AWS,
                                Azure, NuGet and PowerShell Gallery keys, private keys, and secrets in connection
                                strings, as Errors, and literal values given to something named like a password,
                                secret or token, or a password in a web address, as Warnings. Findings describe a
                                secret without showing any of it. In a new project they fail the check. It
                                reads only the module's PowerShell code, so use a second secret scanner for the
                                whole repository
              - Suppressions    A custom rule that warns when a suppressed rule doesn't say why: a SuppressMessage
                                attribute with no Justification, an empty one, or one such as 'TODO' or 'n/a'
              - Placeholders    Custom rules that flag unfinished work: a throw saying it isn't implemented, a
                                function that does nothing yet, help still holding New-MFFunction's template text,
                                as Warnings, and TODO, FIXME and HACK comments, as Information
              - Pitfalls        Custom rules that flag code that runs but does the wrong thing: a collection
                                method's return value leaking into output, such as ArrayList.Add, break or
                                continue in a ForEach-Object script block, brackets in a -like or -match pattern
                                that look meant as text, and .Count on command output not wrapped in @(), as
                                Warnings, and return with a value in a ForEach-Object script block, as Information
              - ErrorHygiene    Custom rules that flag errors that go unseen: a catch that drops the error, and a
                                try whose commands have no -ErrorAction Stop, so their errors never reach the
                                catch, as Warnings, and -ErrorAction SilentlyContinue or Ignore on a command that
                                changes something, with no comment saying why, as Information
              - Contract        Custom rules that flag functions that don't behave as a caller expects: no
                                [CmdletBinding()], and a parameter taking pipeline input with no process block, so
                                only the last item piped is handled
              - Compatibility   PSScriptAnalyzer settings that flag syntax, commands and types the project's
                                MinimumPsVersion doesn't have, such as the ternary operator in a module that
                                targets 5.1. PSScriptAnalyzer knows of no changes after PowerShell 7.0, so from
                                7.0 there's little to find, and the report says when there's nothing to check
              - Modernize       Custom rules that flag code written for an older version than the project's
                                MinimumPsVersion, where it has a better way: a version check that can't be true,
                                as a Warning, and New-Object PSObject, ArrayList, New-Object for a .NET type,
                                Join-Path inside Join-Path, Invoke-WebRequest -UseBasicParsing and
                                [Environment]::OSVersion.Platform, as Information. With the CLM rule set, it leaves
                                out what Constrained Language Mode forbids, such as [PSCustomObject]@{} and ::new()
              - DynamicCode     Custom rules that warn about code that runs, compiles or rebuilds what it reads at
                                runtime: a script block made from text, & or . on a path built at runtime, Add-Type
                                compiling code that isn't written in the file, Import-Clixml and
                                PSSerializer::Deserialize, and BinaryFormatter. Often deliberate, so suppress each
                                with a Justification saying where the input comes from
              - Complexity      Custom rules that note a function or class method with more than 150 lines of
                                logic, not counting help, comments, the param block or lines holding only braces,
                                and ifs, loops, switches and trys nested more than 4 deep, as Information. A prompt
                                to check whether a function does more than one job, from measuring real projects,
                                not a limit
              - Verbosity       Custom rules that note code that runs without saying what it's doing, so -Verbose
                                shows nothing, as Information: a function or class method over 10 statements that
                                writes no message, and a loop over 15 statements that writes none, in a function
                                that writes them elsewhere. Write-Verbose, Write-Information, Write-Warning,
                                Write-Error and Write-Progress count; Write-Debug and Write-Host don't
              - PesterIntegrity Custom rules for the project's Pester tests, from PSScriptAnalyzer/testRules, which
                                check *.Tests.ps1 files rather than source. Tests that pass without checking
                                anything, as Warnings: no assertion, an empty test, a Should on a constant,
                                Should -Throw with no expected error, and a Should on a mocked command's output.
                                Tests that check the wrong thing or cost time, as Information: a skip with no
                                reason, Should -Invoke with no count or on a command that only reads, such as
                                Get-Date, Start-Sleep, a test of parameter declarations
                                or that a command exists, Should -Not -Throw on its own, and duplicate tests

            It then turns on the Project Rules workflow for GitHub and the pipeline for Azure DevOps, whichever the
            project uses, with Add-MFProjectWorkflow -Name ProjectRules. A projectRules.yml.example from an earlier
            ModuleForge is renamed, keeping any changes made to it. Azure DevOps
            still needs a pipeline creating for the file. It also adds any missing project scripts, as the workflow
            calls scripts/Invoke-MFProjectRules.ps1, which you can also run locally.

            Existing files are skipped unless -Force is used. Remove-MFProjectRules takes a set out again, and records
            it in the project's settings. With no -RuleSet, a set on that record is left out, with a warning naming it.
            Naming it with -RuleSet adds it back, and takes it off the record. Get-MFProject shows the record, as
            RemovedProjectRules.

            A set deleted by hand is on no record, so with no -RuleSet it comes back: on a project that already has rule
            sets, it warns, naming each set it added.

        .EXAMPLE
            Add-MFProjectRules

            #### DESCRIPTION
            Adds every rule set but CLM to the PSScriptAnalyzer folder, and enables Project Rules in the CI folders
            that exist.

            #### OUTPUT
            PSScriptAnalyzer/rules/HelpExamples/HelpExamples.psm1,
            PSScriptAnalyzer/rules/ArrayAddition/ArrayAddition.psm1,
            PSScriptAnalyzer/rules/NestedFunctions/NestedFunctions.psm1,
            PSScriptAnalyzer/rules/CrossPlatform/CrossPlatform.psm1,
            PSScriptAnalyzer/rules/SecretsScan/SecretsScan.psm1,
            PSScriptAnalyzer/rules/Suppressions/Suppressions.psm1,
            PSScriptAnalyzer/rules/Placeholders/Placeholders.psm1,
            PSScriptAnalyzer/rules/Pitfalls/Pitfalls.psm1,
            PSScriptAnalyzer/rules/ErrorHygiene/ErrorHygiene.psm1,
            PSScriptAnalyzer/rules/Contract/Contract.psm1, PSScriptAnalyzer/compatibility.psd1,
            PSScriptAnalyzer/rules/Modernize/Modernize.psm1, PSScriptAnalyzer/rules/DynamicCode/DynamicCode.psm1,
            PSScriptAnalyzer/rules/Complexity/Complexity.psm1, PSScriptAnalyzer/rules/Verbosity/Verbosity.psm1,
            PSScriptAnalyzer/testRules/PesterIntegrity/PesterIntegrity.psm1, and an enabled projectRules.yml in
            .github/workflows or .azuredevops/pipelines.

        .EXAMPLE
            Add-MFProjectRules -RuleSet CLM

            #### DESCRIPTION
            Adds only the Constrained Language Mode check, which is left out unless it's named.

        .EXAMPLE
            .\scripts\Invoke-MFProjectRules.ps1 -InstallPSScriptAnalyzer

            #### DESCRIPTION
            After adding rules, run them locally the same way the workflow does.

        .NOTES
            Author: Adrian Andersson

    #>

    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessage("PSUseSingularNouns", "", Justification = "Plural 'Rules' matches the Project Rules feature it sets up.")]
    PARAM(
        #Which rule sets to add. By default, every set but CLM, which is only added when it's named here, and any
        #Remove-MFProjectRules took out of the project, which naming it here adds back
        [Parameter()]
        [ValidateSet('CLM','HelpExamples','ArrayAddition','NestedFunctions','CrossPlatform','SecretsScan','Suppressions','Placeholders','Pitfalls','ErrorHygiene','Contract','Compatibility','Modernize','DynamicCode','Complexity','Verbosity','PesterIntegrity')]
        [string[]]$RuleSet = @('HelpExamples','ArrayAddition','NestedFunctions','CrossPlatform','SecretsScan','Suppressions','Placeholders','Pitfalls','ErrorHygiene','Contract','Compatibility','Modernize','DynamicCode','Complexity','Verbosity','PesterIntegrity'),
        #Root path of the module. Uses the current working directory by default
        [Parameter()]
        [alias('Path')]
        [string]$ModulePath = $(Get-Location).path,
        #Module Config reference
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml',
        #Overwrite rule files and enabled workflows that already exist
        [switch]$Force
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
        if($mockPsScriptRoot)
        {
            #Assume we are in pester test, and use the $mockPsScriptRoot param
            write-warning 'Assuming PSScriptRoot from $mockPsScriptRoot. This should only be done for testing'
            $resourceFolder = Join-Path $mockPsScriptRoot 'resource'
        }else{
            $resourceFolder = Join-Path $PSScriptRoot 'resource'
        }
        write-verbose "ResourceFolder: $resourceFolder"

        $resourceFolderRules = Join-Path $resourceFolder 'projectRules'
        if(!(Test-Path $resourceFolderRules))
        {
            throw 'Err: Unable to find the projectRules folder in the ModuleForge module resources'
        }

        if(!(Test-Path (Join-Path $ModulePath $ConfigFile)))
        {
            throw 'Err: No Moduleforge Config File found. Please check your module path'
        }

        #The files each rule set adds, relative to the PSScriptAnalyzer folder
        $ruleSetFiles = @{
            CLM = @('clm.psd1')
            HelpExamples = @('rules/HelpExamples/HelpExamples.psm1')
            ArrayAddition = @('rules/ArrayAddition/ArrayAddition.psm1')
            NestedFunctions = @('rules/NestedFunctions/NestedFunctions.psm1')
            CrossPlatform = @('rules/CrossPlatform/CrossPlatform.psm1')
            SecretsScan = @('rules/SecretsScan/SecretsScan.psm1')
            Suppressions = @('rules/Suppressions/Suppressions.psm1')
            Placeholders = @('rules/Placeholders/Placeholders.psm1')
            Pitfalls = @('rules/Pitfalls/Pitfalls.psm1')
            ErrorHygiene = @('rules/ErrorHygiene/ErrorHygiene.psm1')
            Contract = @('rules/Contract/Contract.psm1')
            Compatibility = @('compatibility.psd1')
            Modernize = @('rules/Modernize/Modernize.psm1')
            DynamicCode = @('rules/DynamicCode/DynamicCode.psm1')
            Complexity = @('rules/Complexity/Complexity.psm1')
            Verbosity = @('rules/Verbosity/Verbosity.psm1')
            #testRules check the project's Pester tests, not its source
            PesterIntegrity = @('testRules/PesterIntegrity/PesterIntegrity.psm1')
        }
    }

    process{
        $rulesFolder = Join-Path $ModulePath 'PSScriptAnalyzer'
        $hadRuleSets = [bool]@($ruleSetFiles.Values | ForEach-Object { $_ } | Where-Object { Test-Path -LiteralPath (Join-Path $rulesFolder $_) }).Count
        $added = [Collections.Generic.List[string]]::new()

        #The sets Remove-MFProjectRules took out of this project, which it records in the project's settings. A config
        #that can't be read records none, as this only needs the file to be there
        $configPath = Join-Path $ModulePath $ConfigFile
        $config = try{ Read-MFProjectConfig -Path $configPath -ErrorAction Stop }catch{ write-verbose "Unable to read $configPath, so no removed rule sets are known: $($_.Exception.Message)" }
        $removed = @($config.removedProjectRules | Where-Object { $_ } | ForEach-Object { "$_" })
        $named = $PSBoundParameters.ContainsKey('RuleSet')
        $sets = @($RuleSet | Select-Object -Unique)
        if(!$named)
        {
            #Left out for good, until one is asked for by name
            $leftOut = @($sets.Where({ $_ -in $removed }))
            $sets = @($sets.Where({ $_ -notin $removed }))
            if($leftOut)
            {
                write-warning "Left out $($leftOut -join ', '), as Remove-MFProjectRules took $(if($leftOut.Count -eq 1){ 'it' }else{ 'them' }) out of this project. Add-MFProjectRules -RuleSet $($leftOut[0]) adds $(if($leftOut.Count -eq 1){ 'it' }else{ 'one' }) back"
            }
        }

        foreach($set in $sets)
        {
            foreach($relativePath in $ruleSetFiles[$set])
            {
                $source = Join-Path $resourceFolderRules $relativePath
                $destination = Join-Path $rulesFolder $relativePath
                $existed = Test-Path $destination
                if($existed -and !$Force)
                {
                    write-warning "Skipping $destination as it exists"
                    continue
                }
                $destinationFolder = Split-Path $destination -Parent
                if(!(Test-Path $destinationFolder))
                {
                    $null = New-Item -ItemType Directory -Path $destinationFolder -Force
                }
                write-verbose "Adding the $set rule set: $destination"
                Copy-Item -Path $source -Destination $destination -Force
                if(!$existed -and $set -notin $added){ $added.Add($set) }
            }
        }
        #With no -RuleSet every set but CLM is added, so one deleted by hand, which nothing records, comes back. Name each
        #set added, so that's seen
        if(!$named -and $hadRuleSets -and $added.Count)
        {
            write-warning "Added the rule sets this project didn't have: $($added -join ', '). If it had removed one on purpose, Remove-MFProjectRules -RuleSet takes it out again, and keeps it out"
        }
        #A removed set that's asked for by name is wanted again, so it comes off the record
        $backAgain = @($removed.Where({ $named -and $_ -in $sets }))
        if($backAgain)
        {
            write-verbose "Taking $($backAgain -join ', ') off the record of removed rule sets"
            [string[]]$stillRemoved = @($removed.Where({ $_ -notin $sets }))
            $config | Add-Member -NotePropertyName 'removedProjectRules' -NotePropertyValue $stillRemoved -Force
            Save-MFProjectConfig -Path $configPath -Config $config
        }

        #In a new project nobody has chosen what must pass for, SecretsScan's findings fail the check, as a secret in the history
        #can't be taken back. New-MFProject leaves the setting there with no value. One made before that, or with a choice, even
        #of none, keeps what it has
        $unchosen = $config -and $config.PSObject.Properties['projectRulesMustPass'] -and $null -eq $config.projectRulesMustPass
        if($unchosen -and !$hadRuleSets -and 'SecretsScan' -in $added)
        {
            write-verbose 'SecretsScan findings fail the Project Rules check. Update-MFProject -ProjectRulesMustPass @() leaves them as advice'
            $config.projectRulesMustPass = [string[]]@('SecretsScan')
            Save-MFProjectConfig -Path $configPath -Config $config
        }

        #Turn on the Project Rules workflow for each platform the project uses, as Add-MFProjectWorkflow does
        $platforms = @(Get-MFProjectPlatform -ModulePath $ModulePath -Catalog (Get-MFTemplateCatalog -ResourceFolder $resourceFolder))
        if($platforms)
        {
            $null = Add-MFProjectWorkflow -Name ProjectRules -Platform $platforms -ModulePath $ModulePath -ConfigFile $ConfigFile -Force:$Force
            if('AzureDevOps' -in $platforms)
            {
                write-warning 'Add the Project Rules pipeline to build validation on your main branch, so it runs on pull requests'
            }
        }else{
            write-warning 'This project has none of ModuleForge''s GitHub or Azure DevOps workflows, so no workflow was turned on. Run the rules locally with .\scripts\Invoke-MFProjectRules.ps1, or add a CI scaffold and run this again'
        }

        #The workflows call scripts/Invoke-MFProjectRules.ps1, and older projects may not have it. Skips existing files
        Add-MFProjectScripts -ModulePath $ModulePath -WarningAction SilentlyContinue
        #A copy from before testRules runs only the rule sets for source, so a set for tests would never run
        $projectScript = Join-Path $ModulePath 'scripts/Invoke-MFProjectRules.ps1'
        if('PesterIntegrity' -in $sets -and(Test-Path -LiteralPath $projectScript) -and !(Select-String -LiteralPath $projectScript -Pattern 'testRules' -SimpleMatch -Quiet))
        {
            write-warning 'PesterIntegrity checks tests from PSScriptAnalyzer/testRules, which this project''s scripts/Invoke-MFProjectRules.ps1 is too old to run. Update-MFProjectTemplate brings it up to date'
        }
        #CONVENTIONS.md lists the rule sets, so bring it up to date
        $null = Update-MFConventionsBlock -ModulePath $ModulePath -ConfigFile $ConfigFile
    }

}
