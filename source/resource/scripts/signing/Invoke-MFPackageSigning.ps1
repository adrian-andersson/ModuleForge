<#
    .SYNOPSIS
        Signs the scripts in a module's package, and packs it again.

    .DESCRIPTION
        A release that's signed has this run on its package, once Initialize-MFPackageSigning.ps1 has made it ready and
        before it's tested again and published. It takes the scripts out of the package, signs each with Authenticode and
        a timestamp, checks each signature, and puts them back. Every other file in the package is left as it is, and
        the package on disk only changes once every signature has passed.

        It signs the files Get-MFSigningFile.ps1 lists, and only those: the manifest, the module script, and any other
        script the manifest loads, such as the validators. Nothing under resource/ is signed. Any script left unsigned is
        in LeftUnsigned, as Install-PSResource -AuthenticodeCheck refuses a module that has one.

        What signs is yours to choose:
          - a certificate file, with -CertificatePath and -CertificatePassword
          - anything that signs files where they are, with -Signer, such as a tool whose key never leaves a vault. It's
            given the files' paths, and this script does the rest: which files, and every check before and after

        It fails, and leaves the package as it was, when:
          - it isn't running on Windows, as only Windows can check a signature
          - the certificate isn't for code signing, or is out of date, or a certificate file has no private key
          - the package isn't the one -ExpectedSHA256 names
          - a file is already signed
          - a signature has no timestamp. Without one, it stops being valid the day the certificate expires. With a
            certificate file, the timestamp server is asked three times
          - a signature isn't from the certificate it should be
          - a signature doesn't read as Valid afterwards, which needs the certificate's root trusted on this machine
          - signing changed anything in a file but added its signature

        The timestamp server gets a hash of each signature, not the files.

        Needs only PowerShell: it does not import or depend on ModuleForge, or anything else from outside the project,
        as it runs where the signing key is.

    .EXAMPLE
        ./scripts/signing/Invoke-MFPackageSigning.ps1 -PackagePath ./MyModule.1.2.0.nupkg -ModuleName MyModule -CertificatePath $pfx -CertificatePassword $password -ExpectedSHA256 $env:PACKAGE_SHA256

        Signs the package the build job handed over, once it's checked to be that package.

    .EXAMPLE
        ./scripts/signing/Invoke-MFPackageSigning.ps1 -PackagePath ./MyModule.1.2.0.nupkg -ModuleName MyModule -CertificatePath $pfx -CertificatePassword $password -PublicCertificatePath ./signing-certificates.p7b -TrustOnHostedRunner

        On a runner GitHub or Microsoft hosts, trusts the certificate for this job first, with Add-MFSigningTrust.ps1.

    .EXAMPLE
        $signer = { param([string[]]$Path) azuresigntool sign -kvu $vaultUrl -kvc $certificateName -kvm -tr 'http://timestamp.digicert.com' $Path }
        ./scripts/signing/Invoke-MFPackageSigning.ps1 -PackagePath ./MyModule.1.2.0.nupkg -ModuleName MyModule -Signer $signer -SignerCertificatePath ./scripts/signing-certificate.cer

        Signs with a key that never leaves Azure Key Vault, through AzureSignTool. signing-certificate.cer is the public
        certificate, so a signature from any other one stops it.

    .OUTPUTS
        [PSCustomObject] - the package's new SHA256, each file signed, with its SHA256 before and after, the scripts
        left unsigned, and the certificate

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding(DefaultParameterSetName = 'CertificateFile')]
[OutputType([PSCustomObject])]
PARAM(
    #The package to sign, a .nupkg. It's replaced with the signed one
    [Parameter(Mandatory)]
    [string]$PackagePath,
    #The module's name, as moduleForgeConfig.xml has it
    [Parameter(Mandatory)]
    [string]$ModuleName,
    #The code signing certificate with its private key, a .pfx, with any authorities above it
    [Parameter(Mandatory, ParameterSetName = 'CertificateFile')]
    [string]$CertificatePath,
    #The .pfx file's password
    [Parameter(Mandatory, ParameterSetName = 'CertificateFile')]
    [securestring]$CertificatePassword,
    #What signs the files instead of a certificate file: a script block, given their full paths as its first parameter. It
    #signs each file where it is, with a timestamp
    [Parameter(Mandatory, ParameterSetName = 'Signer')]
    [scriptblock]$Signer,
    #The public certificate -Signer signs with, as a .cer or .pem, or a .p7b with any authorities above it. It isn't a
    #secret, so it can be in the repository
    [Parameter(Mandatory, ParameterSetName = 'Signer')]
    [string]$SignerCertificatePath,
    #The SHA256 the package should have, as the job that handed it over reported it
    [Parameter()]
    [ValidatePattern('^[0-9a-fA-F]{64}$')]
    [string]$ExpectedSHA256,
    #An RFC 3161 timestamp server. http, not https, as Windows signs with these over http, and each answer is itself signed
    [Parameter(ParameterSetName = 'CertificateFile')]
    [ValidatePattern('^https?://')]
    [string]$TimestampServer = 'http://timestamp.digicert.com',
    #Where to write the public certificates, as a .p7b, for a machine that checks the signatures
    [Parameter()]
    [string]$PublicCertificatePath,
    #Trust the certificate on this machine first, with Add-MFSigningTrust.ps1, which only works on a hosted CI runner
    [Parameter()]
    [switch]$TrustOnHostedRunner
)

if(!$IsWindows){ throw 'Signing needs Windows, as Authenticode signatures can only be made and checked there. Run it on a Windows runner' }

$package = Get-Item -LiteralPath $PackagePath -ErrorAction Stop
$sha256Name = [Security.Cryptography.HashAlgorithmName]::SHA256
$hashOf = { param([byte[]]$Bytes) [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLower() }
$packageHash = (Get-FileHash -LiteralPath $package.FullName -Algorithm SHA256).Hash.ToLower()
if($ExpectedSHA256 -and $packageHash -ne $ExpectedSHA256){ throw "$($package.Name) has SHA-256 $packageHash, not $ExpectedSHA256, so it isn't the package that was built. Nothing was signed" }

$certificates = [Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
$working = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfSigning-$([guid]::NewGuid().ToString('n'))"
try{
    $canSignCode = {
        param([Security.Cryptography.X509Certificates.X509Certificate2]$Certificate)
        '1.3.6.1.5.5.7.3.3' -in @($Certificate.Extensions | Where-Object { $_ -is [Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension] } | ForEach-Object { $_.EnhancedKeyUsages } | ForEach-Object { $_.Value })
    }
    if($Signer)
    {
        try{ $certificates.Import((Resolve-Path -LiteralPath $SignerCertificatePath -ErrorAction Stop).ProviderPath) }catch{
            throw "Unable to open the signer's public certificate, so nothing was signed. Check it's a .cer, .pem or .p7b: $($_.Exception.Message)"
        }
        if($certificates | Where-Object { $_.HasPrivateKey }){ throw "$SignerCertificatePath has a private key in it, and -SignerCertificatePath is for the public certificate alone. Nothing was signed" }
        #With its authorities beside it, the signer's is the one for code signing that issued none of the others
        $issuers = @($certificates | Where-Object { $_.Issuer -cne $_.Subject } | ForEach-Object { $_.Issuer })
        $found = @($certificates | Where-Object { $certificates.Count -eq 1 -or ($_.Subject -cnotin $issuers -and (& $canSignCode $_)) })
        if($found.Count -ne 1){ throw "$SignerCertificatePath has $($found.Count) certificates that could be the signer's, and needs exactly one. Nothing was signed" }
        $certificate = $found[0]
    }else{
        #The key goes to a temporary key file, not a certificate store, and is removed when the certificate is disposed of
        try{
            $plain = [Net.NetworkCredential]::new('', $CertificatePassword).Password
            $certificates.Import((Resolve-Path -LiteralPath $CertificatePath -ErrorAction Stop).ProviderPath, $plain, [Security.Cryptography.X509Certificates.X509KeyStorageFlags]::DefaultKeySet)
        }catch{
            throw "Unable to open the signing certificate, so nothing was signed. Check it's a .pfx and its password is right: $($_.Exception.Message)"
        }finally{
            $plain = $null
        }
        $withKey = @($certificates | Where-Object { $_.HasPrivateKey })
        if($withKey.Count -ne 1){ throw "The certificate file has $($withKey.Count) certificates with a private key, and signing needs exactly one. Nothing was signed" }
        $certificate = $withKey[0]
        $fileSplat = @{ Certificate = $certificate; HashAlgorithm = 'SHA256'; IncludeChain = 'All'; TimestampServer = $TimestampServer; ErrorAction = 'SilentlyContinue' }
        #The signer that comes with this script. It's given the files' paths, as any other is
        $Signer = {
            param([string[]]$Path)
            foreach($file in $Path)
            {
                $unsigned = [IO.File]::ReadAllBytes($file)
                foreach($wait in 0, 5, 15)
                {
                    if($wait)
                    {
                        Write-Warning "$($fileSplat.TimestampServer) gave no timestamp for $(Split-Path -Path $file -Leaf). Trying again in $wait seconds"
                        Start-Sleep -Seconds $wait
                        [IO.File]::WriteAllBytes($file, $unsigned)
                    }
                    #Its own result isn't read: an unreachable timestamp server can still leave a signature, so look at the file
                    $null = Set-AuthenticodeSignature -LiteralPath $file @fileSplat
                    $signature = Get-AuthenticodeSignature -LiteralPath $file
                    if($signature.TimeStamperCertificate){ break }
                }
                if($signature.Status -ne 'NotSigned' -and !$signature.TimeStamperCertificate){ throw "$($fileSplat.TimestampServer) gave no timestamp for $(Split-Path -Path $file -Leaf) after three tries. Without one, the signature stops being valid when the certificate expires, so nothing was signed" }
            }
        }
    }
    if(!(& $canSignCode $certificate)){ throw "$($certificate.Subject) isn't a code signing certificate: its enhanced key usage doesn't include Code Signing. Nothing was signed" }
    $now = [DateTime]::UtcNow
    $validFrom = $certificate.NotBefore.ToUniversalTime()
    $validTo = $certificate.NotAfter.ToUniversalTime()
    if($now -lt $validFrom){ throw "$($certificate.Subject) isn't valid until $($validFrom.ToString('u')). Nothing was signed" }
    if($now -gt $validTo){ throw "$($certificate.Subject) expired on $($validTo.ToString('u')). Nothing was signed" }
    if(($validTo - $now).TotalDays -lt 30){ Write-Warning "$($certificate.Subject) expires on $($validTo.ToString('u')), within 30 days. Renew it before then, or releases stop" }
    $thumbprint = $certificate.GetCertHashString($sha256Name).ToLower()

    if($PublicCertificatePath)
    {
        #Cert, not Pfx: the public certificates alone
        $publicOnly = [Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
        foreach($item in $certificates){ $null = $publicOnly.Add([Security.Cryptography.X509Certificates.X509Certificate2]::new($item.RawData)) }
        $PublicCertificatePath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($PublicCertificatePath)
        [IO.File]::WriteAllBytes($PublicCertificatePath, $publicOnly.Export([Security.Cryptography.X509Certificates.X509ContentType]::Pkcs7))
    }
    if($TrustOnHostedRunner)
    {
        if(!$PublicCertificatePath){ throw '-TrustOnHostedRunner needs -PublicCertificatePath, the file it trusts' }
        & (Join-Path -Path $PSScriptRoot -ChildPath 'Add-MFSigningTrust.ps1') -Path $PublicCertificatePath -Thumbprint $thumbprint | ForEach-Object { Write-Verbose "Trusted for this job, in $($_.Store): $($_.Subject)" }
    }

    $fileNames = @(& (Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFSigningFile.ps1') -PackagePath $package.FullName -ModuleName $ModuleName)
    $null = New-Item -ItemType Directory -Path $working
    #The package is changed as a copy, and replaces the original only once every signature has passed
    $signedPackage = Join-Path -Path $working -ChildPath 'signed.nupkg'
    Copy-Item -LiteralPath $package.FullName -Destination $signedPackage

    $zip = [IO.Compression.ZipFile]::Open($signedPackage, [IO.Compression.ZipArchiveMode]::Update)
    try{
        #The kinds of file Install-PSResource -AuthenticodeCheck looks at
        $leftUnsigned = @($zip.Entries.FullName | Where-Object { [IO.Path]::GetExtension($_) -in '.ps1', '.psm1', '.psd1', '.ps1xml', '.mof' -and $_ -cnotin $fileNames })
        $toSign = foreach($name in $fileNames)
        {
            #In a folder of its own, under the file's own name, as its extension says how it's signed
            $folder = Join-Path -Path $working -ChildPath ([guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $folder
            $path = Join-Path -Path $folder -ChildPath (Split-Path -Path $name -Leaf)
            [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry($name), $path)
            if((Get-AuthenticodeSignature -LiteralPath $path).Status -ne 'NotSigned'){ throw "$name is already signed, or has part of a signature, so what it was built from can't be checked. Nothing was signed" }
            [PSCustomObject]@{ Name = $name; Path = $path; Unsigned = [IO.File]::ReadAllBytes($path) }
        }

        #Its output is only shown, as what it says it did isn't taken as done: each file is looked at below
        & $Signer ([string[]]$toSign.Path) | ForEach-Object { Write-Verbose "$_" }

        $signedFiles = foreach($file in $toSign)
        {
            $name = $file.Name
            $path = $file.Path
            $unsigned = $file.Unsigned
            $signature = Get-AuthenticodeSignature -LiteralPath $path
            if($signature.Status -eq 'NotSigned'){ throw "$name couldn't be signed: $($signature.StatusMessage)" }
            if($signature.SignerCertificate -and $signature.SignerCertificate.GetCertHashString($sha256Name) -ne $thumbprint){ throw "$name is signed by $($signature.SignerCertificate.Subject), not by $($certificate.Subject), so nothing was signed" }
            if(!$signature.TimeStamperCertificate){ throw "$name was signed without a timestamp, so its signature would stop being valid when the certificate expires. Nothing was signed" }
            if($signature.Status -ne 'Valid'){ throw "$name reads as $($signature.Status) after signing, not Valid: $($signature.StatusMessage) If the certificate comes from your own authority, include its root in the certificate file, or trust it on this machine" }
            $timestampedBy = $signature.TimeStamperCertificate.Subject

            #Everything the build made is still there, byte for byte, with the signature after it
            $signed = [IO.File]::ReadAllBytes($path)
            if($signed.Length -le $unsigned.Length -or !([Linq.Enumerable]::SequenceEqual([ArraySegment[byte]]::new($signed, 0, $unsigned.Length), [ArraySegment[byte]]::new($unsigned)))){ throw "Signing $name changed more than its signature, so nothing was signed" }

            $zip.GetEntry($name).Delete()
            $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $path, $name, [IO.Compression.CompressionLevel]::Optimal)
            Write-Verbose "Signed $name"
            [PSCustomObject]@{
                Name = $name
                UnsignedSHA256 = & $hashOf $unsigned
                SHA256 = & $hashOf $signed
            }
        }
    }finally{
        $zip.Dispose()
    }
    Move-Item -LiteralPath $signedPackage -Destination $package.FullName -Force -ErrorAction Stop

    [PSCustomObject]@{
        PackagePath = $package.FullName
        SHA256 = (Get-FileHash -LiteralPath $package.FullName -Algorithm SHA256).Hash.ToLower()
        UnsignedSHA256 = $packageHash
        Files = @($signedFiles)
        LeftUnsigned = $leftUnsigned
        Subject = $certificate.Subject
        Thumbprint = $thumbprint
        NotAfter = $validTo
        TimestampedBy = $timestampedBy
    }
}finally{
    foreach($item in $certificates){ $item.Dispose() }
    Remove-Item -LiteralPath $working -Recurse -Force -ErrorAction SilentlyContinue
}
