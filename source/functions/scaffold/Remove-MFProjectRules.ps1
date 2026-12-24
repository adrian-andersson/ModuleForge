function Remove-MFProjectRules
{

    <#
        .SYNOPSIS
            Removes Project Rules sets from a ModuleForge project, the way back from Add-MFProjectRules.

        .DESCRIPTION
            Removes each named rule set from the project's PSScriptAnalyzer folder: its folder under rules or testRules,
            or its settings file, such as clm.psd1. Use -WhatIf to see what it would remove first.

            It only removes what ModuleForge put there, as it was put there. A set is left alone, with a warning saying
            why, when:
              - ModuleForge doesn't ship it, so it was written for this project
              - its files have been changed since ModuleForge added them, as the template history tells, or its folder
                holds files ModuleForge didn't put there, so the changes would be lost
              - projectRulesMustPass names it, as the Project Rules check would then fail with it not run
            -Force removes it anyway, and takes it out of projectRulesMustPass too.

            Each of ModuleForge's sets it removes is recorded in the project's settings, as removedProjectRules, so it
            stays out: Add-MFProjectRules with no -RuleSet leaves it out, with a warning naming it. One of ModuleForge's
            sets that isn't there is recorded too, so a set deleted by hand, or never added, stays out the same way.
            Add-MFProjectRules -RuleSet adds a set back by name, and takes it off the record. Get-MFProject shows the
            record, as RemovedProjectRules.

            Removing the last set leaves the Project Rules workflow in place, with nothing to run, and says so.
            CONVENTIONS.md lists the rule sets, so its block of facts is brought up to date. In a pull request, the
            exceptions report lists each set removed.

        .EXAMPLE
            Remove-MFProjectRules -RuleSet Modernize, DynamicCode

            #### DESCRIPTION
            Removes the Modernize and DynamicCode rule sets, if ModuleForge's copies are there unchanged.

            #### OUTPUT
            RuleSet     Removed Reason
            -------     ------- ------
            Modernize      True
            DynamicCode    True

        .EXAMPLE
            Remove-MFProjectRules -RuleSet CLM -WhatIf

            #### DESCRIPTION
            Shows what removing the CLM settings would remove, without removing anything.

        .EXAMPLE
            Remove-MFProjectRules -RuleSet SecretsScan -Force

            #### DESCRIPTION
            Removes SecretsScan even though projectRulesMustPass names it, and takes it out of that setting.

        .NOTES
            Author: Adrian Andersson

    #>

    [CmdletBinding(SupportsShouldProcess)]
    [Diagnostics.CodeAnalysis.SuppressMessage("PSUseSingularNouns", "", Justification = "Plural 'Rules' matches Add-MFProjectRules and the Project Rules feature.")]
    [OutputType([PSCustomObject])]
    PARAM(
        #Which rule sets to remove, by name, such as Modernize or CLM
        [Parameter(Mandatory)]
        [ArgumentCompleter({
            #The rule sets the project has, from its PSScriptAnalyzer folder. The word typed so far and the parameters bound
            #are the third and fifth arguments PowerShell passes, read from $args, as the others aren't needed
            $wordToComplete = $args[2]
            $fakeBoundParameters = $args[4]
            $root = if($fakeBoundParameters.ContainsKey('ModulePath')){ $fakeBoundParameters['ModulePath'] }else{ $(Get-Location).Path }
            $folder = Join-Path $root 'PSScriptAnalyzer'
            @(
                Get-ChildItem -LiteralPath $folder -File -Filter '*.psd1' -ErrorAction Ignore
                foreach($place in 'rules','testRules'){ Get-ChildItem -LiteralPath (Join-Path $folder $place) -ErrorAction Ignore | Where-Object { $_.PSIsContainer -or $_.Extension -in '.psm1','.psd1' } }
            ) | ForEach-Object { if($_.PSIsContainer){ $_.Name }else{ $_.BaseName } } | Sort-Object -Unique | Where-Object { $_ -like "$wordToComplete*" }
        })]
        [string[]]$RuleSet,
        #Root path of the module. Uses the current working directory by default
        [Parameter()]
        [alias('Path')]
        [string]$ModulePath = $(Get-Location).path,
        #Module Config reference
        [Parameter(DontShow)]
        [string]$ConfigFile = 'moduleForgeConfig.xml',
        #Remove a set ModuleForge doesn't ship, or whose files have changed, and take it out of projectRulesMustPass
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
            write-verbose 'Assuming PSScriptRoot from $mockPsScriptRoot. This should only be done for testing'
            $resourceFolder = Join-Path $mockPsScriptRoot 'resource'
        }else{
            $resourceFolder = Join-Path $PSScriptRoot 'resource'
        }

        if(!(Test-Path -LiteralPath (Join-Path $ModulePath $ConfigFile)))
        {
            throw 'Err: No Moduleforge Config File found. Please check your module path'
        }
        $root = (Resolve-Path -LiteralPath $ModulePath).ProviderPath
        $rulesFolder = Join-Path $root 'PSScriptAnalyzer'

        #ModuleForge's rule sets, by name, with the files each puts in the project
        $shipped = @{}
        foreach($template in @(Get-MFTemplateCatalog -ResourceFolder $resourceFolder).Where({ $_.Kind -eq 'ProjectRule' }))
        {
            if(!$shipped.ContainsKey($template.RuleSet)){ $shipped[$template.RuleSet] = [System.Collections.Generic.List[string]]::new() }
            $shipped[$template.RuleSet].Add($template.ProjectPath)
        }
        #Whether each of the project's copies is still as ModuleForge wrote it, of this or an earlier release
        $templateStatus = @{}
        foreach($template in @(Get-MFProjectTemplate -ModulePath $root -ConfigFile $ConfigFile -WarningAction SilentlyContinue).Where({ $_.Kind -eq 'ProjectRule' }))
        {
            $templateStatus[$template.Path] = $template.Status
        }
        $mustPass = @((Get-MFCheckSetting -ModulePath $root -ConfigFile $ConfigFile).ProjectRulesMustPass)
        $droppedFromMustPass = [System.Collections.Generic.List[string]]::new()
        $removedAny = $false
        #ModuleForge's sets to record as removed, by the name it ships them under, so Add-MFProjectRules leaves them out
        $toRecord = [System.Collections.Generic.List[string]]::new()
        $recordChanged = $false

        #A set is a settings file in PSScriptAnalyzer or testRules, or a folder or module in rules or testRules. Names are
        #matched without regard to case, as Linux file names aren't
        $findSet = {
            param([string]$Name)
            Get-ChildItem -LiteralPath $rulesFolder -File -ErrorAction Ignore | Where-Object { $_.Extension -eq '.psd1' -and $_.BaseName -ieq $Name }
            foreach($place in 'rules','testRules')
            {
                Get-ChildItem -LiteralPath $rulesFolder -Directory -ErrorAction Ignore | Where-Object { $_.Name -ieq $place } | ForEach-Object {
                    Get-ChildItem -LiteralPath $_.FullName -ErrorAction Ignore | Where-Object {
                        ($_.PSIsContainer -and $_.Name -ieq $Name) -or (!$_.PSIsContainer -and $_.Extension -in '.psm1','.psd1' -and $_.BaseName -ieq $Name)
                    }
                }
            }
        }
        $relativePath = { param([string]$Path) [IO.Path]::GetRelativePath($root, $Path).Replace('\','/') }
        $result = {
            param([string]$Name, [bool]$Removed, [string[]]$Paths, [string]$Reason)
            [PSCustomObject]@{
                PSTypeName = 'ModuleForge.ProjectRuleRemoval'
                RuleSet    = $Name
                Removed    = $Removed
                Paths      = $Paths
                Reason     = $Reason
            }
        }
    }

    process{
        foreach($name in @($RuleSet | Select-Object -Unique))
        {
            $items = @(& $findSet $name)
            $shippedName = @($shipped.Keys).Where({ $_ -ieq $name }) | Select-Object -First 1
            if(!$items)
            {
                $reason = "There's no rule set named $name in PSScriptAnalyzer, so there's nothing to remove"
                #One of ModuleForge's that was deleted by hand, or never added, is still one to keep out
                if($shippedName -and $PSCmdlet.ShouldProcess($ConfigFile, "Record the $shippedName rule set as removed"))
                {
                    $toRecord.Add($shippedName)
                    $reason = "$reason. It's recorded as removed, so Add-MFProjectRules leaves it out unless it's named"
                }
                write-warning $reason
                & $result $name $false @() $reason
                continue
            }
            $paths = @($items | ForEach-Object { & $relativePath $_.FullName })
            $leaveAlone = $null

            if(!$shippedName)
            {
                $leaveAlone = "$name isn't one of ModuleForge's rule sets, so it was written for this project. Left alone, as Remove-MFProjectRules only removes what ModuleForge put there; -Force removes it anyway"
            }else{
                #Each file in the set: ModuleForge's, as it wrote it, or changed, or added by the project
                $files = @(foreach($item in $items){ if($item.PSIsContainer){ Get-ChildItem -LiteralPath $item.FullName -File -Recurse }else{ $item } })
                $changed = @(foreach($file in $files)
                {
                    $path = & $relativePath $file.FullName
                    $known = $shipped[$shippedName].Where({ $_ -ieq $path }) | Select-Object -First 1
                    if(!$known){ "$path, which ModuleForge didn't put there" }
                    elseif($templateStatus[$known] -notin 'Current','Outdated'){ "$path, which has been changed" }
                })
                if($changed)
                {
                    $leaveAlone = "$name holds $($changed -join '; '). Left alone, so those changes aren't lost; -Force removes it anyway"
                }
            }
            if($leaveAlone -and !$Force)
            {
                write-warning $leaveAlone
                & $result $name $false $paths $leaveAlone
                continue
            }

            $mustPassName = $mustPass.Where({ $_ -ieq $name }) | Select-Object -First 1
            if($mustPassName -and !$Force)
            {
                $reason = "projectRulesMustPass names $name, so the Project Rules check would fail with it not run. Left alone. Take it out of the setting first with Update-MFProject -ProjectRulesMustPass, or -Force takes it out and removes the set"
                write-warning $reason
                & $result $name $false $paths $reason
                continue
            }

            if(!$PSCmdlet.ShouldProcess(($paths -join ', '), "Remove the $name rule set"))
            {
                continue
            }
            foreach($item in $items)
            {
                write-verbose "Removing $(& $relativePath $item.FullName)"
                Remove-Item -LiteralPath $item.FullName -Recurse:$item.PSIsContainer -Force
            }
            $removedAny = $true
            #Only ModuleForge's, as Add-MFProjectRules can't add back a set written for this project
            if($shippedName){ $toRecord.Add($shippedName) }
            if($mustPassName){ $droppedFromMustPass.Add($mustPassName) }
            & $result $name $true $paths $(if($mustPassName){ 'Also taken out of projectRulesMustPass' })
        }
    }

    end{
        if($droppedFromMustPass.Count)
        {
            [string[]]$remaining = @($mustPass.Where({ $_ -notin $droppedFromMustPass }))
            write-verbose "Taking $($droppedFromMustPass -join ', ') out of projectRulesMustPass"
            $null = Update-MFProject -ModulePath $root -ConfigFile $ConfigFile -ProjectRulesMustPass $remaining -Confirm:$false
        }
        #After projectRulesMustPass, which writes the settings too, so this reads what it wrote
        if($toRecord.Count)
        {
            $configPath = Join-Path $root $ConfigFile
            $config = Read-MFProjectConfig -Path $configPath
            $already = @($config.removedProjectRules | Where-Object { $_ } | ForEach-Object { "$_" })
            $new = @($toRecord | Select-Object -Unique).Where({ $_ -notin $already })
            if($new)
            {
                write-verbose "Recording $($new -join ', ') as removed"
                [string[]]$record = @($already + $new | Sort-Object)
                $config | Add-Member -NotePropertyName 'removedProjectRules' -NotePropertyValue $record -Force
                Save-MFProjectConfig -Path $configPath -Config $config
                $recordChanged = $true
            }
        }
        if(!$removedAny -and !$recordChanged){ return }

        $left = @(
            Get-ChildItem -LiteralPath $rulesFolder -File -ErrorAction Ignore | Where-Object { $_.Extension -eq '.psd1' }
            foreach($place in 'rules','testRules')
            {
                Get-ChildItem -LiteralPath $rulesFolder -Directory -ErrorAction Ignore | Where-Object { $_.Name -ieq $place } | ForEach-Object {
                    Get-ChildItem -LiteralPath $_.FullName -ErrorAction Ignore | Where-Object { $_.PSIsContainer -or $_.Extension -in '.psm1','.psd1' }
                }
            }
        )
        if($removedAny -and !$left)
        {
            write-warning 'No rule sets are left in PSScriptAnalyzer, so the Project Rules workflow has nothing to run. It''s left in place: Add-MFProjectRules adds a set back'
        }
        #CONVENTIONS.md lists the rule sets, and the ones removed, so bring it up to date
        $null = Update-MFConventionsBlock -ModulePath $root -ConfigFile $ConfigFile -Confirm:$false
    }

}
