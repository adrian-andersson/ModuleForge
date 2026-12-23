function ConvertTo-MFConventionsBlock
{
    <#
        .SYNOPSIS
            Writes the part of CONVENTIONS.md ModuleForge keeps up to date: the project's facts and commands

        .DESCRIPTION
            Gives the block between <!-- moduleforge:start --> and <!-- moduleforge:end --> in CONVENTIONS.md, markers
            included, from Get-MFProjectFacts: where functions and tests go, the CI and Project Rules in use, the commit
            prefixes and what the release notes do with them, the ModuleForge version CI builds with, and the commands for
            each step.

            Only facts that change with the project's settings or files are in it, not versions, so it only goes out of
            date when they change. Get-MFProjectTemplate reports it as Outdated then, and Update-MFProjectTemplate writes
            it again, leaving the rest of CONVENTIONS.md alone. Lines are separated by LF.

        .EXAMPLE
            ConvertTo-MFConventionsBlock -Facts (Get-MFProjectFacts -ModulePath . -Catalog $catalog)

            #### DESCRIPTION
            The block for the project in the current folder.

            #### OUTPUT
            <!-- moduleforge:start ...
            ## Project facts
            ...
            <!-- moduleforge:end -->

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The project's facts, from Get-MFProjectFacts
        [Parameter(Mandatory)]
        [PSCustomObject]$Facts
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        $code = { param([string[]]$Items) ($Items | ForEach-Object { "``$_``" }) -join ', ' }
        $preferred = if($Facts.PreferredPublicFolder -eq 'Public'){ 'public' }else{ 'functions' }
        $exported = if($Facts.ExportFolders.Count -gt 1)
        {
            "$(& $code ($Facts.ExportFolders | ForEach-Object { "source/$_" })), both built and exported. New ones go in ``source/$preferred``"
        }else{
            "``source/$preferred``"
        }
        $tests = if($Facts.PreferredTestFileLocation -eq 'TestsFolder'){ 'In `tests/`, as `Verb-Noun.Tests.ps1`' }else{ 'Beside each function, as `Verb-Noun.Tests.ps1`' }
        $platformNames = @{ GitHub = 'GitHub Actions'; AzureDevOps = 'Azure DevOps' }
        $ci = if($Facts.Platforms){ ($Facts.Platforms | ForEach-Object { $platformNames[$_] }) -join ' and ' }else{ 'None yet. `Add-MFGithubScaffold` or `Add-MFAzureDevOpsScaffold` adds it' }
        $workflows = if($Facts.OptionalWorkflows){ "Pester, lint and Build and Release, with $(& $code $Facts.OptionalWorkflows)" }else{ 'Pester, lint and Build and Release' }
        $rules = if($Facts.RuleSets){ & $code $Facts.RuleSets }else{ 'None. `Add-MFProjectRules` adds them' }
        #Only when there are some, so a project that has removed none keeps the block it has
        $removedRules = @($Facts.RemovedProjectRules).Where({ $_ })
        if($removedRules){ $rules = "$rules. Taken out with ``Remove-MFProjectRules``, and left out unless asked for by name: $(& $code $removedRules)" }
        $pin = if($Facts.ModuleForgePin){ "ModuleForge ``$($Facts.ModuleForgePin)``$(if($Facts.ModuleForgePinPrerelease){ ', prereleases included' }), from ``BuildDependencies.psd1``" }else{ 'The latest ModuleForge, as `BuildDependencies.psd1` doesn''t pin it' }

        $lines = [Collections.Generic.List[string]]::new()
        $lines.Add('<!-- moduleforge:start - written by ModuleForge from this project''s settings. Update-MFProjectTemplate keeps it up to date, so change the settings, not this block -->')
        $lines.Add('## Project facts')
        $lines.Add('')
        $lines.Add('| | |')
        $lines.Add('| --- | --- |')
        #One line, and | escaped, so the description can't break the table
        $description = ($Facts.Description -replace '\s*\r?\n\s*', ' ').Trim() -replace '\|', '\|'
        $lines.Add("| Module | ``$($Facts.ModuleName)``$(if($description){ ": $description" }) |")
        if($Facts.MinimumPsVersion){ $lines.Add("| Runs on | PowerShell $($Facts.MinimumPsVersion) or newer, the manifest's ``PowerShellVersion``. Building and working on it needs PowerShell 7.6 or newer |") }
        $lines.Add("| Exported functions | $exported |")
        $lines.Add('| Private functions | `source/private` |')
        #Only when set, so a project that hasn't set it keeps the block it has
        if($Facts.FunctionPrefix){ $lines.Add("| Function names | Start with ``$($Facts.FunctionPrefix)`` after the hyphen, as in ``Get-$($Facts.FunctionPrefix)Thing``. ``New-MFFunction`` writes it in |") }
        $lines.Add("| Tests | $tests |")
        $lines.Add("| CI | $ci |")
        #Only when set, so a project that hasn't set it keeps the block it has
        $releaseBranches = @($Facts.LimitReleasesToBranches).Where({ $_ })
        #Only when on, so a project that hasn't set it keeps the block it has
        if($Facts.PublishStableToPSGallery){ $lines.Add("| PSGallery | Promote to Stable publishes the stable release to PSGallery$(if(!$Facts.AllowPSGalleryPublishForPrivateRepo){ ', when the repository is public' }) |") }
        #Only when on, so a project that hasn't set it keeps the block it has
        if($Facts.AllowAZDTagRelease){ $lines.Add('| Release Handover | On Azure DevOps, the `release` tag releases a pull request when it merges, put down to whoever completed it, as well as a ' + [char]::ConvertFromUtf32(0x1F680) + ' reply |') }
        #Only with the workflow, so a project that doesn't sign keeps the block it has
        if('SignRelease' -in $Facts.OptionalWorkflows)
        {
            $when = switch($Facts.AutoSignReleases){ 'All' { 'each release, prereleases too, once it''s out' } 'None' { 'a release when someone runs it' } default { 'each stable release once it''s out' } }
            $lines.Add("| Signing | Sign Release signs $when, as a copy with the next version, tagged ``+signed``. Only the newest release can be signed |")
        }
        if($releaseBranches){ $lines.Add("| Releases | Build and Release releases only from $(& $code $releaseBranches), and stops on any other branch. A dry run works from any branch |") }
        if($Facts.Platforms){ $lines.Add("| Workflows | $workflows |") }
        #Only when set, so a project that hasn't set them keeps the block it has
        if($Facts.CheckSettingsSet)
        {
            $outcome = { param($MustPass) if($MustPass){ 'fails the check' }else{ 'is a warning' } }
            $coverageRun = if($Facts.PesterCoverageRunner -eq 'None'){ 'No runner measures coverage' }else{ "$($Facts.PesterCoverageRunner), with coverage, where a failing test $(& $outcome $Facts.PesterCoverageTestsMustPass)" }
            $others = @($Facts.PesterAdditionalRunners)
            $alsoRun = if($others){ ". Also $($others -join ' and '), where a failing test $(& $outcome $Facts.PesterAdditionalMustPass)" }
            $lines.Add("| Pester runs on | $coverageRun$alsoRun |")
            if($Facts.PesterCoverageRunner -ne 'None')
            {
                $zero = if($Facts.NoFilesWithZeroCoverage){ '. A file no test reaches fails the check' }
                $lines.Add("| Coverage | At least $($Facts.CoverageTarget)% in total, which $(& $outcome $Facts.CoverageMustPass) when missed, and $($Facts.FileCoverageTarget)% in each file, which $(& $outcome $Facts.FileCoverageMustPass)$zero |")
            }
            $blocking = @($Facts.ProjectRulesMustPass).Where({ $_ })
            $ruleFindings = if($blocking){ "Project Rules findings in $(& $code $blocking) fail the check, and the other sets' are advisory" }else{ 'Project Rules findings are advisory' }
            $lines.Add("| Findings | Lint findings $(if($Facts.LintMustPass){ 'fail the check' }else{ 'are advisory' }). $ruleFindings |")
        }
        $lines.Add("| Project Rules | $rules |")
        $lines.Add("| Built by CI with | $pin |")
        $lines.Add('')
        $lines.Add('### Commit prefixes')
        $lines.Add('')
        $lines.Add('Each commit''s subject is a line in the release notes, under its prefix''s heading:')
        $lines.Add('')
        $lines.Add('| Prefix | Release notes section |')
        $lines.Add('| --- | --- |')
        foreach($prefix in $Facts.ChangeLogPrefixes.Where({ $_.Included })){ $lines.Add("| ``$($prefix.Prefix):`` | $($prefix.Heading) |") }
        $excluded = @($Facts.ChangeLogPrefixes.Where({ !$_.Included }).Prefix)
        $lines.Add('')
        if($excluded){ $lines.Add("$(& $code ($excluded | ForEach-Object { "$($_):" })) are left out of the release notes. Any other prefix is left out too, without a warning."); $lines.Add('') }
        $lines.Add('A scope, such as `feat(Get-Thing):`, groups entries under it. `!`, or a `BREAKING CHANGE:` line in the body, lists it first, under Breaking Changes. `skip-changelog: true` in the body leaves it out.')
        $lines.Add('')
        if($Facts.ChangelogAttribution){ $lines.Add('Each entry names who wrote it, and links its pull request or commit.'); $lines.Add('') }
        $lines.Add('### Commands')
        $lines.Add('')
        $lines.Add('| To | Run |')
        $lines.Add('| --- | --- |')
        $lines.Add('| See where the project stands, and the next release | `Get-MFProject` |')
        $lines.Add('| Add a function and its test | `New-MFFunction -Name Verb-Noun`, with `-Type Private`, `Classes`, `Enums` or `ValidationClasses` for other kinds |')
        $lines.Add('| Build it and try it | `Invoke-MFBuildPreRelease -Import` |')
        $lines.Add('| Run the tests | `./scripts/Invoke-MFPester.ps1` |')
        $lines.Add('| Check what you''ve changed, quickly, while you work | `Invoke-MFPreFlight -TestScope Affected -Skip Build,BuildTest` |')
        $lines.Add('| Check everything before a pull request | `Invoke-MFPreFlight` |')
        $lines.Add('| Look up commit prefixes | `Get-MFGitPrefixHelp` |')
        $lines.Add('| Check a commit message before committing | `Test-MFCommitMessage ''feat(Get-Thing): adds -Force''` |')
        $lines.Add('| Change a setting, never by editing `moduleForgeConfig.xml` | `Update-MFProject`, such as `Update-MFProject -ModuleTags reports` |')
        $lines.Add('| Update the workflows, scripts and this block | `Update-MFProjectTemplate` |')
        $lines.Add('| Read how ModuleForge works | `Get-Help about_ModuleForge` |')
        $lines.Add('<!-- moduleforge:end -->')
        $lines -join "`n"
    }
}
