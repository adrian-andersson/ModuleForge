function Get-MFCheckSetting
{
    <#
        .SYNOPSIS
            Gets which checks fail a pull request: the test runners, coverage targets, and lint and Project Rules findings, with what a missing setting means

        .DESCRIPTION
            The settings the Pester pipelines and Invoke-MFPreFlight read: the runner that measures coverage, the other
            runners, whether failing tests fail the check on each, the total and per-file coverage targets, whether
            missing them fails the check, whether a file at 0% does, and whether lint findings and each Project Rules set's findings fail the check.

            A setting the config hasn't got means what the Pester pipelines did before it existed, so a project that
            hasn't set them gets the same checks. GitHub's ran Windows and macOS as well, and Azure DevOps's only Ubuntu, so a
            project with only the Azure DevOps pipeline gets that. Both showed coverage below 75% on its own check, without
            failing the run, so coverage stays advisory. A file below the per-file target was never checked, so it's a warning. Lint and Project Rules findings were
            advisory, so they still are.

        .EXAMPLE
            Get-MFCheckSetting -ModulePath C:\Projects\MyModule

            #### DESCRIPTION
            The check settings of the project in C:\Projects\MyModule, which hasn't set any.

            #### OUTPUT
            PesterCoverageRunner        : Linux
            PesterAdditionalRunners     : {Windows, macOS}
            PesterCoverageTestsMustPass : True
            PesterAdditionalMustPass    : True
            CoverageTarget              : 75
            CoverageMustPass            : False
            FileCoverageTarget          : 75
            FileCoverageMustPass        : False
            NoFilesWithZeroCoverage     : False
            LintMustPass                : False
            ProjectRulesMustPass        : {}
            Set                         : False

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project root
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #Module Config reference
        [Parameter()]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        $config = Import-Clixml -LiteralPath (Join-Path -Path $ModulePath -ChildPath $ConfigFile) -ErrorAction Stop
        #A config saved from a hashtable reads back as one, whose names are its keys
        $names = if($config -is [Collections.IDictionary]){ @($config.Keys) }else{ @($config.PSObject.Properties.Name) }
        $setting = { param($Name, $Default) if($names -contains $Name -and $null -ne $config.$Name){ $config.$Name }else{ $Default } }
        #Whether only the Azure DevOps Pester pipeline is there, for what a missing setting means
        $azureOnly = (Test-Path -LiteralPath (Join-Path -Path $ModulePath -ChildPath '.azuredevops/pipelines/pesterTest.yml') -PathType Leaf) -and
            !(Test-Path -LiteralPath (Join-Path -Path $ModulePath -ChildPath '.github/workflows/pesterTest.yml') -PathType Leaf)
        $settings = 'pesterCoverageRunner','pesterAdditionalRunners','pesterCoverageTestsMustPass','pesterAdditionalMustPass','coverageTarget','coverageMustPass','fileCoverageTarget','fileCoverageMustPass','noFilesWithZeroCoverage','lintMustPass','projectRulesMustPass'

        [PSCustomObject][ordered]@{
            #The runner that measures coverage and posts the Pester comment: Linux, Windows or None
            PesterCoverageRunner        = "$(& $setting 'pesterCoverageRunner' 'Linux')"
            #The other runners the tests run on, without coverage
            PesterAdditionalRunners     = @(& $setting 'pesterAdditionalRunners' $(if(!$azureOnly){ @('Windows','macOS') }) | Where-Object { $_ } | ForEach-Object { "$_" })
            PesterCoverageTestsMustPass = [bool](& $setting 'pesterCoverageTestsMustPass' $true)
            PesterAdditionalMustPass    = [bool](& $setting 'pesterAdditionalMustPass' $true)
            CoverageTarget              = [int](& $setting 'coverageTarget' 75)
            CoverageMustPass            = [bool](& $setting 'coverageMustPass' $false)
            FileCoverageTarget          = [int](& $setting 'fileCoverageTarget' 75)
            FileCoverageMustPass        = [bool](& $setting 'fileCoverageMustPass' $false)
            NoFilesWithZeroCoverage     = [bool](& $setting 'noFilesWithZeroCoverage' $false)
            #Whether lint findings fail the lint check
            LintMustPass                = [bool](& $setting 'lintMustPass' $false)
            #The Project Rules sets whose findings fail the Project Rules check. The rest are advisory
            ProjectRulesMustPass        = @(& $setting 'projectRulesMustPass' $null | Where-Object { $_ } | ForEach-Object { "$_" })
            #Whether any of them is set, rather than all missing
            Set                         = [bool]@($settings.Where({ $names -contains $_ })).Count
        }
    }
}
