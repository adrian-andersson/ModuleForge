<#
    .SYNOPSIS
        Checks a ModuleForge project across its files: what the build leaves out, what has no test, and private
        functions nothing calls.

    .DESCRIPTION
        Checks a PSScriptAnalyzer rule can't make, as a rule sees one script block at a time. Each check reports what it
        finds, for a person to decide on. Nothing here fails a build.

          LeftOut     files in the folders the build reads (functions, public, private, classes, enums and
                      validationClasses) that the build leaves out without a warning, and why: not a .ps1 file, a
                      .skip.ps1 or .test.ps1 name, or listed in that folder's .mfignore. *.Tests.ps1 files are tests, as
                      expected, so they're not listed
          Untested    built files with no <Name>.Tests.ps1 anywhere in source or tests. Coverage then shows how well the
                      ones with tests are covered
          Uncalled    private functions that no other built file calls as a command. One whose name appears elsewhere,
                      but not as a command, such as in a string, may be called by a name built at runtime, so it says so

        Reads only, and needs nothing but PowerShell, so CI can run it without ModuleForge.

    .EXAMPLE
        .\scripts\Invoke-MFModuleAudit.ps1

        Runs every check, and returns each with its findings.

    .EXAMPLE
        (.\scripts\Invoke-MFModuleAudit.ps1 -Check Uncalled).Checks.Findings

        Lists the private functions nothing calls, with why each is listed.

    .OUTPUTS
        [PSCustomObject] - ProjectPath, and Checks: each check's Name, Status (Clean or Findings) and Findings, each
        with its Path from the project root, Name and Reason

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #Root path of the project. Walks up from this script's directory to moduleForgeConfig.xml by default
    [Parameter()]
    [string]$ProjectPath,
    #The checks to run. Every one by default
    [Parameter()]
    [ValidateSet('LeftOut', 'Untested', 'Uncalled')]
    [string[]]$Check = @('LeftOut', 'Untested', 'Uncalled')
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
Write-Verbose "Auditing $ProjectPath"
$source = Join-Path -Path $ProjectPath -ChildPath 'source'
$relative = { param([string]$Path) [IO.Path]::GetRelativePath($ProjectPath, $Path).Replace('\', '/') }
$newFinding = { param([string]$Path, [string]$Name, [string]$Reason) [PSCustomObject][ordered]@{ Path = $Path; Name = $Name; Reason = $Reason } }

#The folders the build reads code from, and the files it reads, as its Get-MFFolderItems does: each folder's own
#.mfignore, matched against file names in lower case, and the build's own files, which aren't code
$codeFolders = 'enums', 'validationClasses', 'classes', 'functions', 'public', 'private'
$buildFiles = '.gitignore', '.mfignore', '.btorderend', '.btorderstart', '.btignore'
$built = [Collections.Generic.List[psobject]]::new()
$leftOut = [Collections.Generic.List[psobject]]::new()
$sourceFolders = if(Test-Path -LiteralPath $source){ @(Get-ChildItem -LiteralPath $source -Directory) }else{ @() }
foreach($folderName in $codeFolders)
{
    #Case-insensitive, so it finds the folder the build finds on every platform
    $folder = $sourceFolders.Where({ $_.Name -ieq $folderName }, 'First')[0]
    if(!$folder){ continue }
    $ignoreFile = Join-Path -Path $folder.FullName -ChildPath '.mfignore'
    $ignored = if(Test-Path -LiteralPath $ignoreFile){ @((Get-Content -LiteralPath $ignoreFile).Where({ $_.Length -gt 1 }).ForEach({ $_.ToLower() })) }else{ @() }
    foreach($file in Get-ChildItem -LiteralPath $folder.FullName -Recurse -File)
    {
        $name = $file.Name.ToLower()
        if($name -in $buildFiles -or $name -like '*.tests.ps1'){ continue }
        $reason = if($file.Extension -ine '.ps1'){ 'Not a .ps1 file, so the build leaves it out' }
                  elseif($name -like '*.test.ps1'){ 'A .test.ps1 name, which the build leaves out as a test. Pester runs only .Tests.ps1 files, so it doesn''t run it either' }
                  elseif($name -like '*.skip.ps1'){ 'A .skip.ps1 name, which the build leaves out' }
                  elseif($name -in $ignored){ "Listed in $(& $relative $ignoreFile)" }
        if($reason){ $leftOut.Add((& $newFinding (& $relative $file.FullName) $file.Name $reason)) }
        else{ $built.Add([PSCustomObject]@{ File = $file; Folder = $folderName }) }
    }
}
Write-Verbose "$($built.Count) files built, $($leftOut.Count) left out"

$checks = foreach($name in $Check)
{
    $findings = switch($name)
    {
        'LeftOut' { $leftOut.ToArray() }
        'Untested' {
            #A test anywhere in source or tests counts, as projects keep them beside the code or in tests
            $tested = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach($folder in $source, (Join-Path -Path $ProjectPath -ChildPath 'tests'))
            {
                if(!(Test-Path -LiteralPath $folder)){ continue }
                foreach($test in Get-ChildItem -LiteralPath $folder -Recurse -File -Filter '*.Tests.ps1'){ $null = $tested.Add($test.Name -ireplace '\.tests\.ps1$') }
            }
            foreach($item in $built)
            {
                if(!$tested.Contains($item.File.BaseName))
                {
                    & $newFinding (& $relative $item.File.FullName) $item.File.BaseName "No $($item.File.BaseName).Tests.ps1 in source or tests"
                }
            }
        }
        'Uncalled' {
            #Every built file's commands and text, read once. A private function counts as called when another file
            #calls it as a command, including from a class method or an argument completer
            $read = foreach($item in $built)
            {
                $tokens = $errors = $null
                $ast = [Management.Automation.Language.Parser]::ParseFile($item.File.FullName, [ref]$tokens, [ref]$errors)
                $commands = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
                foreach($command in $ast.FindAll({ $args[0] -is [Management.Automation.Language.CommandAst] }, $true))
                {
                    $commandName = $command.GetCommandName()
                    if($commandName){ $null = $commands.Add($commandName) }
                }
                [PSCustomObject]@{ Item = $item; Ast = $ast; Commands = $commands; Text = $ast.Extent.Text }
            }
            foreach($file in $read.Where({ $_.Item.Folder -eq 'private' }))
            {
                #Only the file's own functions, not those nested inside them
                foreach($function in $file.Ast.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] }, $false))
                {
                    $others = $read.Where({ $_ -ne $file })
                    if($others.Where({ $_.Commands.Contains($function.Name) }, 'First')){ continue }
                    $named = @($others.Where({ $_.Text.IndexOf($function.Name, [StringComparison]::OrdinalIgnoreCase) -ge 0 }))
                    $reason = if($named)
                    {
                        $where = ($named | Select-Object -First 3 | ForEach-Object { & $relative $_.Item.File.FullName }) -join ', '
                        "Not called as a command, but named in $where, so it may be called by a name built at runtime"
                    }else{
                        'Nothing in the module calls it'
                    }
                    & $newFinding (& $relative $file.Item.File.FullName) $function.Name $reason
                }
            }
        }
    }
    $findings = @($findings)
    Write-Verbose "${name}: $($findings.Count) findings"
    [PSCustomObject][ordered]@{
        Name     = $name
        Status   = $(if($findings.Count){ 'Findings' }else{ 'Clean' })
        Findings = $findings
    }
}

[PSCustomObject][ordered]@{
    ProjectPath = $ProjectPath
    Checks      = @($checks)
}
