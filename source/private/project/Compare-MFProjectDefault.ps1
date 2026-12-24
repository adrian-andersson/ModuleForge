function Compare-MFProjectDefault
{
    <#
        .SYNOPSIS
            Lists the settings a project has that check less than a new project's defaults do.

        .DESCRIPTION
            New-MFProject turns more checks on than it used to, such as coverage that must pass, and an upgrade never changes a
            project's settings. So an older project can miss a check without anyone having decided that. Each setting that
            checks less than a new project's is listed with both values and the command that changes it. One that checks more,
            or only differs, isn't.

            The defaults are read from New-MFProject's own parameters, so there's one list of them. Two depend on the project:
            LimitReleasesToBranches is its default branch, and ProjectRulesMustPass has SecretsScan where the project has it.

            Chosen says whether the project has saved the setting. When it hasn't, nobody has chosen it: it's what the setting
            meant before it existed. When it has, it may well be a choice.

        .EXAMPLE
            Compare-MFProjectDefault -Facts $facts -ConfigPath ./moduleForgeConfig.xml -DefaultBranch main

            #### DESCRIPTION
            What a project from before 1.6 has off that a new one has on.

            #### OUTPUT
            Setting                 Value NewProjectDefault Chosen Change
            -------                 ----- ----------------- ------ ------
            CoverageMustPass        False True              False  Update-MFProject -CoverageMustPass $true
            FileCoverageMustPass    False True              False  Update-MFProject -FileCoverageMustPass $true
            LimitReleasesToBranches {}    main              False  Update-MFProject -LimitReleasesToBranches main

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's facts, from Get-MFProjectFacts
        [Parameter(Mandatory)]
        [PSCustomObject]$Facts,
        #The project's config file, to say which settings it has saved
        [Parameter(Mandatory)]
        [string]$ConfigPath,
        #The repository's default branch. main when it isn't known, as New-MFProject does
        [Parameter()]
        [string]$DefaultBranch
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        #Read from New-MFProject itself, so a default changed there is changed here
        $defaults = @{}
        foreach($parameter in (Get-Command -Name New-MFProject -CommandType Function -ErrorAction Stop).ScriptBlock.Ast.Body.ParamBlock.Parameters)
        {
            if($parameter.DefaultValue){ $defaults[$parameter.Name.VariablePath.UserPath] = $parameter.DefaultValue }
        }
    }
    process{
        $config = Read-MFProjectConfig -Path $ConfigPath -ErrorAction Stop
        #A config saved from a hashtable reads back as one, whose names are its keys
        $names = if($config -is [Collections.IDictionary]){ @($config.Keys) }else{ @($config.PSObject.Properties.Name) }
        $newDifference = {
            param([string]$Setting, $Value, $Default, [string]$Argument)
            [PSCustomObject][ordered]@{
                Setting           = $Setting
                Value             = $Value
                NewProjectDefault = $Default
                Chosen            = $names -contains $Setting -and $null -ne $config.$Setting
                Change            = "Update-MFProject -$Setting $Argument"
            }
        }

        #A check that's off, a target that's lower, or coverage that's not measured at all
        foreach($setting in 'PesterCoverageRunner','PesterCoverageTestsMustPass','PesterAdditionalMustPass','CoverageTarget','CoverageMustPass','FileCoverageTarget','FileCoverageMustPass','NoFilesWithZeroCoverage','LintMustPass')
        {
            $value = $Facts.$setting
            $default = $defaults[$setting].SafeGetValue()
            Write-Verbose "$setting is $value, and $default in a new project"
            $less = if($default -is [bool]){ $default -and !$value }elseif($default -is [int]){ $value -lt $default }else{ $value -eq 'None' -and $default -ne 'None' }
            if($less){ & $newDifference $setting $value $default $(if($default -is [bool]){ "`$$default".ToLower() }else{ "$default" }) }
        }

        if($Facts.RuleSets -contains 'SecretsScan' -and $Facts.ProjectRulesMustPass -notcontains 'SecretsScan')
        {
            #The sets it already has stay, as the setting is the whole list
            & $newDifference 'ProjectRulesMustPass' @($Facts.ProjectRulesMustPass) @('SecretsScan') ((@($Facts.ProjectRulesMustPass) + 'SecretsScan') -join ',')
        }
        if(!@($Facts.LimitReleasesToBranches).Count)
        {
            $branch = if($DefaultBranch){ $DefaultBranch }else{ 'main' }
            & $newDifference 'LimitReleasesToBranches' @() @($branch) $branch
        }
    }
}
