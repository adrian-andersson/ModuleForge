function Get-MFChangeLogPrefix
{
    <#
        .SYNOPSIS
            Gets the commit prefixes the changelog knows, with their headings and whether they're listed

        .DESCRIPTION
            The one place ModuleForge's default commit prefixes are kept, for Get-MFGitChangeLog and Get-MFGitPrefixHelp.
            feat, fix, perf, refactor and docs are listed in the changelog. chore, ci and test are known, but left out.

            -Change applies a project's changes to the defaults, as changeLogTypes in moduleForgeConfig.xml holds them,
            which Update-MFProject -ChangeLogTypes sets. Only the differences are kept, so later defaults still reach a project:
              $true     lists a known prefix under its usual heading, such as ci = $true
              $false    leaves a prefix out, such as docs = $false
              'Heading' lists a prefix under that heading, adding a prefix that isn't known, such as security = 'Security Fixes'
            A change that can't be applied, such as $true for a prefix that isn't known, gives a warning and is skipped,
            so a mistake in the config can't stop a release.

            Rows come in the order changelog sections do: the defaults, then added prefixes by name.

        .EXAMPLE
            Get-MFChangeLogPrefix -Change @{ ci = $true; docs = $false; security = 'Security Fixes' } | Where-Object Included

            #### DESCRIPTION
            The prefixes a project with those changes lists in its changelog.

            #### OUTPUT
            Prefix   Heading                  Included Type
            ------   -------                  -------- ----
            feat     New Features                 True Feature
            fix      Bug Fixes                    True Fix
            perf     Performance Improvements     True Fix
            refactor Code Rewrite/Refactor        True Fix
            ci       CI and Pipeline Changes      True Non-module
            security Security Fixes               True Custom

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #A project's changes to the defaults: prefix = $true, $false or a heading
        [Parameter()]
        [hashtable]$Change
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        #Type is the pull request template's type of change. Example is for Get-MFGitPrefixHelp
        $defaults = @(
            @{ Prefix = 'feat'; Heading = 'New Features'; Included = $true; Type = 'Feature'; Example = 'Write-MFModuleDocs -IncludeChangeLog adds a changelog page' }
            @{ Prefix = 'fix'; Heading = 'Bug Fixes'; Included = $true; Type = 'Fix'; Example = 'Get-MFGitChangeLog returns an empty changelog for a new repository' }
            @{ Prefix = 'perf'; Heading = 'Performance Improvements'; Included = $true; Type = 'Fix'; Example = 'Get-MFGitLatestVersion calls git once, not once per tag' }
            @{ Prefix = 'refactor'; Heading = 'Code Rewrite/Refactor'; Included = $true; Type = 'Fix'; Example = 'dependency resolution is simpler, with the same results' }
            @{ Prefix = 'docs'; Heading = 'Documentation Changes'; Included = $true; Type = 'Non-module'; Example = 'the tutorials install with PSResourceGet' }
            @{ Prefix = 'chore'; Heading = 'Chores'; Included = $false; Type = 'Non-module'; Example = 'tidy the .gitignore' }
            @{ Prefix = 'ci'; Heading = 'CI and Pipeline Changes'; Included = $false; Type = 'Non-module'; Example = 'the workflows run on ubuntu-24.04' }
            @{ Prefix = 'test'; Heading = 'Testing'; Included = $false; Type = 'Non-module'; Example = 'New-MFProject''s tests cover an empty parameter set' }
        )
    }
    process{
        $rows = [Collections.Generic.List[PSCustomObject]]::new()
        $defaults.ForEach{ $rows.Add([PSCustomObject]$_) }
        $added = [Collections.Generic.List[PSCustomObject]]::new()

        foreach($key in @($Change.Keys | Sort-Object))
        {
            $prefix = "$key"
            $value = $Change[$key]
            #Prefixes are read from commit subjects as a lower case word, such as feat or ci
            if($prefix -cnotmatch '^[a-z][a-z0-9-]*$')
            {
                Write-Warning "changeLogTypes has '$prefix', which isn't a prefix commits can use. Use lower case letters, numbers and -, such as security"
                continue
            }
            $row = $rows.Where({ $_.Prefix -eq $prefix }, 'First')[0]
            if(!$row){ $row = $added.Where({ $_.Prefix -eq $prefix }, 'First')[0] }

            if($value -is [bool])
            {
                if($row){ $row.Included = $value }
                elseif($value){ Write-Warning "changeLogTypes turns on '$prefix', which isn't a known prefix, so it has no heading. Give one instead, such as $prefix = 'Heading'" }
                continue
            }
            if($value -is [string] -and $value.Trim())
            {
                if($row)
                {
                    $row.Heading = $value.Trim()
                    $row.Included = $true
                }else{
                    $added.Add([PSCustomObject]@{ Prefix = $prefix; Heading = $value.Trim(); Included = $true; Type = 'Custom'; Example = $null })
                }
                continue
            }
            Write-Warning "changeLogTypes has '$prefix' set to '$value'. Use `$true to list it, `$false to leave it out, or a heading, so it's left as it is"
        }

        #Each row on its own, rather than the lists. Not .ForEach, which on a List is List's own method, and returns nothing
        foreach($row in $rows){ $row }
        foreach($row in $added){ $row }
    }
}
