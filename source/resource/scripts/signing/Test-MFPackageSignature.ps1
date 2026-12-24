<#
    .SYNOPSIS
        Checks a signed package against the one it was made from: only signatures were added, and each one is valid.

    .DESCRIPTION
        Sign Release's test job runs this on a machine that never held the signing key, before the build test. The sign job
        changed the package, so this ties the result to what was released: it takes the package from before signing,
        which the test job makes again itself from the release's own, and the signed one, and checks that:
          - they hold the same files
          - every file that shouldn't be signed is the same in both, byte for byte
          - every file that should be signed starts with exactly what was built, and all that follows is one signature
          - each of those signatures is Valid, from the certificate -Thumbprint names, with a timestamp
          - each of those files reads the same on every machine: one with characters outside ASCII needs a byte order
            mark, or its signature is only valid where the code page is the one it was signed with

        So whatever ran in the sign job, it can't have changed the module's code without this stopping the release.

        With -Import, it also imports the signed module in a new PowerShell under the AllSigned execution policy, as a
        locked-down machine would. A module that requires others is skipped there, as their signatures aren't this
        project's to vouch for, and Import says so.

        With -ConstrainedLanguage, it also runs PSScriptAnalyzer's PSUseConstrainedLanguageMode on the signed files. On a
        machine locked down with App Control for Business or AppLocker, a signed file the policy trusts runs in Full
        Language mode, so the rule only looks for what still goes wrong there: dot-sourcing, parameters of types that aren't
        allowed, wildcard exports, and a .ps1 the manifest loads. The CLM Project Rules read the source, where nothing is
        signed, so they can't show this. What it finds is advice in ConstrainedLanguage, and never a problem.

        Reading signatures needs Windows, and the certificate's root trusted there: Add-MFSigningTrust.ps1 does that on
        a hosted runner. It does not import or depend on ModuleForge, and needs only PowerShell, apart from
        -ConstrainedLanguage, which needs PSScriptAnalyzer 1.25.0 or newer.

    .EXAMPLE
        ./scripts/signing/Test-MFPackageSignature.ps1 -PackagePath ./signed/MyModule.1.2.0.nupkg -UnsignedPackagePath ./built/MyModule.1.2.0.nupkg -ModuleName MyModule -Thumbprint $env:SIGNING_THUMBPRINT -Import -FailOnProblem

        Stops when the signed package holds anything but what was built and valid signatures, or doesn't import.

    .EXAMPLE
        (./scripts/signing/Test-MFPackageSignature.ps1 -PackagePath $signed -UnsignedPackagePath $built -ModuleName MyModule -Thumbprint $thumbprint -ConstrainedLanguage).ConstrainedLanguage.Findings

        What could still go wrong on a machine that only fully trusts signed code.

    .OUTPUTS
        [PSCustomObject] - Passed, Files, each file that should be signed, with its Status, Import, ConstrainedLanguage,
        with whether it was Checked, a Summary and the Findings, and Problems

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #The signed package, a .nupkg
    [Parameter(Mandatory)]
    [string]$PackagePath,
    #The package before signing, made without the signing key anywhere near
    [Parameter(Mandatory)]
    [string]$UnsignedPackagePath,
    #The module's name, as moduleForgeConfig.xml has it
    [Parameter(Mandatory)]
    [string]$ModuleName,
    #The signing certificate's SHA-256 thumbprint, as the sign job reported it
    [Parameter(Mandatory)]
    [ValidatePattern('^[0-9a-fA-F]{64}$')]
    [string]$Thumbprint,
    #Import the signed module in a new PowerShell under the AllSigned execution policy too
    [Parameter()]
    [switch]$Import,
    #Look for what could still go wrong in the signed files under Constrained Language Mode, with PSScriptAnalyzer
    [Parameter()]
    [switch]$ConstrainedLanguage,
    #Throw when there are problems, naming each
    [Parameter()]
    [switch]$FailOnProblem
)

if(!$IsWindows){ throw 'Checking signatures needs Windows, as Get-AuthenticodeSignature only works there. Run it on a Windows runner' }

$problems = [Collections.Generic.List[string]]::new()
$signedPackage = Get-Item -LiteralPath $PackagePath -ErrorAction Stop
$builtPackage = Get-Item -LiteralPath $UnsignedPackagePath -ErrorAction Stop
#From the package as it was built, so the signed one can't choose which of its files are checked
$expected = @(& (Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFSigningFile.ps1') -PackagePath $builtPackage.FullName -ModuleName $ModuleName)

$readEntries = {
    param([string]$Path)
    $contents = [Collections.Generic.Dictionary[string,byte[]]]::new([StringComparer]::Ordinal)
    $zip = [IO.Compression.ZipFile]::OpenRead($Path)
    try{
        foreach($entry in $zip.Entries)
        {
            $stream = $entry.Open()
            $memory = [IO.MemoryStream]::new()
            try{
                $stream.CopyTo($memory)
                #Add, not an index, so a package holding one name twice is an error, as which copy installs isn't clear
                $contents.Add($entry.FullName, $memory.ToArray())
            }finally{
                $memory.Dispose()
                $stream.Dispose()
            }
        }
    }finally{
        $zip.Dispose()
    }
    $contents
}
$built = & $readEntries $builtPackage.FullName
$signed = & $readEntries $signedPackage.FullName
foreach($name in $built.Keys | Where-Object { !$signed.ContainsKey($_) }){ $problems.Add("$name was built, but isn't in the signed package") }
foreach($name in $signed.Keys | Where-Object { !$built.ContainsKey($_) }){ $problems.Add("$name is in the signed package, but wasn't built") }

$constrained = [PSCustomObject]@{ Checked = $false; Summary = 'Not asked for'; Findings = @() }
$analyze = $false
if($ConstrainedLanguage)
{
    #Imported by name, so a machine without it, or with one from before the rule, says so rather than finding nothing
    $analyzer = Import-Module -Name PSScriptAnalyzer -MinimumVersion 1.25.0 -PassThru -ErrorAction SilentlyContinue
    $analyze = [bool]$analyzer
    if(!$analyze){ $constrained.Summary = 'Not checked, as it needs PSScriptAnalyzer 1.25.0 or newer' }
}
#Not the project's clm.psd1, whose IgnoreSignatures has it treat every file as unsigned
$constrainedSettings = @{ IncludeRules = @('PSUseConstrainedLanguageMode'); Rules = @{ PSUseConstrainedLanguageMode = @{ Enable = $true; IgnoreSignatures = $false } } }

$working = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfSignature-$([guid]::NewGuid().ToString('n'))"
$null = New-Item -ItemType Directory -Path $working
try{
    foreach($name in $built.Keys | Where-Object { $_ -cnotin $expected -and $signed.ContainsKey($_) })
    {
        if(![Linq.Enumerable]::SequenceEqual($built[$name], $signed[$name])){ $problems.Add("$name isn't a file that's signed, but it changed after the build") }
    }

    $files = foreach($name in $expected | Where-Object { $signed.ContainsKey($_) })
    {
        $before = $built[$name]
        $after = $signed[$name]
        $sameCode = $after.Length -gt $before.Length -and [Linq.Enumerable]::SequenceEqual([ArraySegment[byte]]::new($after, 0, $before.Length), [ArraySegment[byte]]::new($before))
        if(!$sameCode)
        {
            $problems.Add("$name isn't what was built with a signature after it")
        }else{
            #What was added has to be one signature block and nothing else. Comment lines only: # in a script, <!-- --> in a .ps1xml
            $added = [Text.Encoding]::UTF8.GetString($after, $before.Length, $after.Length - $before.Length).Trim()
            $open, $close = if($name -like '*.ps1xml'){ '<!-- ', ' -->' }else{ '# ', '' }
            $line = '[A-Za-z0-9+/=]+'
            $pattern = "\A$($open)SIG # Begin signature block$($close)\r?\n(?:$($open)$line$($close)\r?\n)+$($open)SIG # End signature block$($close)\z"
            if($added -cnotmatch $pattern)
            {
                $sameCode = $false
                $problems.Add("$name has more than a signature added to what was built")
            }
        }

        #One character for each byte. Get-AuthenticodeSignature can't show this, as it only knows this machine's code page
        $raw = [Text.Encoding]::Latin1.GetString($after)
        if($raw -cmatch '[^\x00-\x7F]' -and $raw -cnotmatch '\A(\xEF\xBB\xBF|\xFF\xFE|\xFE\xFF)')
        {
            $problems.Add("$name has characters outside ASCII and no byte order mark, so its signature can read as HashMismatch on another machine")
        }

        $folder = Join-Path -Path $working -ChildPath ([guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $folder
        $path = Join-Path -Path $folder -ChildPath (Split-Path -Path $name -Leaf)
        [IO.File]::WriteAllBytes($path, $after)
        $signature = Get-AuthenticodeSignature -LiteralPath $path
        $signer = if($signature.SignerCertificate){ $signature.SignerCertificate.GetCertHashString([Security.Cryptography.HashAlgorithmName]::SHA256).ToLower() }
        if($signature.Status -ne 'Valid'){ $problems.Add("$name reads as $($signature.Status), not Valid: $($signature.StatusMessage)") }
        if($signer -and $signer -ne $Thumbprint){ $problems.Add("$name is signed by $($signature.SignerCertificate.Subject), $signer, not by the certificate expected, $Thumbprint") }
        if($signer -and !$signature.TimeStamperCertificate){ $problems.Add("$name has no timestamp, so its signature stops being valid when the certificate expires") }
        $findings = @(if($analyze -and $name -notlike '*.ps1xml')
        {
            Invoke-ScriptAnalyzer -Path $path -Settings $constrainedSettings | Select-Object @{ Name = 'Name'; Expression = { $name } }, Line, Message
        })
        [PSCustomObject]@{
            Name = $name
            ConstrainedLanguage = $findings
            Status = "$($signature.Status)"
            SameCode = $sameCode
            Timestamped = [bool]$signature.TimeStamperCertificate
        }
    }

    $imported = 'Not asked for'
    if($Import -and $problems.Count)
    {
        $imported = 'Skipped, as the package has problems'
    }elseif($Import){
        $moduleFolder = Join-Path -Path $working -ChildPath $ModuleName
        [IO.Compression.ZipFile]::ExtractToDirectory($signedPackage.FullName, $moduleFolder)
        $manifestPath = Join-Path -Path $moduleFolder -ChildPath "$ModuleName.psd1"
        $manifest = Import-PowerShellDataFile -LiteralPath $manifestPath -ErrorAction Stop
        $needs = @($manifest.RequiredModules | Where-Object { $_ })
        if($needs.Count)
        {
            $imported = "Skipped, as $ModuleName requires $($needs.Count) other module$(if($needs.Count -ne 1){ 's' }), which need signatures of their own"
        }else{
            #The path goes in the environment, not in the command, so nothing in a name can become code
            $savedPath = $env:MF_SIGNED_MANIFEST
            $savedProbe = $env:MF_UNSIGNED_SCRIPT
            $env:MF_SIGNED_MANIFEST = $manifestPath
            $env:MF_UNSIGNED_SCRIPT = Join-Path -Path $working -ChildPath 'unsigned.ps1'
            Set-Content -LiteralPath $env:MF_UNSIGNED_SCRIPT -Value '''An unsigned script'''
            try{
                #The host's own executable, so it's this PowerShell
                $output = & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -ExecutionPolicy AllSigned -Command {
                    $ErrorActionPreference = 'Stop'
                    #An unsigned script has to be refused, or the import would prove nothing. Get-ExecutionPolicy can't be
                    #asked: under AllSigned, PowerShell 7 only loads it where Microsoft is a trusted publisher
                    $refused = $false
                    try{ $null = & $env:MF_UNSIGNED_SCRIPT }catch{ $refused = $true }
                    if(!$refused){ throw 'An unsigned script ran, so the AllSigned execution policy isn''t in force, and this would prove nothing' }
                    #A validators file loads as a module of its own, and -PassThru gives that too
                    $module = Import-Module -Name $env:MF_SIGNED_MANIFEST -PassThru | Where-Object Name -eq ([IO.Path]::GetFileNameWithoutExtension($env:MF_SIGNED_MANIFEST))
                    "Imported $($module.Name), with $($module.ExportedCommands.Count) commands"
                } 2>&1
                if($LASTEXITCODE -eq 0){ $imported = "$($output | Select-Object -Last 1)" }else{
                    $imported = 'Failed'
                    $problems.Add("$ModuleName doesn't import under the AllSigned execution policy: $($output -join ' ')")
                }
            }finally{
                $env:MF_SIGNED_MANIFEST = $savedPath
                $env:MF_UNSIGNED_SCRIPT = $savedProbe
            }
        }
    }
}finally{
    Remove-Item -LiteralPath $working -Recurse -Force -ErrorAction SilentlyContinue
}

if($analyze)
{
    $constrained.Checked = $true
    $constrained.Findings = @($files.ConstrainedLanguage)
    $constrained.Summary = if($constrained.Findings){ "$($constrained.Findings.Count) to look at" }else{ 'Nothing found' }
}
$result = [PSCustomObject]@{
    Passed = $problems.Count -eq 0
    Files = @($files | Select-Object -Property Name, Status, SameCode, Timestamped)
    Import = $imported
    ConstrainedLanguage = $constrained
    Problems = @($problems)
}
if($FailOnProblem -and !$result.Passed)
{
    throw "$($signedPackage.Name) isn't the package that was built with valid signatures added:`n$($problems -join "`n")"
}
$result
