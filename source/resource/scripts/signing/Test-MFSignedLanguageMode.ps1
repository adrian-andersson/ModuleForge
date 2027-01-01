<#
    .SYNOPSIS
        Says whether signing a module is enough for it to pass Constrained Language Mode.

    .DESCRIPTION
        Machines locked down with App Control for Business or AppLocker run PowerShell in Constrained Language Mode, which
        blocks a lot. A signed file the machine's policy trusts runs in Full Language mode instead, but a few things still
        go wrong there: dot-sourcing a file the policy doesn't trust, wildcard exports, and a script in the manifest's
        ScriptsToProcess. That last one stops the module importing at all, as PowerShell refuses to load a .ps1 into a
        Constrained session, signed or not.

        This runs PSScriptAnalyzer's PSUseConstrainedLanguageMode on the files signing covers, from the package before it
        was signed and after. The rule checks an unsigned file for everything, and a signed one only for what's left, so
        the two together show what signing fixes. Left out are:
          - errors from reading a file on its own, such as a type that's in another file, which aren't about language mode
          - the lines ModuleForge adds to a .psm1 to load the module's own files, as those are signed with it
          - in a signed file, the types of parameters. The rule lists them, but a trusted module can have any it likes

        It's an idea, not proof. The rule reads the code without running it, and takes a signature as trusted without
        checking it, which Test-MFPackageSignature.ps1 does. Only a locked-down machine shows the rest.

        It reads only the packages, so it runs on any platform. It does not import or depend on ModuleForge, but needs
        PSScriptAnalyzer 1.25.0 or newer. Without it, it says it wasn't checked.

    .EXAMPLE
        ./scripts/signing/Test-MFSignedLanguageMode.ps1 -PackagePath ./signed/MyModule.1.2.1.nupkg -UnsignedPackagePath ./built/MyModule.1.2.1.nupkg -ModuleName MyModule

        Pass, with 14 findings unsigned and none signed.

    .OUTPUTS
        [PSCustomObject] - Checked, Passes, which is whether the signed files have no findings, Summary, Files, with the
        Unsigned and Signed count for each, Findings, those left in the signed files, and StopsImport, the scripts in
        ScriptsToProcess that stop the module importing in a Constrained session

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #The signed package, a .nupkg
    [Parameter(Mandatory)]
    [string]$PackagePath,
    #The same package before signing
    [Parameter(Mandatory)]
    [string]$UnsignedPackagePath,
    #The module's name, as moduleForgeConfig.xml has it
    [Parameter(Mandatory)]
    [string]$ModuleName
)

#By version, as an older one would find nothing, having no such rule
if(!(Import-Module -Name PSScriptAnalyzer -MinimumVersion 1.25.0 -PassThru -ErrorAction SilentlyContinue))
{
    return [PSCustomObject]@{ Checked = $false; Passes = $null; Summary = 'Not checked, as it needs PSScriptAnalyzer 1.25.0 or newer'; Files = @(); Findings = @(); StopsImport = @() }
}
#Not the project's clm.psd1, whose IgnoreSignatures has it treat every file as unsigned
$settings = @{ IncludeRules = @('PSUseConstrainedLanguageMode'); Rules = @{ PSUseConstrainedLanguageMode = @{ Enable = $true; IgnoreSignatures = $false } } }
#The rule reads .ps1, .psm1 and .psd1
$names = @(& (Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFSigningFile.ps1') -PackagePath $UnsignedPackagePath -ModuleName $ModuleName | Where-Object { $_ -notlike '*.ps1xml' })

$working = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfLanguageMode-$([guid]::NewGuid().ToString('n'))"
$found = @{}
try{
    foreach($package in @{ Name = 'Unsigned'; Path = $UnsignedPackagePath }, @{ Name = 'Signed'; Path = $PackagePath })
    {
        $folder = Join-Path -Path $working -ChildPath $package.Name
        [IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path -LiteralPath $package.Path -ErrorAction Stop).ProviderPath, $folder)
        $atImport = @((Import-PowerShellDataFile -LiteralPath (Join-Path -Path $folder -ChildPath "$ModuleName.psd1") -ErrorAction Stop).ScriptsToProcess | Where-Object { $_ })
        $found[$package.Name] = @(foreach($name in $names)
        {
            Write-Verbose "Checking $name, $($package.Name.ToLower())"
            foreach($finding in Invoke-ScriptAnalyzer -Path (Join-Path -Path $folder -ChildPath $name) -Settings $settings -ErrorAction Stop)
            {
                #What the finding is about is told from the code it marks, not its message, which can change or be translated
                $code = "$($finding.Extent.Text)"
                if($finding.RuleName -ne 'PSUseConstrainedLanguageMode'){ continue }
                if($name -like '*.psm1' -and $code -match '^\. "\$PSScriptRoot/(?<file>[^/"]+)"$' -and $Matches.file -in $names){ continue }
                if($package.Name -eq 'Signed' -and $code -match '^\[.+\]$'){ continue }
                $message = $finding.Message
                if($name -like '*.psd1' -and $code.Trim("'", '"') -in $atImport)
                {
                    $message = "The module can't be imported in Constrained Language Mode, signed or not, as the manifest's ScriptsToProcess has $($code.Trim("'", '"')). The build only puts scripts there with -ExportClasses or -ExportEnums"
                }
                [PSCustomObject]@{ Name = $name; Line = $finding.Line; Message = $message }
            }
        })
    }
}finally{
    Remove-Item -LiteralPath $working -Recurse -Force -ErrorAction SilentlyContinue
}

$before = $found.Unsigned.Count
$after = $found.Signed.Count
$count = "with $before finding$(if($before -ne 1){ 's' }) unsigned and $(if($after){ $after }else{ 'none' }) signed"
if($atImport){ $count = "$count. It can't be imported there at all, because of ScriptsToProcess" }
[PSCustomObject]@{
    Checked = $true
    Passes = $after -eq 0
    Summary = $(if($after){ "Fail, $count" }elseif($before){ "Pass, $count" }else{ 'Pass, signed or not' })
    Files = @($names | ForEach-Object {
        $name = $_
        [PSCustomObject]@{ Name = $name; Unsigned = @($found.Unsigned | Where-Object Name -CEQ $name).Count; Signed = @($found.Signed | Where-Object Name -CEQ $name).Count }
    })
    Findings = $found.Signed
    StopsImport = $atImport
}
