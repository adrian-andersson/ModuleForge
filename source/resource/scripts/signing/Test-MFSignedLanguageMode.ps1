<#
    .SYNOPSIS
        Says whether signing a module is enough for it to pass Constrained Language Mode.

    .DESCRIPTION
        Machines locked down with App Control for Business or AppLocker run PowerShell in Constrained Language Mode, which
        blocks a lot. A signed file the machine's policy trusts runs in Full Language mode instead, but a few things still
        go wrong there: dot-sourcing, parameters of types that aren't allowed, wildcard exports, and a .ps1 the manifest
        loads into the caller's session.

        This runs PSScriptAnalyzer's PSUseConstrainedLanguageMode on the files signing covers, from the package before it
        was signed and after. The rule checks an unsigned file for everything, and a signed one only for what's left, so
        the two together show what signing fixes.

        It's an idea, not proof. The rule reads the code without running it, and takes a signature as trusted without
        checking it, which Test-MFPackageSignature.ps1 does. Only a locked-down machine shows the rest.

        It reads only the packages, so it runs on any platform. It does not import or depend on ModuleForge, but needs
        PSScriptAnalyzer 1.25.0 or newer. Without it, it says it wasn't checked.

    .EXAMPLE
        ./scripts/signing/Test-MFSignedLanguageMode.ps1 -PackagePath ./signed/MyModule.1.2.1.nupkg -UnsignedPackagePath ./built/MyModule.1.2.1.nupkg -ModuleName MyModule

        Pass, with 14 findings unsigned and none signed.

    .OUTPUTS
        [PSCustomObject] - Checked, Passes, which is whether the signed files have no findings, Summary, Files, with the
        Unsigned and Signed count for each, and Findings, those left in the signed files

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
    return [PSCustomObject]@{ Checked = $false; Passes = $null; Summary = 'Not checked, as it needs PSScriptAnalyzer 1.25.0 or newer'; Files = @(); Findings = @() }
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
        $found[$package.Name] = @(foreach($name in $names)
        {
            Write-Verbose "Checking $name, $($package.Name.ToLower())"
            Invoke-ScriptAnalyzer -Path (Join-Path -Path $folder -ChildPath $name) -Settings $settings -ErrorAction Stop | Select-Object -Property @{ Name = 'Name'; Expression = { $name } }, Line, Message
        })
    }
}finally{
    Remove-Item -LiteralPath $working -Recurse -Force -ErrorAction SilentlyContinue
}

$before = $found.Unsigned.Count
$after = $found.Signed.Count
$count = "with $before finding$(if($before -ne 1){ 's' }) unsigned and $(if($after){ $after }else{ 'none' }) signed"
[PSCustomObject]@{
    Checked = $true
    Passes = $after -eq 0
    Summary = $(if($after){ "Fail, $count" }elseif($before){ "Pass, $count" }else{ 'Pass, signed or not' })
    Files = @($names | ForEach-Object {
        $name = $_
        [PSCustomObject]@{ Name = $name; Unsigned = @($found.Unsigned | Where-Object Name -CEQ $name).Count; Signed = @($found.Signed | Where-Object Name -CEQ $name).Count }
    })
    Findings = $found.Signed
}
