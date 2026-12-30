<#
    .SYNOPSIS
        List the modules on this machine, and what has appeared since an earlier list.

    .DESCRIPTION
        Under the Strict policy in BuildRepositories.psd1, only the build tools come from PSGallery, and where every
        other module came from is checked before any of its code runs. Code can still install a module while it runs,
        with any installer. So the build test lists the modules on the runner before it starts and again when it ends,
        and fails when anything appeared. Invoke-MFBuildTest.ps1 and the Build Test workflow both do this.

        It lists every folder that holds a module, in the folders on PSModulePath and the ones installers use by
        default, whether or not they are on it. It reads folders and dates only: no module is imported.

        With -Since, these have appeared:
          - a module, or a version of one, that wasn't there before
          - one that was there, and whose files have been replaced
          - in a folder put on PSModulePath since, one made since

        It can't see a module that was removed again before the second list, one saved outside those folders and
        imported by its path, or code that was downloaded and run without being saved.

        Does not import or depend on ModuleForge. Safe to run in a clean CI environment.

    .EXAMPLE
        $before = ./scripts/Get-MFRunnerModule.ps1
        #run something
        (./scripts/Get-MFRunnerModule.ps1 -Since $before).Appeared

        What appeared on this machine while something ran.

    .OUTPUTS
        [PSCustomObject] - Taken, Folders and Modules, and with -Since, Appeared, each with its Name, Version and Path, and
        Problem, a sentence naming them, empty when there are none

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #What an earlier run of this script gave
    [Parameter()]
    [PSCustomObject]$Since
)

$taken = [datetime]::UtcNow
$comparer = if($IsLinux){ [System.StringComparer]::Ordinal }else{ [System.StringComparer]::OrdinalIgnoreCase }

$folders = [System.Collections.Generic.List[string]]::new()
$seen = [System.Collections.Generic.HashSet[string]]::new($comparer)
$candidates = @(
    $env:PSModulePath -split [IO.Path]::PathSeparator
    #Where the installers put a module by default. A job can take any of these off PSModulePath, and Windows PowerShell's own
    #are not all on PowerShell's
    if($IsWindows)
    {
        foreach($root in [Environment]::GetFolderPath('MyDocuments'), $env:ProgramFiles)
        {
            if(!$root){ continue }
            Join-Path -Path $root -ChildPath 'PowerShell/Modules'
            Join-Path -Path $root -ChildPath 'WindowsPowerShell/Modules'
        }
    }else{
        Join-Path -Path $HOME -ChildPath '.local/share/powershell/Modules'
        '/usr/local/share/powershell/Modules'
    }
    if($Since){ $Since.Folders }
)
foreach($candidate in $candidates | Where-Object { $_ })
{
    #A full path with no slash at the end, so a folder written two ways is listed once
    $folder = [IO.Path]::TrimEndingDirectorySeparator($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($candidate))
    if($seen.Add($folder)){ $folders.Add($folder) }
}

$modules = @(
    foreach($folder in $folders)
    {
        if(![IO.Directory]::Exists($folder)){ continue }
        foreach($module in Get-ChildItem -LiteralPath $folder -Directory -Force -ErrorAction SilentlyContinue)
        {
            #Name/1.2.3, as PSResourceGet and PowerShellGet install, or the module's files straight in Name
            $parsed = $null
            $homes = @(
                Get-ChildItem -LiteralPath $module.FullName -Directory -Force -ErrorAction SilentlyContinue | Where-Object { [version]::TryParse($_.Name, [ref]$parsed) }
                if(@('.psd1', '.psm1', '.cdxml', '.dll').Where({ [IO.File]::Exists((Join-Path -Path $module.FullName -ChildPath "$($module.Name)$_")) })){ $module }
            )
            foreach($place in $homes)
            {
                $files = @(Get-ChildItem -LiteralPath $place.FullName -File -Force -ErrorAction SilentlyContinue)
                [PSCustomObject]@{
                    Name = $module.Name
                    Version = if($place.FullName -ne $module.FullName){ $place.Name }
                    Path = $place.FullName
                    Folder = $folder
                    Created = $place.CreationTimeUtc
                    #Changes when any of its files is replaced, added or removed
                    Files = ($files | Sort-Object -Property Name | ForEach-Object { "$($_.Name)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" }) -join "`n"
                }
            }
        }
    }
)

$result = [ordered]@{ Taken = $taken; Folders = $folders.ToArray(); Modules = $modules }
if($Since)
{
    $before = [System.Collections.Generic.Dictionary[string,string]]::new($comparer)
    foreach($module in $Since.Modules){ $before[$module.Path] = $module.Files }
    $known = [System.Collections.Generic.HashSet[string]]::new([string[]]@($Since.Folders), $comparer)
    #A little before, as a file system's clock can be behind the computer's
    $from = $Since.Taken.AddMilliseconds(-50)
    $appeared = @(
        foreach($module in $modules)
        {
            if($before.ContainsKey($module.Path))
            {
                if($before[$module.Path] -cne $module.Files){ $module }
            }elseif($known.Contains($module.Folder) -or $module.Created -ge $from){
                #A folder that has only just been put on PSModulePath can hold modules that were always there, such as a test's own
                $module
            }
        }
    )
    $result.Appeared = @($appeared | Select-Object -Property Name, Version, Path)
    $result.Problem = if($appeared)
    {
        $names = foreach($module in $appeared){ "$($module.Name)$(if($module.Version){ " $($module.Version)" }) in $($module.Folder)" }
        "Under the Strict policy, no module may arrive while the build test runs, and $(if($appeared.Count -eq 1){ 'one did' }else{ "$($appeared.Count) did" }): $($names -join ', '). Something installed $(if($appeared.Count -eq 1){ 'it' }else{ 'them' }), so where $(if($appeared.Count -eq 1){ 'it' }else{ 'they' }) came from was never checked. List what the module needs in BuildDependencies.psd1, with its repository, and install nothing in its code or its tests"
    }
}
[PSCustomObject]$result
